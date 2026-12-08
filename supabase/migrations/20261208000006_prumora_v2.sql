-- =====================================================================
-- PRUMORA v2
--  * Corrige "criar obra" (regra de leitura da obra recém-criada)
--  * Dados da obra: capa, área, proprietário, cidade, orçamento por categoria
--  * Etapas e subetapas com responsável
--  * Compras: requisição -> orçamento aprovado -> compra -> recebimento com
--    foto da nota fiscal (pelo próprio profissional). Profissional só compra
--    na loja com requisição aprovada para ele.
--  * Painel de custos: orçado x realizado por categoria
-- Pode ser rodado depois dos arquivos 001 a 005.
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1. CORREÇÃO: criar obra
-- ---------------------------------------------------------------------
drop policy if exists obras_ver on public.obras;
create policy obras_ver on public.obras for select to authenticated
  using (gestor_id = auth.uid()
         or public.eh_membro(id)
         or exists (select 1 from convites c where c.obra_id = obras.id
                    and c.convidado_id = auth.uid() and c.status = 'pendente'));

-- ---------------------------------------------------------------------
-- 2. DADOS DA OBRA
-- ---------------------------------------------------------------------
alter table public.obras
  add column if not exists area_m2          numeric(10,2),
  add column if not exists proprietario     text,
  add column if not exists telefone         text,
  add column if not exists cidade           text,
  add column if not exists foto_capa        text,
  add column if not exists orc_material     numeric(14,2) not null default 0,
  add column if not exists orc_mao_obra     numeric(14,2) not null default 0,
  add column if not exists orc_equipamentos numeric(14,2) not null default 0,
  add column if not exists orc_outros       numeric(14,2) not null default 0;

-- O orçamento total passa a ser a soma das categorias (quando preenchidas)
create or replace function public.trg_orcamento_total() returns trigger language plpgsql as $$
declare v numeric := coalesce(new.orc_material,0) + coalesce(new.orc_mao_obra,0)
                   + coalesce(new.orc_equipamentos,0) + coalesce(new.orc_outros,0);
begin
  if v > 0 then new.orcamento_total := v; end if;
  return new;
end $$;
drop trigger if exists a_orcamento_total on public.obras;
create trigger a_orcamento_total before insert or update on public.obras
  for each row execute function public.trg_orcamento_total();

-- Despesas de equipamento (aluguel de betoneira, andaime...) entram no financeiro
alter table public.pagamentos drop constraint if exists pagamentos_tipo_check;
alter table public.pagamentos add constraint pagamentos_tipo_check
  check (tipo in ('empreitada','diaria','equipamento','outro'));

-- ---------------------------------------------------------------------
-- 3. ETAPAS E SUBETAPAS
-- ---------------------------------------------------------------------
alter table public.etapas drop constraint if exists etapas_numero_check;
alter table public.etapas drop constraint if exists etapas_obra_id_numero_key;
alter table public.etapas
  add column if not exists parent_id      uuid references public.etapas(id) on delete cascade,
  add column if not exists responsavel_id uuid references public.usuarios(id) on delete set null,
  add column if not exists descricao      text;
alter table public.etapas add constraint etapas_numero_check check (numero >= 1);
create unique index if not exists etapas_numero_raiz on public.etapas (obra_id, numero) where parent_id is null;
create unique index if not exists etapas_numero_sub on public.etapas (parent_id, numero) where parent_id is not null;

create or replace function public.etapa_raiz_numero(p_etapa uuid) returns int
language sql stable security definer set search_path = public as $$
  select coalesce(p.numero, e.numero) from etapas e left join etapas p on p.id = e.parent_id where e.id = p_etapa;
$$;

-- Subetapa precisa ser da mesma obra e só existe um nível (etapa > subetapa)
create or replace function public.trg_etapa_valida() returns trigger
language plpgsql security definer set search_path = public as $$
declare p etapas;
begin
  if new.parent_id is not null then
    select * into p from etapas where id = new.parent_id;
    if p.obra_id <> new.obra_id then raise exception 'A subetapa precisa ser da mesma obra.'; end if;
    if p.parent_id is not null then raise exception 'Subetapa não pode ter outra subetapa dentro.'; end if;
  end if;
  if new.numero is null then
    select coalesce(max(numero), 0) + 1 into new.numero from etapas
    where obra_id = new.obra_id and parent_id is not distinct from new.parent_id;
  end if;
  return new;
end $$;
drop trigger if exists a_etapa_valida on public.etapas;
create trigger a_etapa_valida before insert or update of parent_id, numero on public.etapas
  for each row execute function public.trg_etapa_valida();

-- Percentual: tarefas -> subetapa -> etapa
create or replace function public.recalcular_etapa(p_etapa uuid) returns void
language plpgsql security definer set search_path = public as $$
declare v_pai uuid; v_tem boolean;
begin
  select (exists (select 1 from tarefas where etapa_id = p_etapa)
       or exists (select 1 from etapas where parent_id = p_etapa)) into v_tem;
  if v_tem then
    update etapas set percentual = (
      select coalesce(round(avg(p)), 0)::int from (
        select percentual as p from tarefas where etapa_id = p_etapa
        union all
        select percentual from etapas where parent_id = p_etapa) x)
    where id = p_etapa;
  end if;
  select parent_id into v_pai from etapas where id = p_etapa;
  if v_pai is not null then perform public.recalcular_etapa(v_pai); end if;
end $$;

create or replace function public.trg_percentual_etapa() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if tg_op in ('UPDATE','DELETE') then perform public.recalcular_etapa(old.etapa_id); end if;
  if tg_op in ('INSERT','UPDATE') and (tg_op = 'INSERT' or new.etapa_id <> old.etapa_id) then
    perform public.recalcular_etapa(new.etapa_id);
  end if;
  return null;
end $$;

create or replace function public.trg_subetapa_muda() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if pg_trigger_depth() > 3 then return null; end if;
  if tg_op = 'DELETE' then
    if old.parent_id is not null then perform public.recalcular_etapa(old.parent_id); end if;
  elsif new.parent_id is not null and (tg_op = 'INSERT' or new.percentual <> old.percentual) then
    perform public.recalcular_etapa(new.parent_id);
  end if;
  return null;
end $$;
drop trigger if exists c_subetapa_muda on public.etapas;
create trigger c_subetapa_muda after insert or update of percentual or delete on public.etapas
  for each row execute function public.trg_subetapa_muda();

-- Permissões de etapas
drop policy if exists etapas_editar on public.etapas;
create policy etapas_editar on public.etapas for update to authenticated
  using (public.eh_gestor(obra_id)
         or responsavel_id = auth.uid()
         or exists (select 1 from obra_membros m where m.obra_id = etapas.obra_id and m.usuario_id = auth.uid()
                    and m.status = 'ativo' and public.etapa_raiz_numero(etapas.id) = any(m.etapas)))
  with check (public.pode_ver(obra_id));
create policy etapas_criar on public.etapas for insert to authenticated
  with check (public.eh_gestor(obra_id));
create policy etapas_apagar on public.etapas for delete to authenticated
  using (public.eh_gestor(obra_id));

-- Responsável de etapa avisado
create or replace function public.trg_notif_etapa() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.responsavel_id is not null and (tg_op = 'INSERT' or new.responsavel_id is distinct from old.responsavel_id) then
    perform notificar(new.responsavel_id, new.obra_id, 'etapa',
      format('Você é o responsável por "%s" na obra "%s".', new.nome, obra_nome(new.obra_id)), 'cronograma');
  end if;
  return null;
end $$;
drop trigger if exists y_notif_etapa on public.etapas;
create trigger y_notif_etapa after insert or update of responsavel_id on public.etapas
  for each row execute function public.trg_notif_etapa();

create or replace function public.etapa_atual(p_obra uuid) returns uuid
language sql stable security definer set search_path = public as $$
  select coalesce(
    (select s.id from etapas e join etapas s on s.parent_id = e.id
     where e.obra_id = p_obra and e.parent_id is null and e.percentual < 100 and s.percentual < 100
     order by e.numero, s.numero limit 1),
    (select id from etapas where obra_id = p_obra and parent_id is null and percentual < 100 order by numero limit 1));
$$;

-- ---------------------------------------------------------------------
-- 4. COMPRAS: aprovação, compra e recebimento com nota fiscal
-- ---------------------------------------------------------------------
alter table public.requisicoes drop constraint if exists requisicoes_status_check;
alter table public.requisicoes add constraint requisicoes_status_check
  check (status in ('solicitado','cotando','aprovado','comprado','entregue','cancelado'));
alter table public.requisicoes
  add column if not exists modalidade        text check (modalidade in ('fornecedor','profissional')),
  add column if not exists comprador_id      uuid references public.usuarios(id),
  add column if not exists fornecedor_id     uuid references public.fornecedores(id),
  add column if not exists previsao_entrega  date,
  add column if not exists valor_aprovado    numeric(14,2),
  add column if not exists aprovado_por      uuid references public.usuarios(id),
  add column if not exists aprovado_em       timestamptz,
  add column if not exists comprado_em       timestamptz;

alter table public.requisicao_itens
  add column if not exists quantidade_aprovada numeric(14,3) check (quantidade_aprovada > 0),
  add column if not exists quantidade_recebida numeric(14,3) check (quantidade_recebida >= 0);

create table if not exists public.recebimentos (
  id             uuid primary key default gen_random_uuid(),
  requisicao_id  uuid not null unique references public.requisicoes(id) on delete cascade,
  obra_id        uuid not null references public.obras(id) on delete cascade,
  recebido_por   uuid not null references public.usuarios(id),
  nota_numero    text,
  nota_foto      text not null,
  valor_nota     numeric(14,2),
  observacao     text,
  recebido_em    timestamptz not null default now()
);
alter table public.recebimentos enable row level security;
drop policy if exists receb_ver on public.recebimentos;
create policy receb_ver on public.recebimentos for select to authenticated using (public.pode_ver(obra_id));
grant select on public.recebimentos to authenticated;
grant all on public.recebimentos to service_role;
drop trigger if exists b_trava_obra on public.recebimentos;
create trigger b_trava_obra before insert or update or delete on public.recebimentos
  for each row execute function public.trg_trava_obra('compras');
drop trigger if exists z_auditoria on public.recebimentos;
create trigger z_auditoria after insert or update or delete on public.recebimentos
  for each row execute function public.trg_auditoria();

-- Gestor aprova o orçamento: quantidades e preços aprovados, quem compra e como
-- p_itens: [{"id": "<linha>", "item_id": "<catálogo>", "quantidade_aprovada": 12, "valor_unitario": 35.5}]
create or replace function public.aprovar_requisicao(
  p_id uuid, p_modalidade text, p_itens jsonb,
  p_comprador uuid default null, p_fornecedor uuid default null,
  p_previsao date default null, p_cotacao uuid default null)
returns void language plpgsql security definer set search_path = public as $$
declare r requisicoes; x record; v_total numeric := 0;
begin
  select * into r from requisicoes where id = p_id for update;
  if r.id is null or not public.eh_gestor(r.obra_id) then raise exception 'Requisição não encontrada.'; end if;
  if r.status not in ('solicitado','cotando') then raise exception 'Esta requisição já foi aprovada ou encerrada.'; end if;
  if p_modalidade not in ('fornecedor','profissional') then raise exception 'Escolha como será a compra.'; end if;
  if p_modalidade = 'profissional' then
    if p_comprador is null then raise exception 'Escolha o profissional que vai comprar.'; end if;
    if p_comprador <> auth.uid() and not exists (select 1 from obra_membros where obra_id = r.obra_id
                                                 and usuario_id = p_comprador and status = 'ativo') then
      raise exception 'O comprador precisa ser da equipe da obra.';
    end if;
  end if;

  for x in select (e->>'id')::uuid id, nullif(e->>'item_id','')::uuid item_id,
                  (e->>'quantidade_aprovada')::numeric qa, nullif(e->>'valor_unitario','')::numeric vu
           from jsonb_array_elements(p_itens) e loop
    if x.qa is null or x.qa <= 0 then raise exception 'Informe a quantidade aprovada de todas as linhas.'; end if;
    update requisicao_itens set quantidade_aprovada = x.qa, valor_unitario = x.vu,
           item_id = coalesce(x.item_id, item_id)
    where id = x.id and requisicao_id = p_id;
    v_total := v_total + x.qa * coalesce(x.vu, 0);
  end loop;
  if exists (select 1 from requisicao_itens where requisicao_id = p_id and (item_id is null or quantidade_aprovada is null)) then
    raise exception 'Vincule cada linha a um item do almoxarifado e aprove a quantidade.';
  end if;
  if p_cotacao is not null then
    update cotacoes set escolhida = (id = p_cotacao) where requisicao_id = p_id;
    select coalesce(fornecedor_id, p_fornecedor), coalesce(valor_total, v_total) into p_fornecedor, v_total
    from cotacoes where id = p_cotacao;
  end if;

  update requisicoes set status = 'aprovado', modalidade = p_modalidade,
         comprador_id = case when p_modalidade = 'profissional' then p_comprador end,
         fornecedor_id = p_fornecedor, previsao_entrega = p_previsao,
         valor_aprovado = nullif(v_total, 0), aprovado_por = auth.uid(), aprovado_em = now()
  where id = p_id;

  if p_modalidade = 'profissional' then
    perform notificar(p_comprador, r.obra_id, 'compra_autorizada',
      format('Compra autorizada para você em "%s"%s. Depois de comprar, registre o recebimento com a foto da nota fiscal.',
             obra_nome(r.obra_id), case when v_total > 0 then ' (até R$ ' || translate(to_char(v_total, 'FM999,999,990.00'), ',.', '.,') || ')' else '' end),
      'compras');
  end if;
end $$;

-- Gestor registra que comprou do fornecedor (pedido com entrega prevista)
create or replace function public.registrar_compra(p_id uuid, p_previsao date, p_fornecedor uuid default null)
returns void language plpgsql security definer set search_path = public as $$
declare r requisicoes;
begin
  select * into r from requisicoes where id = p_id for update;
  if r.id is null or not public.eh_gestor(r.obra_id) then raise exception 'Requisição não encontrada.'; end if;
  if r.status <> 'aprovado' or r.modalidade <> 'fornecedor' then
    raise exception 'Só requisições aprovadas para compra com fornecedor podem ser marcadas como compradas.';
  end if;
  update requisicoes set status = 'comprado', comprado_em = now(),
         previsao_entrega = coalesce(p_previsao, previsao_entrega),
         fornecedor_id = coalesce(p_fornecedor, fornecedor_id)
  where id = p_id;
end $$;

-- Recebimento com nota fiscal: entra no almoxarifado na hora
-- p_itens: [{"id": "<linha>", "quantidade": 10}]
create or replace function public.receber_requisicao(
  p_id uuid, p_nota_foto text, p_itens jsonb,
  p_nota_numero text default null, p_valor_nota numeric default null, p_obs text default null)
returns uuid language plpgsql security definer set search_path = public as $$
declare r requisicoes; l record; v_rec uuid; v_base numeric; v_fator numeric := null; v_qtd_total numeric;
begin
  select * into r from requisicoes where id = p_id for update;
  if r.id is null or not public.pode_ver(r.obra_id) then raise exception 'Requisição não encontrada.'; end if;
  if not (r.status = 'comprado' or (r.status = 'aprovado' and r.modalidade = 'profissional')) then
    raise exception 'Só dá para receber material de requisição aprovada e comprada.';
  end if;
  if r.modalidade = 'profissional' and r.comprador_id <> auth.uid() and not public.eh_gestor(r.obra_id) then
    raise exception 'Esta compra foi autorizada para outro profissional.';
  end if;
  if coalesce(trim(p_nota_foto), '') = '' then raise exception 'A foto da nota fiscal é obrigatória.'; end if;
  if split_part(p_nota_foto, '/', 1) <> r.obra_id::text then raise exception 'Foto da nota inválida.'; end if;

  -- grava as quantidades recebidas
  for l in select (e->>'id')::uuid id, (e->>'quantidade')::numeric q from jsonb_array_elements(p_itens) e loop
    if l.q is null or l.q < 0 then raise exception 'Quantidade recebida inválida.'; end if;
    update requisicao_itens set quantidade_recebida = l.q where id = l.id and requisicao_id = p_id;
  end loop;
  if exists (select 1 from requisicao_itens where requisicao_id = p_id and quantidade_recebida is null) then
    raise exception 'Confirme a quantidade recebida de todos os itens.';
  end if;
  if not exists (select 1 from requisicao_itens where requisicao_id = p_id and quantidade_recebida > 0) then
    raise exception 'Nenhuma quantidade recebida.';
  end if;

  -- custo real: se informou o valor da nota, distribui proporcionalmente
  if p_valor_nota is not null and p_valor_nota > 0 then
    select sum(quantidade_recebida * coalesce(valor_unitario, 0)), sum(quantidade_recebida)
      into v_base, v_qtd_total from requisicao_itens where requisicao_id = p_id;
    if v_base > 0 then v_fator := p_valor_nota / v_base; end if;
  end if;

  insert into recebimentos (requisicao_id, obra_id, recebido_por, nota_numero, nota_foto, valor_nota, observacao)
  values (p_id, r.obra_id, auth.uid(), nullif(trim(p_nota_numero), ''), p_nota_foto, p_valor_nota, nullif(trim(p_obs), ''))
  returning id into v_rec;

  for l in select * from requisicao_itens where requisicao_id = p_id and quantidade_recebida > 0 loop
    insert into movimentacoes (obra_id, item_id, tipo, quantidade, custo_unitario, etapa_id, usuario_id,
                               aprovado_por, origem_tipo, origem_id, motivo)
    values (r.obra_id, l.item_id, 'entrada_compra', l.quantidade_recebida,
            case when v_fator is not null then l.valor_unitario * v_fator
                 when p_valor_nota > 0 and v_qtd_total > 0 then p_valor_nota / v_qtd_total
                 else l.valor_unitario end,
            r.etapa_id, auth.uid(), r.aprovado_por, 'requisicao', r.id,
            'NF ' || coalesce(nullif(trim(p_nota_numero), ''), 's/n'));
  end loop;

  update requisicoes set status = 'entregue' where id = p_id;
  perform notificar(gestor_de(r.obra_id), r.obra_id, 'recebimento',
    format('%s recebeu o material da requisição em "%s" (NF %s).', nome_de(auth.uid()), obra_nome(r.obra_id),
           coalesce(nullif(trim(p_nota_numero), ''), 's/n')), 'compras');
  return v_rec;
end $$;

-- Mudanças manuais de situação (cotando / cancelar)
create or replace function public.mudar_status_requisicao(p_id uuid, p_status text) returns void
language plpgsql security definer set search_path = public as $$
declare r requisicoes;
begin
  select * into r from requisicoes where id = p_id for update;
  if r.id is null then raise exception 'Requisição não encontrada.'; end if;
  if p_status = 'cancelado' and r.solicitante_id = auth.uid() and r.status = 'solicitado' then
    update requisicoes set status = 'cancelado' where id = p_id; return;
  end if;
  if not public.eh_gestor(r.obra_id) then raise exception 'Só o gestor muda a situação da requisição.'; end if;
  if not ((r.status = 'solicitado' and p_status in ('cotando','cancelado'))
       or (r.status in ('cotando','aprovado','comprado') and p_status = 'cancelado')) then
    raise exception 'Mudança de % para % não é permitida.', r.status, p_status;
  end if;
  update requisicoes set status = p_status where id = p_id;
end $$;

-- A entrega antiga (sem nota) deixa de existir
drop function if exists public.entregar_requisicao(uuid);

-- Finalizar obra considera também compras aprovadas
create or replace function public.finalizar_obra(p_obra uuid, p_forcar boolean default false)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_emp int; v_req int; v_ret int;
begin
  if not public.eh_gestor(p_obra) then raise exception 'Só o gestor pode finalizar a obra.'; end if;
  if (select status from obras where id = p_obra) = 'finalizada' then raise exception 'A obra já está finalizada.'; end if;
  select count(*) into v_emp from emprestimos where obra_id = p_obra and devolvido_em is null;
  select count(*) into v_req from requisicoes where obra_id = p_obra and status in ('solicitado','cotando','aprovado','comprado');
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
  where obra_id = p_obra and status in ('solicitado','cotando','aprovado','comprado');
  update liberacoes_edicao set revogada_em = now() where obra_id = p_obra and revogada_em is null;
  perform set_config('prumora.rpc', '1', true);
  update obras set status = 'finalizada', finalizada_em = now(),
         data_fim = coalesce(data_fim, (now() at time zone 'America/Sao_Paulo')::date)
  where id = p_obra;
  perform set_config('prumora.rpc', '', true);
  return jsonb_build_object('finalizada', true);
end $$;

-- Requisições: profissional vê também as que foi autorizado a comprar
drop policy if exists req_ver on public.requisicoes;
create policy req_ver on public.requisicoes for select to authenticated
  using (public.eh_gestor(obra_id)
         or ((solicitante_id = auth.uid() or comprador_id = auth.uid()) and public.pode_ver(obra_id))
         or (status = 'comprado' and public.eh_membro(obra_id)));
drop policy if exists reqitens_ver on public.requisicao_itens;
create policy reqitens_ver on public.requisicao_itens for select to authenticated
  using (exists (select 1 from requisicoes r where r.id = requisicao_id
                 and (public.eh_gestor(r.obra_id) or r.solicitante_id = auth.uid() or r.comprador_id = auth.uid()
                      or (r.status in ('comprado','entregue') and public.eh_membro(r.obra_id)))));
drop policy if exists reqitens_editar on public.requisicao_itens;
create policy reqitens_editar on public.requisicao_itens for update to authenticated
  using (exists (select 1 from requisicoes r where r.id = requisicao_id and public.eh_gestor(r.obra_id)
                 and r.status in ('solicitado','cotando')));
drop policy if exists cotacoes_gestor on public.cotacoes;
create policy cotacoes_gestor on public.cotacoes for all to authenticated
  using (exists (select 1 from requisicoes r where r.id = requisicao_id and public.eh_gestor(r.obra_id)))
  with check (exists (select 1 from requisicoes r where r.id = requisicao_id and public.eh_gestor(r.obra_id)
                      and r.status in ('solicitado','cotando')));

-- Fotos das notas fiscais (bucket privado)
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('notas', 'notas', false, 10485760, array['image/jpeg','image/png','image/webp','image/heic','application/pdf'])
on conflict (id) do nothing;
drop policy if exists "prumora notas ver" on storage.objects;
create policy "prumora notas ver" on storage.objects for select to authenticated
  using (bucket_id = 'notas' and public.pode_ver(public.obra_do_caminho(name)));
drop policy if exists "prumora notas enviar" on storage.objects;
create policy "prumora notas enviar" on storage.objects for insert to authenticated
  with check (bucket_id = 'notas' and public.pode_editar(public.obra_do_caminho(name), 'compras'));

-- ---------------------------------------------------------------------
-- 5. PAINEL DE CUSTOS (orçado x realizado)
-- ---------------------------------------------------------------------
create or replace function public.custos_obra(p_obra uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare o obras; v_mat numeric; v_mao numeric; v_eqp numeric; v_out numeric; v_ene numeric; v_estoque numeric;
begin
  if not public.eh_gestor(p_obra) then raise exception 'Só o gestor vê os custos da obra.'; end if;
  select * into o from obras where id = p_obra;
  select coalesce(sum(sinal * quantidade * coalesce(custo_unitario, 0)), 0) into v_mat
    from movimentacoes where obra_id = p_obra and origem_tipo = 'requisicao';
  select coalesce(sum(valor) filter (where tipo in ('empreitada','diaria')), 0),
         coalesce(sum(valor) filter (where tipo = 'equipamento'), 0),
         coalesce(sum(valor) filter (where tipo = 'outro'), 0)
    into v_mao, v_eqp, v_out from pagamentos where obra_id = p_obra;
  select coalesce(sum(custo), 0) into v_ene from vw_energia_diaria where obra_id = p_obra;
  select coalesce(sum(s.quantidade * i.custo_medio), 0) into v_estoque
    from estoque_saldos s join itens i on i.id = s.item_id where s.obra_id = p_obra and s.quantidade > 0;
  return jsonb_build_object(
    'area_m2', o.area_m2,
    'orcamento_total', o.orcamento_total,
    'estoque_disponivel', v_estoque,
    'categorias', jsonb_build_array(
      jsonb_build_object('chave','mao_obra','nome','Mão de obra','orcado', o.orc_mao_obra,'realizado', v_mao),
      jsonb_build_object('chave','material','nome','Material','orcado', o.orc_material,'realizado', v_mat),
      jsonb_build_object('chave','equipamentos','nome','Equipamentos e energia','orcado', o.orc_equipamentos,'realizado', v_eqp + v_ene),
      jsonb_build_object('chave','outros','nome','Outros','orcado', o.orc_outros,'realizado', v_out)),
    'por_etapa', (
      select coalesce(jsonb_agg(jsonb_build_object('numero', e.numero, 'nome', e.nome, 'percentual', e.percentual,
        'material', (select coalesce(sum(m.sinal * m.quantidade * coalesce(m.custo_unitario,0)), 0) from movimentacoes m
                     where m.origem_tipo = 'requisicao' and m.etapa_id in (select id from etapas where id = e.id or parent_id = e.id)),
        'mao_obra', (select coalesce(sum(p.valor), 0) from pagamentos p
                     where p.etapa_id in (select id from etapas where id = e.id or parent_id = e.id)),
        'energia',  (select coalesce(sum(v.custo), 0) from vw_energia_diaria v
                     where v.etapa_id in (select id from etapas where id = e.id or parent_id = e.id)))
        order by e.numero), '[]')
      from etapas e where e.obra_id = p_obra and e.parent_id is null));
end $$;

-- Resumo: progresso só pelas etapas principais
create or replace function public.resumo_obra(p_obra uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare
  v_gestor boolean := public.eh_gestor(p_obra);
  v_mes date := date_trunc('month', now() at time zone 'America/Sao_Paulo')::date;
  v_res jsonb;
begin
  if not public.pode_ver(p_obra) then raise exception 'Sem acesso a esta obra.'; end if;
  v_res := jsonb_build_object(
    'progresso', (select coalesce(round(avg(percentual)), 0) from etapas where obra_id = p_obra and parent_id is null),
    'etapas', (select jsonb_agg(jsonb_build_object('numero', numero, 'nome', nome, 'percentual', percentual,
                  'previsto_inicio', previsto_inicio, 'previsto_fim', previsto_fim) order by numero)
               from etapas where obra_id = p_obra and parent_id is null),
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
      'requisicoes_abertas', (select count(*) from requisicoes where obra_id = p_obra and status in ('solicitado','cotando')
                               and (v_gestor or solicitante_id = auth.uid())),
      'entregas_previstas', (select count(*) from requisicoes where obra_id = p_obra
                               and (status = 'comprado' or (status = 'aprovado' and modalidade = 'profissional'
                                    and (v_gestor or comprador_id = auth.uid())))),
      'ferramentas_emprestadas', (select count(*) from emprestimos where obra_id = p_obra and devolvido_em is null
                                   and (v_gestor or profissional_id = auth.uid())),
      'minhas_tarefas', (select count(*) from tarefas where obra_id = p_obra and responsavel_id = auth.uid() and status <> 'concluida'))
  );
  if v_gestor then
    v_res := v_res || jsonb_build_object('custos', public.custos_obra(p_obra));
  end if;
  return v_res;
end $$;

-- ---------------------------------------------------------------------
-- 6. PERMISSÕES E TEMPO REAL
-- ---------------------------------------------------------------------
revoke execute on function public.recalcular_etapa(uuid) from public, anon, authenticated;
revoke execute on function public.etapa_raiz_numero(uuid) from public, anon;
grant execute on function public.etapa_raiz_numero(uuid) to authenticated;
revoke execute on function public.aprovar_requisicao(uuid, text, jsonb, uuid, uuid, date, uuid) from public, anon;
revoke execute on function public.registrar_compra(uuid, date, uuid) from public, anon;
revoke execute on function public.receber_requisicao(uuid, text, jsonb, text, numeric, text) from public, anon;
revoke execute on function public.custos_obra(uuid) from public, anon;
grant execute on function public.aprovar_requisicao(uuid, text, jsonb, uuid, uuid, date, uuid),
                          public.registrar_compra(uuid, date, uuid),
                          public.receber_requisicao(uuid, text, jsonb, text, numeric, text),
                          public.custos_obra(uuid), public.resumo_obra(uuid), public.mudar_status_requisicao(uuid, text),
                          public.finalizar_obra(uuid, boolean) to authenticated;
grant execute on all functions in schema public to service_role;
grant select, insert, update, delete on all tables in schema public to authenticated;
revoke all on public.usuarios_segredos from authenticated;
revoke insert, update, delete on public.auditoria from authenticated;
revoke insert, update, delete on public.recebimentos from authenticated;

do $$
begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime')
     and not exists (select 1 from pg_publication_tables where pubname = 'supabase_realtime' and tablename = 'recebimentos') then
    alter publication supabase_realtime add table public.recebimentos;
  end if;
end $$;

notify pgrst, 'reload schema';
