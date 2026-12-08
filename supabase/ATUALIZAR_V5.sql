-- PRUMORA V5: cole este arquivo inteiro no SQL Editor do Supabase e clique em Run.
-- Rode DEPOIS do ATUALIZAR_V4.sql. Pode rodar mais de uma vez sem problema.

-- =====================================================================
-- PRUMORA v5
--  * EPI: retornável ou não, prazo mínimo entre retiradas por pessoa,
--    quem está com cada EPI, última retirada (quando e em qual obra),
--    retirada antes do prazo só com liberação do gestor
--  * Auditoria: só o gestor apaga
--  * Projeto da obra: planta baixa, imagens 3D, links (Drive) e 360/3D
--    na obra, nas etapas e nas tarefas
-- Rode depois do ATUALIZAR_V4.sql. Pode rodar mais de uma vez.
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1. EPI
-- ---------------------------------------------------------------------
alter table public.itens
  add column if not exists epi_retornavel boolean not null default false,
  add column if not exists epi_prazo_dias int check (epi_prazo_dias is null or epi_prazo_dias > 0),
  add column if not exists epi_ca text;

alter table public.retiradas
  add column if not exists para_usuario_id uuid references public.usuarios(id),
  add column if not exists epi_alerta text,
  add column if not exists epi_liberado_por uuid references public.usuarios(id);

create table if not exists public.epi_entregas (
  id                  uuid primary key default gen_random_uuid(),
  obra_id             uuid not null references public.obras(id) on delete cascade,
  item_id             uuid not null references public.itens(id),
  usuario_id          uuid not null references public.usuarios(id),
  quantidade          numeric(14,3) not null check (quantidade > 0),
  retornavel          boolean not null default false,
  retirada_id         uuid references public.retiradas(id) on delete set null,
  entregue_por        uuid references public.usuarios(id),
  entregue_em         timestamptz not null default now(),
  fora_do_prazo       boolean not null default false,
  liberado_por        uuid references public.usuarios(id),
  devolvido_em        timestamptz,
  estado_devolucao    text check (estado_devolucao is null or estado_devolucao in ('bom','danificado','perdido')),
  recebido_por        uuid references public.usuarios(id),
  observacao          text
);
create index if not exists epi_ent_usuario on public.epi_entregas (usuario_id, item_id, entregue_em desc);
create index if not exists epi_ent_obra on public.epi_entregas (obra_id, devolvido_em);
alter table public.epi_entregas enable row level security;
drop policy if exists epi_ver on public.epi_entregas;
create policy epi_ver on public.epi_entregas for select to authenticated
  using (usuario_id = auth.uid() or public.eh_gestor(obra_id) or public.eh_responsavel(obra_id));

-- última EPI da pessoa (mesmo item ou qualquer EPI) nas obras do mesmo gestor
create or replace function public.ultima_epi(p_obra uuid, p_usuario uuid, p_item uuid default null) returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object('id', e.id, 'item', i.nome, 'item_id', e.item_id, 'obra', o.nome, 'obra_id', o.id,
           'data', e.entregue_em, 'dias', (now()::date - e.entregue_em::date), 'devolvido', e.devolvido_em is not null)
  from epi_entregas e join itens i on i.id = e.item_id join obras o on o.id = e.obra_id
  where e.usuario_id = p_usuario and o.gestor_id = gestor_de(p_obra)
    and (p_item is null or e.item_id = p_item)
    and (public.eh_gestor(p_obra) or public.eh_responsavel(p_obra) or p_usuario = auth.uid())
  order by e.entregue_em desc limit 1;
$$;

-- texto do bloqueio por prazo (null = pode retirar)
create or replace function public.epi_bloqueio(p_obra uuid, p_item uuid, p_usuario uuid) returns text
language plpgsql stable security definer set search_path = public as $$
declare v_item itens; u jsonb;
begin
  select * into v_item from itens where id = p_item;
  if v_item.tipo <> 'epi' or v_item.epi_prazo_dias is null then return null; end if;
  u := public.ultima_epi(p_obra, p_usuario, p_item);
  if u is null or (u->>'dias')::int >= v_item.epi_prazo_dias then return null; end if;
  return format('%s pegou "%s" há %s dia(s) em "%s" (prazo mínimo: %s dias). Só o gestor pode liberar.',
    nome_de(p_usuario), v_item.nome, u->>'dias', u->>'obra', v_item.epi_prazo_dias);
end $$;

create or replace function public.trg_retirada_valida() returns trigger
language plpgsql security definer set search_path = public as $$
declare v_item itens; v_aberto numeric;
begin
  select * into v_item from itens where id = new.item_id;
  if v_item.tipo = 'acessorio' and new.tipo = 'retirada' and new.ferramenta_id is null then
    raise exception 'Informe em qual ferramenta o acessório "%" será usado.', v_item.nome;
  end if;
  if new.tipo = 'retirada' and new.etapa_id is null and not v_item.uso_geral and v_item.tipo not in ('acessorio','epi') then
    raise exception '"%" não é de uso geral: informe a etapa ou tarefa onde será usado.', v_item.nome;
  end if;
  if v_item.tipo = 'epi' and new.tipo = 'retirada' then
    new.para_usuario_id := coalesce(new.para_usuario_id, new.solicitante_id);
    if new.para_usuario_id <> new.solicitante_id and not (public.eh_gestor(new.obra_id) or public.eh_responsavel(new.obra_id)) then
      raise exception 'Você só pode pedir EPI para você mesmo.';
    end if;
    if not exists (select 1 from obra_membros where obra_id = new.obra_id and usuario_id = new.para_usuario_id and status = 'ativo')
       and not public.eh_gestor(new.obra_id) then
      raise exception 'A EPI precisa ser para alguém da equipe da obra.';
    end if;
    new.epi_alerta := public.epi_bloqueio(new.obra_id, new.item_id, new.para_usuario_id);
  end if;
  if new.tipo = 'retirada' then
    select aberto into v_aberto from estoque_saldos where obra_id = new.obra_id and item_id = new.item_id;
    if coalesce(v_aberto, 0) > 0 and new.quantidade < v_aberto then
      raise exception 'Tem % % de "%" aberto no almoxarifado: pegue o aberto junto (quantidade mínima %).',
        v_aberto, v_item.unidade, v_item.nome, v_aberto;
    end if;
  end if;
  return new;
end $$;

-- grava a entrega da EPI e a saída do estoque
create or replace function public.registrar_entrega_epi(p_obra uuid, p_item uuid, p_usuario uuid, p_quantidade numeric,
  p_liberar boolean, p_retirada uuid, p_obs text) returns uuid
language plpgsql security definer set search_path = public as $$
declare v_item itens; v_bloq text; v_id uuid;
begin
  select * into v_item from itens where id = p_item;
  v_bloq := public.epi_bloqueio(p_obra, p_item, p_usuario);
  if v_bloq is not null and not coalesce(p_liberar, false) then raise exception 'EPI fora do prazo: %', v_bloq; end if;
  if v_bloq is not null and not public.eh_gestor(p_obra) then raise exception 'Fora do prazo: só o gestor pode liberar esta EPI.'; end if;
  insert into movimentacoes (obra_id, item_id, tipo, quantidade, custo_unitario, usuario_id, aprovado_por, origem_tipo, origem_id, motivo)
  values (p_obra, p_item, 'saida_uso', p_quantidade, v_item.custo_medio, p_usuario, auth.uid(), 'epi', p_retirada,
          'EPI para ' || nome_de(p_usuario) || coalesce(' · ' || nullif(trim(p_obs), ''), ''));
  insert into epi_entregas (obra_id, item_id, usuario_id, quantidade, retornavel, retirada_id, entregue_por, fora_do_prazo, liberado_por, observacao)
  values (p_obra, p_item, p_usuario, p_quantidade, v_item.epi_retornavel, p_retirada, auth.uid(), v_bloq is not null,
          case when v_bloq is not null then auth.uid() end, nullif(trim(p_obs), ''))
  returning id into v_id;
  return v_id;
end $$;

-- gestor (ou o responsável da obra, dentro do prazo) entrega direto
create or replace function public.entregar_epi(p_obra uuid, p_item uuid, p_usuario uuid, p_quantidade numeric default 1,
  p_liberar_prazo boolean default false, p_obs text default null) returns uuid
language plpgsql security definer set search_path = public as $$
begin
  if not (public.eh_gestor(p_obra) or public.eh_responsavel(p_obra)) then raise exception 'Só o gestor ou o responsável da obra entrega EPI.'; end if;
  if (select tipo from itens where id = p_item) <> 'epi' then raise exception 'Este item não é EPI.'; end if;
  if coalesce(p_quantidade, 0) <= 0 then raise exception 'Informe a quantidade.'; end if;
  if not exists (select 1 from obra_membros where obra_id = p_obra and usuario_id = p_usuario and status = 'ativo') then
    raise exception 'A pessoa precisa estar na equipe da obra.';
  end if;
  return public.registrar_entrega_epi(p_obra, p_item, p_usuario, p_quantidade, p_liberar_prazo, null, p_obs);
end $$;

-- aprovação de retirada: EPI vira entrega; fora do prazo exige liberação explícita do gestor
drop function if exists public.decidir_retirada(uuid, boolean, text);
create or replace function public.decidir_retirada(p_id uuid, p_aprovar boolean, p_obs text default null, p_liberar_prazo boolean default false)
returns void language plpgsql security definer set search_path = public as $$
declare v retiradas; v_tipo text; v_bloq text;
begin
  select * into v from retiradas where id = p_id for update;
  if v.id is null or not public.eh_gestor(v.obra_id) then raise exception 'Solicitação não encontrada.'; end if;
  if v.status <> 'pendente' then raise exception 'Esta solicitação já foi decidida.'; end if;
  select tipo into v_tipo from itens where id = v.item_id;
  if p_aprovar then
    if v_tipo = 'epi' and v.tipo = 'retirada' then
      v_bloq := public.epi_bloqueio(v.obra_id, v.item_id, coalesce(v.para_usuario_id, v.solicitante_id));
      perform public.registrar_entrega_epi(v.obra_id, v.item_id, coalesce(v.para_usuario_id, v.solicitante_id), v.quantidade,
                                           p_liberar_prazo, v.id, v.observacao);
      if v_bloq is not null then
        update retiradas set epi_liberado_por = auth.uid() where id = p_id;
      end if;
    else
      insert into movimentacoes (obra_id, item_id, tipo, quantidade, custo_unitario, etapa_id, usuario_id,
                                 aprovado_por, origem_tipo, origem_id, motivo, ferramenta_id, aberta)
      select v.obra_id, v.item_id, case when v.tipo = 'retirada' then 'saida_uso' else 'devolucao' end,
             v.quantidade, i.custo_medio, v.etapa_id, v.solicitante_id, auth.uid(), 'retirada', v.id, v.observacao,
             v.ferramenta_id, v.aberta
      from itens i where i.id = v.item_id;
    end if;
  end if;
  update retiradas set status = case when p_aprovar then 'aprovada' else 'recusada' end,
         decidido_por = auth.uid(), decidido_em = now(), observacao = coalesce(nullif(trim(p_obs), ''), observacao)
  where id = p_id;
  if v_tipo = 'epi' then
    perform notificar(coalesce(v.para_usuario_id, v.solicitante_id), v.obra_id, 'epi',
      format('Sua EPI "%s" foi %s em "%s".', (select nome from itens where id = v.item_id),
             case when p_aprovar then 'liberada' else 'recusada' end, obra_nome(v.obra_id)), 'almoxarifado');
  end if;
end $$;

-- EPI retornável de volta (capacete, cinto...). Em bom estado volta para o estoque.
create or replace function public.devolver_epi(p_entrega uuid, p_estado text, p_obs text default null) returns void
language plpgsql security definer set search_path = public as $$
declare e epi_entregas;
begin
  select * into e from epi_entregas where id = p_entrega for update;
  if e.id is null or not (public.eh_gestor(e.obra_id) or public.eh_responsavel(e.obra_id)) then raise exception 'Entrega não encontrada.'; end if;
  if e.devolvido_em is not null then raise exception 'Esta EPI já foi devolvida.'; end if;
  if p_estado not in ('bom','danificado','perdido') then raise exception 'Estado inválido.'; end if;
  update epi_entregas set devolvido_em = now(), estado_devolucao = p_estado, recebido_por = auth.uid(),
         observacao = concat_ws(' · ', observacao, nullif(trim(p_obs), '')) where id = e.id;
  if p_estado = 'bom' then
    insert into movimentacoes (obra_id, item_id, tipo, quantidade, custo_unitario, usuario_id, aprovado_por, origem_tipo, origem_id, motivo)
    values (e.obra_id, e.item_id, 'devolucao', e.quantidade, (select custo_medio from itens where id = e.item_id), e.usuario_id, auth.uid(),
            'epi', e.id, 'EPI devolvida por ' || nome_de(e.usuario_id));
  end if;
end $$;

-- ---------------------------------------------------------------------
-- 2. AUDITORIA: só o gestor da obra apaga
-- ---------------------------------------------------------------------
create or replace function public.trg_auditoria_protege() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if tg_op = 'UPDATE' then raise exception 'Registro de auditoria não pode ser alterado.'; end if;
  if auth.uid() is not null and not public.eh_gestor(old.obra_id) then raise exception 'Só o gestor da obra apaga a auditoria.'; end if;
  return old;
end $$;
drop trigger if exists a_imutavel on public.auditoria;
create trigger a_imutavel before update or delete on public.auditoria for each row execute function public.trg_auditoria_protege();
drop policy if exists auditoria_apagar on public.auditoria;
create policy auditoria_apagar on public.auditoria for delete to authenticated using (public.eh_gestor(obra_id));

create or replace function public.limpar_auditoria(p_obra uuid, p_ate timestamptz default null) returns int
language plpgsql security definer set search_path = public as $$
declare n int;
begin
  if not public.eh_gestor(p_obra) then raise exception 'Só o gestor apaga a auditoria.'; end if;
  delete from auditoria where obra_id = p_obra and (p_ate is null or criado_em <= p_ate);
  get diagnostics n = row_count;
  return n;
end $$;

do $$
declare t text;
begin
  foreach t in array array['epi_entregas','recebimentos','apontamentos'] loop
    execute format('drop trigger if exists z_auditoria on public.%I', t);
    execute format('create trigger z_auditoria after insert or update or delete on public.%I for each row execute function public.trg_auditoria()', t);
  end loop;
end $$;

-- ---------------------------------------------------------------------
-- 3. PROJETO: planta, 3D, 360 e referências (obra, etapa, tarefa)
-- ---------------------------------------------------------------------
create table if not exists public.midias (
  id          uuid primary key default gen_random_uuid(),
  obra_id     uuid not null references public.obras(id) on delete cascade,
  etapa_id    uuid references public.etapas(id) on delete cascade,
  tarefa_id   uuid references public.tarefas(id) on delete cascade,
  categoria   text not null check (categoria in ('planta','3d','360','referencia','documento')),
  titulo      text,
  caminho     text,
  url         text check (url is null or url ~* '^https?://'),
  criado_por  uuid not null default auth.uid() references public.usuarios(id),
  criado_em   timestamptz not null default now(),
  check (caminho is not null or url is not null)
);
create index if not exists midias_obra on public.midias (obra_id, categoria);
alter table public.midias enable row level security;
drop policy if exists midias_ver on public.midias;
create policy midias_ver on public.midias for select to authenticated using (public.pode_ver(obra_id));
drop policy if exists midias_gestor on public.midias;
create policy midias_gestor on public.midias for all to authenticated
  using (public.eh_gestor(obra_id)) with check (public.eh_gestor(obra_id) and criado_por = auth.uid());
drop trigger if exists b_trava_obra on public.midias;
create trigger b_trava_obra before insert or update or delete on public.midias for each row execute function public.trg_trava_obra('cronograma');

-- Permissões
grant select, insert, update, delete on all tables in schema public to authenticated;
grant all on all tables in schema public to service_role;
revoke all on public.usuarios_segredos from authenticated;
revoke insert, update on public.auditoria from authenticated;
revoke insert, update, delete on public.recebimentos, public.apontamentos, public.estoque_lotes,
       public.ocorrencias_ferramenta, public.usos_ferramenta, public.alugueis_ferramenta,
       public.remuneracoes, public.propostas, public.vinculos_internos, public.diario_presencas, public.creditos_fornecedor,
       public.epi_entregas from authenticated;
revoke insert, delete on public.parcelas_compra from authenticated;
revoke all on all tables in schema public from anon;
revoke execute on all functions in schema public from anon;
grant execute on all functions in schema public to authenticated, service_role;
revoke execute on function public.verificar_codigo_recuperacao(text, text), public.gestor_pode_resetar(uuid, uuid),
  public.definir_codigo_recuperacao(uuid, text), public.encerrar_sessoes(uuid), public.notificar(uuid, uuid, text, text, text),
  public.limpar_notificacoes(), public.recalcular_etapa(uuid), public.nome_de(uuid), public.obra_nome(uuid), public.gestor_de(uuid),
  public.aplicar_proposta(uuid), public.aplicar_pagamento_compra(uuid, jsonb), public.calc_mao_obra(uuid, uuid),
  public.dias_trabalhados(uuid, uuid), public.registrar_entrega_epi(uuid, uuid, uuid, numeric, boolean, uuid, text)
  from authenticated;

do $$
declare t text;
begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    foreach t in array array['epi_entregas','midias'] loop
      if not exists (select 1 from pg_publication_tables where pubname = 'supabase_realtime' and tablename = t) then
        execute format('alter publication supabase_realtime add table public.%I', t);
      end if;
    end loop;
  end if;
end $$;

notify pgrst, 'reload schema';
