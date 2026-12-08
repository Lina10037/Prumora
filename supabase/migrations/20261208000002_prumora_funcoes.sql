-- =====================================================================
-- PRUMORA - Funções (RPC) chamadas pelo site e pelas Edge Functions
-- Todas validam permissão por conta própria.
-- =====================================================================

-- ---------------------------------------------------------------------
-- CONTA
-- ---------------------------------------------------------------------
create or replace function public.gerar_codigo_recuperacao() returns text
language plpgsql security definer set search_path = public, extensions as $$
declare v_cod text;
begin
  if auth.uid() is null then raise exception 'Não autenticado.'; end if;
  v_cod := upper(encode(gen_random_bytes(8), 'hex'));
  insert into usuarios_segredos (usuario_id, codigo_hash)
  values (auth.uid(), crypt(v_cod, gen_salt('bf')))
  on conflict (usuario_id) do update set codigo_hash = excluded.codigo_hash, atualizado_em = now();
  return substr(v_cod,1,4)||'-'||substr(v_cod,5,4)||'-'||substr(v_cod,9,4)||'-'||substr(v_cod,13,4);
end $$;

-- Usada só pela Edge Function "conta" (service_role)
create or replace function public.verificar_codigo_recuperacao(p_usuario text, p_codigo text) returns uuid
language plpgsql security definer set search_path = public, extensions as $$
declare v_id uuid; v_hash text; v_cod text := upper(regexp_replace(coalesce(p_codigo,''), '[^0-9A-Za-z]', '', 'g'));
begin
  select u.id, s.codigo_hash into v_id, v_hash
  from usuarios u join usuarios_segredos s on s.usuario_id = u.id
  where u.usuario = lower(trim(p_usuario)) and u.ativo;
  if v_id is null or crypt(v_cod, v_hash) <> v_hash then
    return null;
  end if;
  return v_id;
end $$;

-- Gestor pode resetar senha de profissional que é membro de obra sua (Edge Function confere)
create or replace function public.gestor_pode_resetar(p_gestor uuid, p_profissional uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from obra_membros m join obras o on o.id = m.obra_id
                 where o.gestor_id = p_gestor and m.usuario_id = p_profissional and m.status = 'ativo')
     and (select perfil from usuarios where id = p_profissional) = 'profissional';
$$;

-- ---------------------------------------------------------------------
-- CONVITES E EQUIPE
-- ---------------------------------------------------------------------
create or replace function public.buscar_profissional(p_usuario text)
returns table (id uuid, usuario text, nome_exibicao text)
language sql stable security definer set search_path = public as $$
  select u.id, u.usuario, u.nome_exibicao from usuarios u
  where public.meu_perfil() = 'gestor'
    and u.usuario = lower(trim(p_usuario)) and u.perfil = 'profissional' and u.ativo;
$$;

create or replace function public.convidar(p_obra uuid, p_usuario text, p_funcao text,
                                           p_etapas int[] default '{}', p_mensagem text default null)
returns uuid language plpgsql security definer set search_path = public as $$
declare v_prof usuarios; v_id uuid;
begin
  if not public.eh_gestor(p_obra) then raise exception 'Só o gestor da obra pode convidar.'; end if;
  if (select status from obras where id = p_obra) = 'finalizada' then
    raise exception 'Obra finalizada não recebe novos profissionais.';
  end if;
  select * into v_prof from usuarios where usuario = lower(trim(p_usuario)) and ativo;
  if v_prof.id is null then raise exception 'Usuário "%" não encontrado.', p_usuario; end if;
  if v_prof.perfil <> 'profissional' then raise exception 'Só contas de profissional podem ser convidadas.'; end if;
  if exists (select 1 from obra_membros where obra_id = p_obra and usuario_id = v_prof.id and status = 'ativo') then
    raise exception '% já faz parte desta obra.', v_prof.nome_exibicao;
  end if;
  update convites set status = 'expirado' where obra_id = p_obra and convidado_id = v_prof.id
    and status = 'pendente' and expira_em < now();
  if exists (select 1 from convites where obra_id = p_obra and convidado_id = v_prof.id and status = 'pendente') then
    raise exception 'Já existe um convite pendente para % nesta obra.', v_prof.nome_exibicao;
  end if;
  insert into convites (obra_id, convidado_id, convidado_por, funcao, etapas, mensagem)
  values (p_obra, v_prof.id, auth.uid(), trim(p_funcao), coalesce(p_etapas, '{}'), nullif(trim(p_mensagem), ''))
  returning id into v_id;
  return v_id;
end $$;

create or replace function public.cancelar_convite(p_convite uuid) returns void
language plpgsql security definer set search_path = public as $$
declare v convites;
begin
  select * into v from convites where id = p_convite;
  if v.id is null or not public.eh_gestor(v.obra_id) then raise exception 'Convite não encontrado.'; end if;
  if v.status <> 'pendente' then raise exception 'Só convites pendentes podem ser cancelados.'; end if;
  update convites set status = 'cancelado', respondido_em = now() where id = p_convite;
end $$;

create or replace function public.responder_convite(p_convite uuid, p_aceitar boolean, p_motivo text default null)
returns void language plpgsql security definer set search_path = public as $$
declare v convites;
begin
  select * into v from convites where id = p_convite and convidado_id = auth.uid() for update;
  if v.id is null then raise exception 'Convite não encontrado.'; end if;
  if v.status <> 'pendente' then raise exception 'Este convite já foi respondido ou cancelado.'; end if;
  if v.expira_em < now() then
    update convites set status = 'expirado' where id = v.id;
    raise exception 'Este convite expirou. Peça um novo ao gestor.';
  end if;
  if p_aceitar then
    if (select status from obras where id = v.obra_id) = 'finalizada' then
      raise exception 'A obra já foi finalizada.';
    end if;
    insert into obra_membros (obra_id, usuario_id, funcao, etapas, status, entrou_em, saiu_em)
    values (v.obra_id, auth.uid(), v.funcao, v.etapas, 'ativo', now(), null)
    on conflict (obra_id, usuario_id)
    do update set funcao = excluded.funcao, etapas = excluded.etapas, status = 'ativo',
                  entrou_em = now(), saiu_em = null;
    update convites set status = 'aceito', respondido_em = now() where id = v.id;
  else
    update convites set status = 'recusado', respondido_em = now(), motivo_recusa = nullif(trim(p_motivo), '')
    where id = v.id;
  end if;
end $$;

create or replace function public.alterar_membro(p_obra uuid, p_usuario uuid, p_funcao text, p_etapas int[])
returns void language plpgsql security definer set search_path = public as $$
begin
  if not public.pode_editar(p_obra, 'equipe') or not public.eh_gestor(p_obra) then
    raise exception 'Sem permissão.';
  end if;
  update obra_membros set funcao = trim(p_funcao), etapas = coalesce(p_etapas, '{}')
  where obra_id = p_obra and usuario_id = p_usuario and status = 'ativo';
end $$;

create or replace function public.remover_membro(p_obra uuid, p_usuario uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not public.eh_gestor(p_obra) then raise exception 'Só o gestor pode remover profissionais.'; end if;
  if exists (select 1 from emprestimos where obra_id = p_obra and profissional_id = p_usuario and devolvido_em is null) then
    raise exception 'Este profissional ainda está com ferramentas emprestadas.';
  end if;
  update obra_membros set status = 'removido', saiu_em = now()
  where obra_id = p_obra and usuario_id = p_usuario and status = 'ativo';
  update tarefas set responsavel_id = null where obra_id = p_obra and responsavel_id = p_usuario;
end $$;

-- ---------------------------------------------------------------------
-- CICLO DA OBRA
-- ---------------------------------------------------------------------
create or replace function public.finalizar_obra(p_obra uuid, p_forcar boolean default false)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_emp int; v_req int; v_ret int;
begin
  if not public.eh_gestor(p_obra) then raise exception 'Só o gestor pode finalizar a obra.'; end if;
  if (select status from obras where id = p_obra) = 'finalizada' then raise exception 'A obra já está finalizada.'; end if;
  select count(*) into v_emp from emprestimos where obra_id = p_obra and devolvido_em is null;
  select count(*) into v_req from requisicoes where obra_id = p_obra and status in ('solicitado','cotando','comprado');
  select count(*) into v_ret from retiradas where obra_id = p_obra and status = 'pendente';
  if v_emp > 0 then
    raise exception 'Há % ferramenta(s) emprestada(s). Registre a devolução antes de finalizar.', v_emp;
  end if;
  if (v_req > 0 or v_ret > 0) and not p_forcar then
    return jsonb_build_object('finalizada', false, 'requisicoes_abertas', v_req, 'retiradas_pendentes', v_ret);
  end if;
  update retiradas set status = 'cancelada', decidido_por = auth.uid(), decidido_em = now(),
         observacao = coalesce(observacao || ' | ', '') || 'Cancelada na finalização da obra'
  where obra_id = p_obra and status = 'pendente';
  update requisicoes set status = 'cancelado'
  where obra_id = p_obra and status in ('solicitado','cotando','comprado');
  update liberacoes_edicao set revogada_em = now() where obra_id = p_obra and revogada_em is null;
  perform set_config('prumora.rpc', '1', true);
  update obras set status = 'finalizada', finalizada_em = now(),
         data_fim = coalesce(data_fim, (now() at time zone 'America/Sao_Paulo')::date)
  where id = p_obra;
  perform set_config('prumora.rpc', '', true);
  return jsonb_build_object('finalizada', true);
end $$;

create or replace function public.reabrir_obra(p_obra uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not public.eh_gestor(p_obra) then raise exception 'Só o gestor pode reabrir a obra.'; end if;
  if (select status from obras where id = p_obra) <> 'finalizada' then raise exception 'A obra não está finalizada.'; end if;
  perform set_config('prumora.rpc', '1', true);
  update obras set status = 'em_andamento', finalizada_em = null where id = p_obra;
  perform set_config('prumora.rpc', '', true);
end $$;

create or replace function public.liberar_edicao(p_obra uuid, p_usuario uuid, p_modulos text[],
                                                 p_motivo text, p_fim timestamptz)
returns uuid language plpgsql security definer set search_path = public as $$
declare v_id uuid;
begin
  if not public.eh_gestor(p_obra) then raise exception 'Só o gestor pode liberar edição.'; end if;
  if (select status from obras where id = p_obra) <> 'finalizada' then
    raise exception 'A liberação só se aplica a obras finalizadas.';
  end if;
  if coalesce(trim(p_motivo), '') = '' then raise exception 'Informe o motivo da liberação.'; end if;
  if p_fim <= now() then raise exception 'O fim da liberação precisa ser no futuro.'; end if;
  if p_fim > now() + interval '30 days' then raise exception 'A liberação pode durar no máximo 30 dias.'; end if;
  if p_usuario is not null and not exists (select 1 from obra_membros where obra_id = p_obra and usuario_id = p_usuario) then
    raise exception 'Este profissional não faz parte da obra.';
  end if;
  if not (p_modulos <@ array['todos','cronograma','diario','almoxarifado','compras','ferramentas','financeiro']) then
    raise exception 'Módulo inválido.';
  end if;
  insert into liberacoes_edicao (obra_id, usuario_id, liberado_por, motivo, modulos, fim)
  values (p_obra, p_usuario, auth.uid(), trim(p_motivo), p_modulos, p_fim) returning id into v_id;
  return v_id;
end $$;

create or replace function public.revogar_liberacao(p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare v_obra uuid;
begin
  select obra_id into v_obra from liberacoes_edicao where id = p_id;
  if v_obra is null or not public.eh_gestor(v_obra) then raise exception 'Liberação não encontrada.'; end if;
  update liberacoes_edicao set revogada_em = now() where id = p_id and revogada_em is null;
end $$;

-- Permissões resumidas para a tela
create or replace function public.minhas_permissoes(p_obra uuid) returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object(
    'gestor', public.eh_gestor(p_obra),
    'membro', public.eh_membro(p_obra),
    'status', (select status from obras where id = p_obra),
    'etapas', coalesce((select etapas from obra_membros where obra_id = p_obra and usuario_id = auth.uid() and status = 'ativo'), '{}'),
    'funcao', (select funcao from obra_membros where obra_id = p_obra and usuario_id = auth.uid() and status = 'ativo'),
    'editar', jsonb_build_object(
      'cronograma',   public.pode_editar(p_obra, 'cronograma'),
      'diario',       public.pode_editar(p_obra, 'diario'),
      'almoxarifado', public.pode_editar(p_obra, 'almoxarifado'),
      'compras',      public.pode_editar(p_obra, 'compras'),
      'ferramentas',  public.pode_editar(p_obra, 'ferramentas'),
      'financeiro',   public.pode_editar(p_obra, 'financeiro')));
$$;

-- ---------------------------------------------------------------------
-- ALMOXARIFADO
-- ---------------------------------------------------------------------
create or replace function public.registrar_movimentacao(p_obra uuid, p_item uuid, p_tipo text, p_quantidade numeric,
                                                        p_custo numeric default null, p_etapa uuid default null,
                                                        p_motivo text default null)
returns uuid language plpgsql security definer set search_path = public as $$
declare v_id uuid;
begin
  if not public.eh_gestor(p_obra) then raise exception 'Só o gestor movimenta o estoque diretamente.'; end if;
  if p_tipo not in ('entrada_avulsa','saida_uso','perda','ajuste_mais','ajuste_menos') then
    raise exception 'Tipo de movimentação não permitido aqui.';
  end if;
  if p_tipo in ('perda','ajuste_mais','ajuste_menos') and coalesce(trim(p_motivo), '') = '' then
    raise exception 'Informe o motivo.';
  end if;
  insert into movimentacoes (obra_id, item_id, tipo, quantidade, custo_unitario, etapa_id, usuario_id,
                             aprovado_por, origem_tipo, motivo)
  values (p_obra, p_item, p_tipo, p_quantidade, p_custo, p_etapa, auth.uid(), auth.uid(), 'manual', nullif(trim(p_motivo), ''))
  returning id into v_id;
  return v_id;
end $$;

create or replace function public.estornar_movimentacao(p_id uuid, p_motivo text) returns uuid
language plpgsql security definer set search_path = public as $$
declare v movimentacoes; v_id uuid;
begin
  select * into v from movimentacoes where id = p_id;
  if v.id is null or not public.eh_gestor(v.obra_id) then raise exception 'Movimentação não encontrada.'; end if;
  if v.tipo = 'estorno' then raise exception 'Não é possível estornar um estorno.'; end if;
  if v.tipo like 'transferencia%' then raise exception 'Para desfazer uma transferência, faça outra no sentido contrário.'; end if;
  if exists (select 1 from movimentacoes where estorno_de = p_id) then raise exception 'Esta movimentação já foi estornada.'; end if;
  if coalesce(trim(p_motivo), '') = '' then raise exception 'Informe o motivo do estorno.'; end if;
  insert into movimentacoes (obra_id, item_id, tipo, quantidade, custo_unitario, etapa_id, usuario_id,
                             aprovado_por, origem_tipo, origem_id, estorno_de, motivo)
  values (v.obra_id, v.item_id, 'estorno', v.quantidade, v.custo_unitario, v.etapa_id, auth.uid(),
          auth.uid(), v.origem_tipo, v.origem_id, v.id, trim(p_motivo))
  returning id into v_id;
  return v_id;
end $$;

create or replace function public.transferir_item(p_item uuid, p_origem uuid, p_destino uuid,
                                                  p_quantidade numeric, p_motivo text default null)
returns void language plpgsql security definer set search_path = public as $$
declare v_ref uuid := gen_random_uuid();
begin
  if not (public.eh_gestor(p_origem) and public.eh_gestor(p_destino)) then
    raise exception 'Você precisa ser gestor das duas obras.';
  end if;
  if p_origem = p_destino then raise exception 'Escolha obras diferentes.'; end if;
  insert into movimentacoes (obra_id, item_id, tipo, quantidade, custo_unitario, usuario_id, aprovado_por, origem_tipo, origem_id, motivo)
  select p_origem, p_item, 'transferencia_saida', p_quantidade, custo_medio, auth.uid(), auth.uid(), 'transferencia', v_ref, p_motivo
  from itens where id = p_item;
  insert into movimentacoes (obra_id, item_id, tipo, quantidade, custo_unitario, usuario_id, aprovado_por, origem_tipo, origem_id, motivo)
  select p_destino, p_item, 'transferencia_entrada', p_quantidade, custo_medio, auth.uid(), auth.uid(), 'transferencia', v_ref, p_motivo
  from itens where id = p_item;
end $$;

-- p_contagens: [{"item_id": "...", "contado": 12.5}, ...]
create or replace function public.ajustar_inventario(p_obra uuid, p_contagens jsonb) returns int
language plpgsql security definer set search_path = public as $$
declare r record; v_atual numeric; v_n int := 0; v_ref uuid := gen_random_uuid();
begin
  if not public.eh_gestor(p_obra) then raise exception 'Só o gestor faz inventário.'; end if;
  for r in select (e->>'item_id')::uuid as item_id, (e->>'contado')::numeric as contado
           from jsonb_array_elements(p_contagens) e
  loop
    if r.contado < 0 then raise exception 'Contagem não pode ser negativa.'; end if;
    select coalesce(quantidade, 0) into v_atual from estoque_saldos where obra_id = p_obra and item_id = r.item_id;
    v_atual := coalesce(v_atual, 0);
    if r.contado <> v_atual then
      insert into movimentacoes (obra_id, item_id, tipo, quantidade, usuario_id, aprovado_por, origem_tipo, origem_id, motivo)
      values (p_obra, r.item_id, case when r.contado > v_atual then 'ajuste_mais' else 'ajuste_menos' end,
              abs(r.contado - v_atual), auth.uid(), auth.uid(), 'inventario', v_ref, 'Inventário físico');
      v_n := v_n + 1;
    end if;
  end loop;
  return v_n;
end $$;

create or replace function public.decidir_retirada(p_id uuid, p_aprovar boolean, p_obs text default null)
returns void language plpgsql security definer set search_path = public as $$
declare v retiradas;
begin
  select * into v from retiradas where id = p_id for update;
  if v.id is null or not public.eh_gestor(v.obra_id) then raise exception 'Solicitação não encontrada.'; end if;
  if v.status <> 'pendente' then raise exception 'Esta solicitação já foi decidida.'; end if;
  if p_aprovar then
    insert into movimentacoes (obra_id, item_id, tipo, quantidade, custo_unitario, etapa_id, usuario_id,
                               aprovado_por, origem_tipo, origem_id, motivo)
    select v.obra_id, v.item_id, case when v.tipo = 'retirada' then 'saida_uso' else 'devolucao' end,
           v.quantidade, i.custo_medio, v.etapa_id, v.solicitante_id, auth.uid(), 'retirada', v.id, v.observacao
    from itens i where i.id = v.item_id;
  end if;
  update retiradas set status = case when p_aprovar then 'aprovada' else 'recusada' end,
         decidido_por = auth.uid(), decidido_em = now(),
         observacao = coalesce(nullif(trim(p_obs), ''), observacao)
  where id = p_id;
end $$;

create or replace function public.cancelar_retirada(p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  update retiradas set status = 'cancelada', decidido_em = now()
  where id = p_id and solicitante_id = auth.uid() and status = 'pendente';
  if not found then raise exception 'Solicitação não encontrada ou já decidida.'; end if;
end $$;

create or replace function public.emprestar_ferramenta(p_ferramenta uuid, p_obra uuid, p_profissional uuid,
                                                      p_prevista date default null)
returns uuid language plpgsql security definer set search_path = public as $$
declare f ferramentas; v_id uuid;
begin
  if not public.eh_gestor(p_obra) then raise exception 'Só o gestor empresta ferramentas.'; end if;
  select * into f from ferramentas where id = p_ferramenta for update;
  if f.id is null or f.gestor_id <> auth.uid() then raise exception 'Ferramenta não encontrada.'; end if;
  if f.estado <> 'disponivel' then raise exception 'Ferramenta não está disponível (%).', f.estado; end if;
  if p_profissional <> auth.uid() and not exists (
       select 1 from obra_membros where obra_id = p_obra and usuario_id = p_profissional and status = 'ativo') then
    raise exception 'O profissional precisa estar vinculado à obra.';
  end if;
  insert into emprestimos (ferramenta_id, obra_id, profissional_id, entregue_por, devolucao_prevista)
  values (p_ferramenta, p_obra, p_profissional, auth.uid(), p_prevista) returning id into v_id;
  update ferramentas set estado = 'em_uso', obra_id = p_obra where id = p_ferramenta;
  if f.plug_id is not null then
    update plugs set obra_id = p_obra where id = f.plug_id;
  end if;
  return v_id;
end $$;

-- Retorna o plug_id (se houver) para o site desligar a tomada
create or replace function public.devolver_ferramenta(p_emprestimo uuid, p_estado text, p_obs text default null)
returns uuid language plpgsql security definer set search_path = public as $$
declare e emprestimos; v_plug uuid;
begin
  select * into e from emprestimos where id = p_emprestimo for update;
  if e.id is null or not public.eh_gestor(e.obra_id) then raise exception 'Empréstimo não encontrado.'; end if;
  if e.devolvido_em is not null then raise exception 'Esta ferramenta já foi devolvida.'; end if;
  if p_estado not in ('ok','avariada') then raise exception 'Estado inválido.'; end if;
  update emprestimos set devolvido_em = now(), estado_devolucao = p_estado, observacao = nullif(trim(p_obs), '')
  where id = p_emprestimo;
  update ferramentas set estado = case when p_estado = 'ok' then 'disponivel' else 'manutencao' end
  where id = e.ferramenta_id returning plug_id into v_plug;
  return v_plug;
end $$;

-- ---------------------------------------------------------------------
-- COMPRAS
-- ---------------------------------------------------------------------
create or replace function public.mudar_status_requisicao(p_id uuid, p_status text) returns void
language plpgsql security definer set search_path = public as $$
declare r requisicoes;
begin
  select * into r from requisicoes where id = p_id for update;
  if r.id is null or not public.eh_gestor(r.obra_id) then raise exception 'Requisição não encontrada.'; end if;
  if not ((r.status = 'solicitado' and p_status in ('cotando','comprado','cancelado'))
       or (r.status = 'cotando'    and p_status in ('comprado','cancelado'))
       or (r.status = 'comprado'   and p_status = 'cancelado')) then
    raise exception 'Mudança de % para % não é permitida.', r.status, p_status;
  end if;
  update requisicoes set status = p_status where id = p_id;
end $$;

create or replace function public.escolher_cotacao(p_cotacao uuid) returns void
language plpgsql security definer set search_path = public as $$
declare c cotacoes;
begin
  select * into c from cotacoes where id = p_cotacao;
  if c.id is null or not public.eh_gestor(c.obra_id) then raise exception 'Cotação não encontrada.'; end if;
  update cotacoes set escolhida = (id = p_cotacao) where requisicao_id = c.requisicao_id;
end $$;

-- Entrega: cada item vira entrada no almoxarifado com o valor unitário informado
create or replace function public.entregar_requisicao(p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare r requisicoes; i record;
begin
  select * into r from requisicoes where id = p_id for update;
  if r.id is null or not public.eh_gestor(r.obra_id) then raise exception 'Requisição não encontrada.'; end if;
  if r.status <> 'comprado' then raise exception 'Marque a requisição como comprada antes da entrega.'; end if;
  if exists (select 1 from requisicao_itens where requisicao_id = p_id and (item_id is null or valor_unitario is null)) then
    raise exception 'Vincule cada linha a um item do almoxarifado e informe o valor unitário.';
  end if;
  for i in select * from requisicao_itens where requisicao_id = p_id loop
    insert into movimentacoes (obra_id, item_id, tipo, quantidade, custo_unitario, etapa_id, usuario_id,
                               aprovado_por, origem_tipo, origem_id)
    values (r.obra_id, i.item_id, 'entrada_compra', i.quantidade, i.valor_unitario, r.etapa_id,
            auth.uid(), auth.uid(), 'requisicao', r.id);
  end loop;
  update requisicoes set status = 'entregue' where id = p_id;
end $$;

-- ---------------------------------------------------------------------
-- PLUGS
-- ---------------------------------------------------------------------
-- Retorna null se pode, ou o motivo da recusa (usada pela Edge Function "plug")
create or replace function public.motivo_bloqueio_plug(p_plug uuid, p_ligar boolean) returns text
language plpgsql stable security definer set search_path = public as $$
declare p plugs; v_status text;
begin
  select * into p from plugs where id = p_plug;
  if p.id is null or not public.pode_ver(p.obra_id) then return 'Tomada não encontrada.'; end if;
  select status into v_status from obras where id = p.obra_id;
  if public.eh_gestor(p.obra_id) then
    if p_ligar and v_status = 'finalizada' then return 'Obra finalizada: só é possível desligar.'; end if;
    return null;
  end if;
  if not exists (select 1 from ferramentas f join emprestimos e on e.ferramenta_id = f.id and e.devolvido_em is null
                 where f.plug_id = p_plug and e.profissional_id = auth.uid()) then
    return 'Você só controla tomadas de ferramentas emprestadas a você.';
  end if;
  if v_status = 'finalizada' then return 'Obra finalizada.'; end if;
  if p_ligar and not public.dentro_horario(p.obra_id) then return 'Fora do horário da obra.'; end if;
  return null;
end $$;

-- ---------------------------------------------------------------------
-- PAINEL
-- ---------------------------------------------------------------------
create or replace function public.resumo_obra(p_obra uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare
  v_gestor boolean := public.eh_gestor(p_obra);
  v_mes date := date_trunc('month', now() at time zone 'America/Sao_Paulo')::date;
  v_res jsonb;
  v_energia_total numeric; v_material numeric; v_mao numeric;
begin
  if not public.pode_ver(p_obra) then raise exception 'Sem acesso a esta obra.'; end if;

  select coalesce(sum(custo), 0) into v_energia_total from vw_energia_diaria where obra_id = p_obra;
  select coalesce(sum(sinal * quantidade * coalesce(custo_unitario, 0)), 0) into v_material
    from movimentacoes where obra_id = p_obra and origem_tipo = 'requisicao';
  select coalesce(sum(valor), 0) into v_mao from pagamentos where obra_id = p_obra;

  v_res := jsonb_build_object(
    'progresso', (select coalesce(round(avg(percentual)), 0) from etapas where obra_id = p_obra),
    'etapas', (select jsonb_agg(jsonb_build_object('numero', numero, 'nome', nome, 'percentual', percentual) order by numero)
               from etapas where obra_id = p_obra),
    'energia', jsonb_build_object(
      'potencia_atual_w', (select coalesce(sum(potencia_atual_w), 0) from plugs where obra_id = p_obra and online),
      'kwh_mes',  (select coalesce(sum(kwh), 0) from vw_energia_diaria where obra_id = p_obra and dia >= v_mes),
      'custo_mes', (select coalesce(sum(custo), 0) from vw_energia_diaria where obra_id = p_obra and dia >= v_mes),
      'plugs', (select coalesce(jsonb_agg(jsonb_build_object('id', id, 'nome', nome, 'online', online, 'ligado', ligado,
                       'potencia_w', potencia_atual_w, 'ultima_leitura_em', ultima_leitura_em) order by nome), '[]')
                from plugs where obra_id = p_obra)),
    'alertas_estoque', (select coalesce(jsonb_agg(jsonb_build_object('item', i.nome, 'saldo', coalesce(s.quantidade, 0),
                              'minimo', i.estoque_minimo, 'unidade', i.unidade)), '[]')
                        from itens i
                        left join estoque_saldos s on s.item_id = i.id and s.obra_id = p_obra
                        where i.gestor_id = (select gestor_id from obras where id = p_obra)
                          and i.ativo and i.tipo <> 'ferramenta' and i.estoque_minimo > 0
                          and coalesce(s.quantidade, 0) < i.estoque_minimo
                          and exists (select 1 from movimentacoes m where m.obra_id = p_obra and m.item_id = i.id)),
    'pendencias', jsonb_build_object(
      'convites_pendentes', case when v_gestor then (select count(*) from convites where obra_id = p_obra and status = 'pendente' and expira_em > now()) end,
      'retiradas_pendentes', (select count(*) from retiradas where obra_id = p_obra and status = 'pendente'
                               and (v_gestor or solicitante_id = auth.uid())),
      'requisicoes_abertas', (select count(*) from requisicoes where obra_id = p_obra and status in ('solicitado','cotando','comprado')
                               and (v_gestor or solicitante_id = auth.uid())),
      'ferramentas_emprestadas', (select count(*) from emprestimos where obra_id = p_obra and devolvido_em is null
                                   and (v_gestor or profissional_id = auth.uid())))
  );

  if v_gestor then
    v_res := v_res || jsonb_build_object('financeiro', jsonb_build_object(
      'orcamento', (select orcamento_total from obras where id = p_obra),
      'material', v_material, 'mao_de_obra', v_mao, 'energia', v_energia_total,
      'gasto_total', v_material + v_mao + v_energia_total));
  end if;
  return v_res;
end $$;

-- Etapa "em execução" = primeira não concluída (usada pelo coletor de energia)
create or replace function public.etapa_atual(p_obra uuid) returns uuid
language sql stable security definer set search_path = public as $$
  select id from etapas where obra_id = p_obra and percentual < 100 order by numero limit 1;
$$;

-- ---------------------------------------------------------------------
-- PERMISSÕES DE EXECUÇÃO
-- ---------------------------------------------------------------------
revoke execute on all functions in schema public from public, anon;
grant execute on all functions in schema public to authenticated, service_role;
revoke execute on function public.verificar_codigo_recuperacao(text, text) from authenticated;
revoke execute on function public.gestor_pode_resetar(uuid, uuid) from authenticated;
revoke execute on function public.etapa_atual(uuid) from authenticated;

-- ---------------------------------------------------------------------
-- USADAS SÓ PELAS EDGE FUNCTIONS (service_role)
-- ---------------------------------------------------------------------
create or replace function public.definir_codigo_recuperacao(p_usuario uuid, p_codigo text) returns void
language plpgsql security definer set search_path = public, extensions as $$
declare v_cod text := upper(regexp_replace(p_codigo, '[^0-9A-Za-z]', '', 'g'));
begin
  insert into usuarios_segredos (usuario_id, codigo_hash)
  values (p_usuario, crypt(v_cod, gen_salt('bf')))
  on conflict (usuario_id) do update set codigo_hash = excluded.codigo_hash, atualizado_em = now();
end $$;

create or replace function public.encerrar_sessoes(p_usuario uuid) returns void
language plpgsql security definer set search_path = public, auth as $$
begin
  delete from auth.sessions where user_id = p_usuario;
end $$;

revoke execute on function public.definir_codigo_recuperacao(uuid, text) from public, anon, authenticated;
revoke execute on function public.encerrar_sessoes(uuid) from public, anon, authenticated;
grant execute on function public.definir_codigo_recuperacao(uuid, text) to service_role;
grant execute on function public.encerrar_sessoes(uuid) to service_role;
