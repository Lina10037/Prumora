-- PRUMORA V6: cole este arquivo inteiro no SQL Editor do Supabase e clique em Run.
-- Rode DEPOIS do ATUALIZAR_V5.sql. Pode rodar mais de uma vez sem problema.

-- =====================================================================
-- PRUMORA v6
--  * Retirada de material sai na hora; só precisa do gestor quando o
--    material está marcado assim, quando passa do limite por pedido
--    ou quando é EPI fora do prazo
--  * Código de identificação para cada funcionário vinculado (FUN-00001)
--  * Conta de gestor pode trocar para o modo profissional (e voltar):
--    só no modo profissional vê as obras em que foi vinculado por outro gestor
-- Rode depois do ATUALIZAR_V5.sql. Pode rodar mais de uma vez.
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1. RETIRADA SEM APROVAÇÃO (a não ser que o gestor peça)
-- ---------------------------------------------------------------------
alter table public.itens
  add column if not exists retirada_aprova boolean not null default false,
  add column if not exists retirada_max numeric(14,3) check (retirada_max is null or retirada_max > 0);
alter table public.retiradas add column if not exists aguarda text, add column if not exists automatica boolean not null default false;

-- efetiva a retirada/devolução (estoque e EPI). Usada na aprovação do gestor e na saída automática.
create or replace function public.efetivar_retirada(p_id uuid, p_liberar_prazo boolean) returns void
language plpgsql security definer set search_path = public as $$
declare v retiradas; v_tipo text;
begin
  select * into v from retiradas where id = p_id;
  select tipo into v_tipo from itens where id = v.item_id;
  if v_tipo = 'epi' and v.tipo = 'retirada' then
    perform public.registrar_entrega_epi(v.obra_id, v.item_id, coalesce(v.para_usuario_id, v.solicitante_id), v.quantidade,
                                         p_liberar_prazo, v.id, v.observacao);
  else
    insert into movimentacoes (obra_id, item_id, tipo, quantidade, custo_unitario, etapa_id, usuario_id,
                               aprovado_por, origem_tipo, origem_id, motivo, ferramenta_id, aberta)
    select v.obra_id, v.item_id, case when v.tipo = 'retirada' then 'saida_uso' else 'devolucao' end,
           v.quantidade, i.custo_medio, v.etapa_id, v.solicitante_id, coalesce(v.decidido_por, v.solicitante_id), 'retirada', v.id, v.observacao,
           v.ferramenta_id, v.aberta
    from itens i where i.id = v.item_id;
  end if;
end $$;

-- antes de gravar: decide se sai na hora ou espera o gestor
create or replace function public.trg_retirada_decide() returns trigger
language plpgsql security definer set search_path = public as $$
declare i itens;
begin
  new.status := 'pendente'; new.automatica := false; new.decidido_por := null; new.decidido_em := null; new.epi_liberado_por := null;
  select * into i from itens where id = new.item_id;
  new.aguarda := case
    when new.epi_alerta is not null then 'EPI fora do prazo'
    when i.retirada_aprova then 'material com aprovação do gestor'
    when new.tipo = 'retirada' and i.retirada_max is not null and new.quantidade > i.retirada_max
      then format('acima do limite de %s %s por pedido', trim(to_char(i.retirada_max, 'FM999999990.###')), i.unidade)
    else null end;
  if new.aguarda is null then
    new.status := 'aprovada'; new.automatica := true; new.decidido_em := now(); new.decidido_por := new.solicitante_id;
  end if;
  return new;
end $$;
drop policy if exists retiradas_criar on public.retiradas;
create policy retiradas_criar on public.retiradas for insert to authenticated
  with check (solicitante_id = auth.uid() and status in ('pendente','aprovada') and public.pode_ver(obra_id));
drop trigger if exists b_retirada_decide on public.retiradas;
create trigger b_retirada_decide before insert on public.retiradas for each row execute function public.trg_retirada_decide();

create or replace function public.trg_retirada_efetiva() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.automatica and new.status = 'aprovada' then perform public.efetivar_retirada(new.id, false); end if;
  return null;
end $$;
drop trigger if exists x_retirada_efetiva on public.retiradas;
create trigger x_retirada_efetiva after insert on public.retiradas for each row execute function public.trg_retirada_efetiva();

create or replace function public.decidir_retirada(p_id uuid, p_aprovar boolean, p_obs text default null, p_liberar_prazo boolean default false)
returns void language plpgsql security definer set search_path = public as $$
declare v retiradas; v_tipo text; v_bloq text;
begin
  select * into v from retiradas where id = p_id for update;
  if v.id is null or not public.eh_gestor(v.obra_id) then raise exception 'Solicitação não encontrada.'; end if;
  if v.status <> 'pendente' then raise exception 'Esta solicitação já foi decidida.'; end if;
  select tipo into v_tipo from itens where id = v.item_id;
  if v_tipo = 'epi' and v.tipo = 'retirada' then
    v_bloq := public.epi_bloqueio(v.obra_id, v.item_id, coalesce(v.para_usuario_id, v.solicitante_id));
  end if;
  update retiradas set status = case when p_aprovar then 'aprovada' else 'recusada' end,
         decidido_por = auth.uid(), decidido_em = now(), observacao = coalesce(nullif(trim(p_obs), ''), observacao),
         epi_liberado_por = case when p_aprovar and v_bloq is not null then auth.uid() end
  where id = p_id;
  if p_aprovar then perform public.efetivar_retirada(p_id, p_liberar_prazo); end if;
  if v_tipo = 'epi' then
    perform notificar(coalesce(v.para_usuario_id, v.solicitante_id), v.obra_id, 'epi',
      format('Sua EPI "%s" foi %s em "%s".', (select nome from itens where id = v.item_id),
             case when p_aprovar then 'liberada' else 'recusada' end, obra_nome(v.obra_id)), 'almoxarifado');
  end if;
end $$;

-- aviso ao gestor só quando o pedido fica esperando por ele
create or replace function public.trg_notificacoes() returns trigger
language plpgsql security definer set search_path = public as $$
declare v_quem text := public.nome_de(auth.uid()); r record;
begin
  if tg_table_name = 'convites' then
    if tg_op = 'INSERT' then
      perform notificar(new.convidado_id, null, 'convite',
        format('%s convidou você para a obra "%s" como %s.', public.nome_de(new.convidado_por), obra_nome(new.obra_id), new.funcao));
    elsif new.status <> old.status and new.status in ('aceito','recusado') then
      perform notificar(gestor_de(new.obra_id), new.obra_id, 'convite_resposta',
        format('%s %s o convite para "%s".', public.nome_de(new.convidado_id),
               case new.status when 'aceito' then 'aceitou' else 'recusou' end, obra_nome(new.obra_id)), 'equipe');
    end if;

  elsif tg_table_name = 'retiradas' then
    if tg_op = 'INSERT' and new.status = 'pendente' then
      perform notificar(gestor_de(new.obra_id), new.obra_id, 'retirada',
        format('%s pediu %s de material em "%s"%s.', v_quem,
               case new.tipo when 'retirada' then 'retirada' else 'devolução' end, obra_nome(new.obra_id),
               coalesce(' (' || new.aguarda || ')', '')), 'almoxarifado');
    elsif tg_op = 'UPDATE' and new.status <> old.status and new.status in ('aprovada','recusada') then
      perform notificar(new.solicitante_id, new.obra_id, 'retirada_decisao',
        format('Seu pedido de %s foi %s.', case new.tipo when 'retirada' then 'retirada' else 'devolução' end,
               case new.status when 'aprovada' then 'aprovado' else 'recusado' end), 'almoxarifado');
    end if;

  elsif tg_table_name = 'requisicoes' then
    if tg_op = 'INSERT' then
      perform notificar(gestor_de(new.obra_id), new.obra_id, 'requisicao',
        format('%s abriu uma requisição de compra (urgência %s) em "%s".', v_quem,
               case new.urgencia when 'media' then 'média' else new.urgencia end, obra_nome(new.obra_id)), 'compras');
    elsif new.status <> old.status then
      perform notificar(new.solicitante_id, new.obra_id, 'requisicao_status',
        format('Sua requisição de compra agora está: %s.', replace(new.status, '_', ' ')), 'compras');
    end if;

  elsif tg_table_name = 'emprestimos' then
    if tg_op = 'INSERT' then
      perform notificar(new.profissional_id, new.obra_id, 'emprestimo',
        format('Uma ferramenta foi emprestada para você em "%s".', obra_nome(new.obra_id)), 'ferramentas');
    end if;

  elsif tg_table_name = 'liberacoes_edicao' then
    if tg_op <> 'INSERT' then return null; end if;
    for r in select usuario_id from obra_membros
             where obra_id = new.obra_id and status = 'ativo' and (new.usuario_id is null or usuario_id = new.usuario_id) loop
      perform notificar(r.usuario_id, new.obra_id, 'liberacao',
        format('Edição liberada em "%s" até %s: %s.', obra_nome(new.obra_id),
               to_char(new.fim at time zone 'America/Sao_Paulo', 'DD/MM HH24:MI'), new.motivo));
    end loop;

  elsif tg_table_name = 'obras' then
    if tg_op = 'UPDATE' then
      if new.status <> old.status and (new.status = 'finalizada' or old.status = 'finalizada') then
        for r in select usuario_id from obra_membros where obra_id = new.id and status = 'ativo' loop
          perform notificar(r.usuario_id, new.id, 'obra_status',
            format('A obra "%s" foi %s.', new.nome, case when new.status = 'finalizada' then 'finalizada' else 'reaberta' end));
        end loop;
      end if;
    end if;

  elsif tg_table_name = 'tarefas' then
    if new.responsavel_id is not null then
      if tg_op = 'INSERT' then
        perform notificar(new.responsavel_id, new.obra_id, 'tarefa',
          format('Nova tarefa para você em "%s": %s.', obra_nome(new.obra_id), new.titulo), 'cronograma');
      elsif new.responsavel_id is distinct from old.responsavel_id then
        perform notificar(new.responsavel_id, new.obra_id, 'tarefa',
          format('Nova tarefa para você em "%s": %s.', obra_nome(new.obra_id), new.titulo), 'cronograma');
      end if;
    end if;
  end if;
  return null;
end $$;



-- ---------------------------------------------------------------------
-- 2. CÓDIGO DO FUNCIONÁRIO (só para quem está vinculado a obra)
-- ---------------------------------------------------------------------
create sequence if not exists public.seq_funcionario;
alter table public.usuarios add column if not exists codigo text;
create unique index if not exists usuarios_codigo on public.usuarios (codigo) where codigo is not null;

create or replace function public.trg_codigo_funcionario() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.status = 'ativo' and coalesce(new.papel, 'profissional') = 'profissional' then
    perform set_config('prumora.codigo', 'sim', true);
    update usuarios set codigo = 'FUN-' || lpad(nextval('public.seq_funcionario')::text, 5, '0')
    where id = new.usuario_id and codigo is null;
    perform set_config('prumora.codigo', '', true);
  end if;
  return null;
end $$;
drop trigger if exists x_codigo_funcionario on public.obra_membros;
create trigger x_codigo_funcionario after insert or update of status, papel on public.obra_membros
  for each row execute function public.trg_codigo_funcionario();
update public.usuarios u set codigo = 'FUN-' || lpad(nextval('public.seq_funcionario')::text, 5, '0')
where u.codigo is null and exists (select 1 from public.obra_membros m where m.usuario_id = u.id and m.status = 'ativo' and m.papel = 'profissional');

-- busca por código lido: material, ferramenta ou funcionário da obra (crachá)
create or replace function public.buscar_codigo(p_obra uuid, p_codigo text) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare v_gestor uuid; v_cod text := upper(regexp_replace(trim(coalesce(p_codigo, '')), '\s', '', 'g')); r jsonb;
begin
  if not public.pode_ver(p_obra) then raise exception 'Sem acesso a esta obra.'; end if;
  if v_cod = '' then return null; end if;
  v_gestor := gestor_de(p_obra);
  select jsonb_build_object('tipo', 'material', 'id', id, 'nome', nome, 'codigo', codigo, 'unidade', unidade) into r
    from itens where gestor_id = v_gestor and (upper(codigo) = v_cod or v_cod = any(codigos_barras)) limit 1;
  if r is null then
    select jsonb_build_object('tipo', 'ferramenta', 'id', id, 'nome', nome, 'codigo', codigo, 'estado', estado) into r
      from ferramentas where gestor_id = v_gestor
        and (upper(codigo) = v_cod or upper(coalesce(patrimonio, '')) = v_cod or v_cod = any(codigos_barras)) limit 1;
  end if;
  if r is null then
    select jsonb_build_object('tipo', 'pessoa', 'id', u.id, 'nome', u.nome_exibicao, 'usuario', u.usuario, 'codigo', u.codigo, 'funcao', m.funcao) into r
      from usuarios u join obra_membros m on m.usuario_id = u.id
      where m.obra_id = p_obra and m.status = 'ativo' and upper(u.codigo) = v_cod limit 1;
  end if;
  return r;
end $$;

-- ---------------------------------------------------------------------
-- 3. MODO GESTOR / MODO PROFISSIONAL (só conta de gestor troca)
-- ---------------------------------------------------------------------
alter table public.usuarios add column if not exists modo text;
update public.usuarios set modo = perfil where modo is null;
alter table public.usuarios alter column modo set default 'gestor';
alter table public.usuarios drop constraint if exists usuarios_modo_check;
alter table public.usuarios add constraint usuarios_modo_check
  check (modo = perfil or (perfil = 'gestor' and modo in ('gestor','profissional')));
create or replace function public.trg_modo_padrao() returns trigger language plpgsql as $$
begin
  if new.modo is null or tg_op = 'INSERT' then new.modo := new.perfil; end if;
  return new;
end $$;
drop trigger if exists a_modo_padrao on public.usuarios;
create trigger a_modo_padrao before insert on public.usuarios for each row execute function public.trg_modo_padrao();

create or replace function public.definir_modo(p_modo text) returns text
language plpgsql security definer set search_path = public as $$
begin
  if p_modo not in ('gestor','profissional') then raise exception 'Modo inválido.'; end if;
  if (select perfil from usuarios where id = auth.uid()) <> 'gestor' then
    raise exception 'Conta de profissional não troca de modo. Para ter obras próprias, crie uma conta de gestor.';
  end if;
  update usuarios set modo = p_modo, atualizado_em = now() where id = auth.uid();
  return p_modo;
end $$;

-- o próprio usuário não muda o código (perfil e login já são travados) (só as rotinas do sistema)
create or replace function public.trg_usuario_protege() returns trigger language plpgsql as $$
begin
  if auth.uid() is not null and coalesce(current_setting('prumora.codigo', true), '') <> 'sim' then
    new.codigo := old.codigo;
  end if;
  return new;
end $$;
drop trigger if exists a_usuario_protege on public.usuarios;
create trigger a_usuario_protege before update on public.usuarios for each row execute function public.trg_usuario_protege();

-- membro só enxerga a obra de outro gestor no modo profissional (o financeiro continua no modo gestor)
create or replace function public.eh_membro(p_obra uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from obra_membros m join usuarios u on u.id = m.usuario_id
                 where m.obra_id = p_obra and m.usuario_id = auth.uid() and m.status = 'ativo'
                   and (m.papel = 'financeiro' or u.perfil = 'profissional' or u.modo = 'profissional'));
$$;

-- convite: conta de gestor também pode entrar como profissional (aceita no modo profissional)
drop function if exists public.convidar(uuid, text, text, text[], text, text, text, numeric, text, uuid);
create or replace function public.convidar(p_obra uuid, p_usuario text, p_funcao text,
  p_especialidades text[] default '{}', p_mensagem text default null, p_papel text default 'profissional',
  p_forma text default null, p_valor numeric default null, p_proposta text default null, p_etapa uuid default null)
returns uuid language plpgsql security definer set search_path = public as $$
declare v_prof usuarios; v_id uuid; v_login text := lower(trim(leading '@' from trim(p_usuario)));
begin
  if not public.eh_gestor(p_obra) then raise exception 'Só o gestor da obra pode convidar.'; end if;
  if (select status from obras where id = p_obra) = 'finalizada' then raise exception 'Obra finalizada não recebe novos membros.'; end if;
  if p_papel not in ('profissional','financeiro') then raise exception 'Papel inválido.'; end if;
  select * into v_prof from usuarios where usuario = v_login and ativo;
  if v_prof.id is null then raise exception 'Não existe usuário @%. Confira o nome de usuário.', v_login; end if;
  if v_prof.id = auth.uid() then raise exception 'Você já é o gestor desta obra.'; end if;
  if p_papel = 'profissional' and coalesce(array_length(p_especialidades, 1), 0) = 0 then
    raise exception 'Marque pelo menos uma especialidade (pedreiro, eletricista...).';
  end if;
  if p_papel = 'profissional' and exists (select 1 from vinculos_internos where gestor_id = auth.uid() and usuario_id = v_prof.id and status = 'ativo') then
    raise exception '% é funcionário interno: use "Adicionar funcionário interno", sem convite.', v_prof.nome_exibicao;
  end if;
  if p_papel = 'profissional' then
    if p_forma is null or p_forma not in ('diaria','semanal','mensal','empreitada') then
      raise exception 'Autônomo precisa de proposta: escolha a forma de pagamento (diária, semanal, mensal ou empreitada).';
    end if;
    if coalesce(p_valor, 0) <= 0 then raise exception 'Informe o valor da proposta.'; end if;
    if p_forma = 'empreitada' and p_etapa is null then raise exception 'Na empreitada, escolha a etapa combinada.'; end if;
  end if;
  if exists (select 1 from obra_membros where obra_id = p_obra and usuario_id = v_prof.id and status = 'ativo') then
    raise exception '% já faz parte desta obra.', v_prof.nome_exibicao;
  end if;
  update convites set status = 'expirado' where obra_id = p_obra and convidado_id = v_prof.id and status = 'pendente' and expira_em < now();
  if exists (select 1 from convites where obra_id = p_obra and convidado_id = v_prof.id and status = 'pendente') then
    raise exception 'Já existe um convite pendente para % nesta obra.', v_prof.nome_exibicao;
  end if;
  insert into convites (obra_id, convidado_id, convidado_por, funcao, etapas, especialidades, papel, mensagem)
  values (p_obra, v_prof.id, auth.uid(), coalesce(nullif(trim(p_funcao), ''), array_to_string(p_especialidades, ', ')), '{}',
          coalesce(p_especialidades, '{}'), p_papel, nullif(trim(p_mensagem), ''))
  returning id into v_id;
  if p_papel = 'profissional' then
    insert into propostas (obra_id, usuario_id, convite_id, forma, valor, etapa_id, descricao)
    values (p_obra, v_prof.id, v_id, p_forma, p_valor, p_etapa, nullif(trim(p_proposta), ''));
  end if;
  return v_id;
end $$;

create or replace function public.registrar_interno(p_usuario text, p_comprovante text, p_forma text, p_valor numeric,
  p_cargo text default null, p_matricula text default null) returns uuid
language plpgsql security definer set search_path = public as $$
declare v_prof usuarios; v_id uuid; v_login text := lower(trim(leading '@' from trim(p_usuario)));
begin
  if public.meu_perfil() <> 'gestor' then raise exception 'Só gestor cadastra funcionário interno.'; end if;
  select * into v_prof from usuarios where usuario = v_login and ativo;
  if v_prof.id is null then raise exception 'Não existe usuário @%.', v_login; end if;
  if coalesce(trim(p_comprovante), '') = '' or split_part(p_comprovante, '/', 1) <> auth.uid()::text then
    raise exception 'Envie a foto do comprovante do vínculo (registro, contrato ou crachá).';
  end if;
  if p_forma not in ('diaria','semanal','mensal') then raise exception 'Forma de pagamento inválida.'; end if;
  if coalesce(p_valor, 0) <= 0 then raise exception 'Informe o salário / valor.'; end if;
  if exists (select 1 from vinculos_internos where gestor_id = auth.uid() and usuario_id = v_prof.id and status in ('pendente','ativo')) then
    raise exception '% já tem vínculo interno (ativo ou aguardando confirmação).', v_prof.nome_exibicao;
  end if;
  insert into vinculos_internos (gestor_id, usuario_id, cargo, matricula, comprovante, forma, valor)
  values (auth.uid(), v_prof.id, nullif(trim(p_cargo), ''), nullif(trim(p_matricula), ''), p_comprovante, p_forma, p_valor)
  returning id into v_id;
  perform notificar(v_prof.id, null, 'vinculo',
    format('%s registrou você como funcionário interno. Abra o início para confirmar.', nome_de(auth.uid())), 'painel');
  return v_id;
end $$;

-- Permissões
grant usage, select on all sequences in schema public to authenticated, service_role;
grant execute on all functions in schema public to authenticated, service_role;
revoke execute on function public.efetivar_retirada(uuid, boolean) from authenticated;
revoke execute on all functions in schema public from anon;

notify pgrst, 'reload schema';
