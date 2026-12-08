-- PRUMORA V3: cole este arquivo inteiro no SQL Editor do Supabase e clique em Run.
-- Rode DEPOIS do ATUALIZAR_V2.sql (e do CORRIGIR_PERMISSOES.sql). Só precisa rodar uma vez.

-- =====================================================================
-- PRUMORA v3
--  * Convite com busca @usuario e especialidades (pedreiro, eletricista...)
--  * Apontamento diário de tarefas (concluída ou parcial) -> % da etapa
--  * Diário com impedimentos (chuva, alagamento, falta de material...)
--  * Mão de obra: diária, semanal, mensal (CLT) e empreitada por etapa
--  * Papel "financeiro" (outro gestor com acesso ao dinheiro)
--  * Ferramentas: código, tipo, energia, status, quebra, indenização,
--    uso simulado, acessórios, aluguel para terceiros e de terceiros
--  * Materiais: código, categoria, unidades de uso, saco aberto, lotes
--    com custo próprio, uso geral, parado, venda e doação de sobras
--  * Fornecedores: cadastro completo, frete, histórico de preços,
--    comparação, devolução de compra, requisição editável
--  * Lançamentos financeiros: terceirizado (com NF), alimentação,
--    caçamba, aluguel, indenização, receitas
-- Rode depois do ATUALIZAR_V2.sql. Pode rodar mais de uma vez.
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1. EQUIPE: especialidades, papel financeiro, busca de usuários
-- ---------------------------------------------------------------------
alter table public.obra_membros
  add column if not exists especialidades text[] not null default '{}',
  add column if not exists papel text not null default 'profissional';
alter table public.obra_membros drop constraint if exists obra_membros_papel_check;
alter table public.obra_membros add constraint obra_membros_papel_check check (papel in ('profissional','financeiro'));
update public.obra_membros set especialidades = array[lower(trim(funcao))] where especialidades = '{}' and funcao is not null;

alter table public.convites
  add column if not exists especialidades text[] not null default '{}',
  add column if not exists papel text not null default 'profissional';

create or replace function public.eh_financeiro(p_obra uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select public.eh_gestor(p_obra) or exists (select 1 from obra_membros where obra_id = p_obra
    and usuario_id = auth.uid() and status = 'ativo' and papel = 'financeiro');
$$;

create or replace function public.buscar_usuarios(p_texto text)
returns table (id uuid, usuario text, nome_exibicao text, perfil text)
language sql stable security definer set search_path = public as $$
  select u.id, u.usuario, u.nome_exibicao, u.perfil from usuarios u
  where public.meu_perfil() = 'gestor' and u.ativo and u.id <> auth.uid()
    and length(trim(coalesce(p_texto, ''))) >= 2
    and (u.usuario like lower(trim(leading '@' from trim(p_texto))) || '%'
         or u.nome_exibicao ilike '%' || trim(leading '@' from trim(p_texto)) || '%')
  order by (u.usuario = lower(trim(leading '@' from trim(p_texto)))) desc, u.usuario
  limit 8;
$$;

drop function if exists public.convidar(uuid, text, text, int[], text);
create or replace function public.convidar(p_obra uuid, p_usuario text, p_funcao text,
  p_especialidades text[] default '{}', p_mensagem text default null, p_papel text default 'profissional')
returns uuid language plpgsql security definer set search_path = public as $$
declare v_prof usuarios; v_id uuid; v_login text := lower(trim(leading '@' from trim(p_usuario)));
begin
  if not public.eh_gestor(p_obra) then raise exception 'Só o gestor da obra pode convidar.'; end if;
  if (select status from obras where id = p_obra) = 'finalizada' then raise exception 'Obra finalizada não recebe novos membros.'; end if;
  if p_papel not in ('profissional','financeiro') then raise exception 'Papel inválido.'; end if;
  select * into v_prof from usuarios where usuario = v_login and ativo;
  if v_prof.id is null then raise exception 'Não existe usuário @%. Confira o nome de usuário.', v_login; end if;
  if v_prof.id = auth.uid() then raise exception 'Você já é o gestor desta obra.'; end if;
  if p_papel = 'profissional' and v_prof.perfil <> 'profissional' then
    raise exception '@% é uma conta de gestor. Convide como Financeiro / co-gestor.', v_login;
  end if;
  if p_papel = 'profissional' and coalesce(array_length(p_especialidades, 1), 0) = 0 then
    raise exception 'Marque pelo menos uma especialidade (pedreiro, eletricista...).';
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
  return v_id;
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
    if (select status from obras where id = v.obra_id) = 'finalizada' then raise exception 'A obra já foi finalizada.'; end if;
    insert into obra_membros (obra_id, usuario_id, funcao, etapas, especialidades, papel, status, entrou_em, saiu_em)
    values (v.obra_id, auth.uid(), v.funcao, v.etapas, v.especialidades, v.papel, 'ativo', now(), null)
    on conflict (obra_id, usuario_id) do update set funcao = excluded.funcao, etapas = excluded.etapas,
      especialidades = excluded.especialidades, papel = excluded.papel, status = 'ativo', entrou_em = now(), saiu_em = null;
    update convites set status = 'aceito', respondido_em = now() where id = v.id;
  else
    update convites set status = 'recusado', respondido_em = now(), motivo_recusa = nullif(trim(p_motivo), '') where id = v.id;
  end if;
end $$;

drop function if exists public.alterar_membro(uuid, uuid, text, int[]);
create or replace function public.alterar_membro(p_obra uuid, p_usuario uuid, p_funcao text, p_especialidades text[], p_papel text default null)
returns void language plpgsql security definer set search_path = public as $$
begin
  if not public.eh_gestor(p_obra) then raise exception 'Só o gestor altera a equipe.'; end if;
  update obra_membros set funcao = coalesce(nullif(trim(p_funcao), ''), funcao), especialidades = coalesce(p_especialidades, '{}'),
         papel = coalesce(p_papel, papel)
  where obra_id = p_obra and usuario_id = p_usuario and status = 'ativo';
end $$;

-- ---------------------------------------------------------------------
-- 2. ESPECIALIDADE NAS ETAPAS/TAREFAS + APONTAMENTO DO DIA
-- ---------------------------------------------------------------------
alter table public.etapas add column if not exists especialidade text;
alter table public.tarefas add column if not exists especialidade text, add column if not exists descricao text;

create or replace function public.especialidade_da_tarefa(p_tarefa uuid) returns text
language sql stable security definer set search_path = public as $$
  select coalesce(t.especialidade, e.especialidade, p.especialidade)
  from tarefas t join etapas e on e.id = t.etapa_id left join etapas p on p.id = e.parent_id where t.id = p_tarefa;
$$;

create or replace function public.pode_trabalhar_tarefa(p_tarefa uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from tarefas t where t.id = p_tarefa and (
    public.eh_gestor(t.obra_id) or t.responsavel_id = auth.uid()
    or exists (select 1 from obra_membros m where m.obra_id = t.obra_id and m.usuario_id = auth.uid() and m.status = 'ativo'
               and (public.especialidade_da_tarefa(t.id) is null or public.especialidade_da_tarefa(t.id) = any(m.especialidades)))));
$$;

create table if not exists public.apontamentos (
  id               uuid primary key default gen_random_uuid(),
  obra_id          uuid not null references public.obras(id) on delete cascade,
  tarefa_id        uuid not null references public.tarefas(id) on delete cascade,
  profissional_id  uuid not null default auth.uid() references public.usuarios(id),
  data             date not null default (now() at time zone 'America/Sao_Paulo')::date,
  percentual       int not null check (percentual between 0 and 100),
  situacao         text not null check (situacao in ('concluida','parcial')),
  observacao       text,
  diario_id        uuid references public.diario(id) on delete set null,
  criado_em        timestamptz not null default now()
);
create index if not exists apontamentos_obra on public.apontamentos (obra_id, data desc);
alter table public.apontamentos enable row level security;
drop policy if exists apont_ver on public.apontamentos;
create policy apont_ver on public.apontamentos for select to authenticated using (public.pode_ver(obra_id));

-- Profissional registra o que fez: concluiu ou fez parte (continua outro dia)
create or replace function public.apontar(p_tarefa uuid, p_percentual int, p_obs text default null,
                                          p_data date default null, p_diario uuid default null)
returns uuid language plpgsql security definer set search_path = public as $$
declare t tarefas; v_id uuid; v_pct int := greatest(0, least(100, coalesce(p_percentual, 0)));
begin
  select * into t from tarefas where id = p_tarefa;
  if t.id is null then raise exception 'Tarefa não encontrada.'; end if;
  if not public.pode_trabalhar_tarefa(p_tarefa) then
    raise exception 'Esta tarefa é de outra especialidade (%).', coalesce(public.especialidade_da_tarefa(p_tarefa), '-');
  end if;
  if not public.pode_editar(t.obra_id, 'cronograma') then raise exception 'Obra finalizada: somente leitura.'; end if;
  insert into apontamentos (obra_id, tarefa_id, profissional_id, data, percentual, situacao, observacao, diario_id)
  values (t.obra_id, p_tarefa, auth.uid(), coalesce(p_data, (now() at time zone 'America/Sao_Paulo')::date), v_pct,
          case when v_pct >= 100 then 'concluida' else 'parcial' end, nullif(trim(p_obs), ''), p_diario)
  returning id into v_id;
  update tarefas set percentual = v_pct,
         status = case when v_pct >= 100 then 'concluida' when v_pct > 0 then 'em_andamento' else 'pendente' end,
         responsavel_id = coalesce(responsavel_id, auth.uid())
  where id = p_tarefa;
  return v_id;
end $$;

-- Tarefa: profissional da especialidade também pode atualizar
drop policy if exists tarefas_responsavel on public.tarefas;
create policy tarefas_responsavel on public.tarefas for update to authenticated
  using (public.eh_membro(obra_id) and public.pode_trabalhar_tarefa(id))
  with check (public.eh_membro(obra_id));

-- ---------------------------------------------------------------------
-- 3. DIÁRIO: impedimentos e obra parada / remanejada
-- ---------------------------------------------------------------------
alter table public.diario
  add column if not exists impedimento text,
  add column if not exists situacao text not null default 'normal',
  add column if not exists etapa_parada uuid references public.etapas(id) on delete set null,
  add column if not exists remanejado_para uuid references public.etapas(id) on delete set null;
alter table public.diario drop constraint if exists diario_impedimento_check;
alter table public.diario add constraint diario_impedimento_check check (impedimento is null or impedimento in
  ('chuva','alagamento','falta_material','falta_energia','falta_agua','falta_mao_obra','equipamento_quebrado','acesso_bloqueado','outro'));
alter table public.diario drop constraint if exists diario_situacao_check;
alter table public.diario add constraint diario_situacao_check check (situacao in ('normal','parada','remanejada'));

create or replace function public.trg_notif_diario() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.situacao <> 'normal' or new.impedimento is not null then
    perform notificar(gestor_de(new.obra_id), new.obra_id, 'impedimento',
      format('%s em "%s": %s%s.', nome_de(new.autor_id), obra_nome(new.obra_id),
        case new.situacao when 'parada' then 'obra parada' when 'remanejada' then 'equipe remanejada' else 'ocorrência' end,
        coalesce(' por ' || replace(new.impedimento, '_', ' '), '')), 'diario');
  end if;
  return null;
end $$;
drop trigger if exists y_notif_diario on public.diario;
create trigger y_notif_diario after insert on public.diario for each row execute function public.trg_notif_diario();

-- ---------------------------------------------------------------------
-- 4. MÃO DE OBRA: remuneração e empreitadas (valores só para o financeiro)
-- ---------------------------------------------------------------------
create table if not exists public.remuneracoes (
  obra_id        uuid not null references public.obras(id) on delete cascade,
  usuario_id     uuid not null references public.usuarios(id),
  forma          text not null check (forma in ('diaria','semanal','mensal','empreitada')),
  valor          numeric(14,2) not null default 0 check (valor >= 0),
  atualizado_em  timestamptz not null default now(),
  primary key (obra_id, usuario_id)
);
create table if not exists public.empreitadas (
  id               uuid primary key default gen_random_uuid(),
  obra_id          uuid not null references public.obras(id) on delete cascade,
  etapa_id         uuid not null references public.etapas(id) on delete cascade,
  profissional_id  uuid not null references public.usuarios(id),
  descricao        text,
  valor            numeric(14,2) not null check (valor > 0),
  status           text not null default 'aberta' check (status in ('aberta','concluida','paga','cancelada')),
  criado_em        timestamptz not null default now()
);
alter table public.remuneracoes enable row level security;
alter table public.empreitadas enable row level security;
drop policy if exists remun_fin on public.remuneracoes;
create policy remun_fin on public.remuneracoes for all to authenticated
  using (public.eh_financeiro(obra_id)) with check (public.eh_financeiro(obra_id));
drop policy if exists empr_fin on public.empreitadas;
create policy empr_fin on public.empreitadas for all to authenticated
  using (public.eh_financeiro(obra_id)) with check (public.eh_financeiro(obra_id));

-- Apuração: dias trabalhados (pelos apontamentos), fora do que é empreitada
create or replace function public.apurar_mao_obra(p_obra uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.eh_financeiro(p_obra) then raise exception 'Só o gestor ou o financeiro vê a mão de obra.'; end if;
  return coalesce((
    select jsonb_agg(x order by x->>'nome') from (
      select jsonb_build_object(
        'usuario_id', m.usuario_id, 'nome', u.nome_exibicao, 'funcao', m.funcao,
        'forma', r.forma, 'valor', coalesce(r.valor, 0),
        'dias', d.dias, 'semanas', d.semanas, 'meses', d.meses,
        'apurado', case r.forma when 'diaria' then d.dias * r.valor when 'semanal' then d.semanas * r.valor
                                when 'mensal' then d.meses * r.valor else 0 end,
        'empreitadas', coalesce((select sum(valor) from empreitadas where obra_id = p_obra and profissional_id = m.usuario_id and status <> 'cancelada'), 0),
        'pago', coalesce((select sum(valor) from pagamentos where obra_id = p_obra and profissional_id = m.usuario_id), 0)) x
      from obra_membros m
      join usuarios u on u.id = m.usuario_id
      left join remuneracoes r on r.obra_id = p_obra and r.usuario_id = m.usuario_id
      cross join lateral (
        select count(distinct a.data) dias,
               count(distinct date_trunc('week', a.data)) semanas,
               count(distinct date_trunc('month', a.data)) meses
        from apontamentos a
        join tarefas t on t.id = a.tarefa_id
        join etapas e on e.id = t.etapa_id
        where a.obra_id = p_obra and a.profissional_id = m.usuario_id
          and not exists (select 1 from empreitadas em where em.profissional_id = m.usuario_id and em.status <> 'cancelada'
                          and (em.etapa_id = e.id or em.etapa_id = e.parent_id))) d
      where m.obra_id = p_obra and m.papel = 'profissional') s), '[]');
end $$;

-- ---------------------------------------------------------------------
-- 5. LANÇAMENTOS FINANCEIROS (despesas e receitas)
-- ---------------------------------------------------------------------
create table if not exists public.lancamentos (
  id               uuid primary key default gen_random_uuid(),
  obra_id          uuid not null references public.obras(id) on delete cascade,
  tipo             text not null check (tipo in ('despesa','receita')),
  categoria        text not null check (categoria in ('terceirizado','alimentacao','cacamba','aluguel_equipamento',
                     'indenizacao','transporte','taxas','outros','venda_material','aluguel_ferramenta','outras_receitas')),
  descricao        text not null,
  valor            numeric(14,2) not null check (valor > 0),
  data             date not null default (now() at time zone 'America/Sao_Paulo')::date,
  etapa_id         uuid references public.etapas(id) on delete set null,
  profissional_id  uuid references public.usuarios(id),
  fornecedor_id    uuid references public.fornecedores(id),
  empresa          text,
  nota_numero      text,
  nota_foto        text,
  origem_tipo      text,
  origem_id        uuid,
  criado_por       uuid default auth.uid() references public.usuarios(id),
  criado_em        timestamptz not null default now(),
  check (categoria <> 'terceirizado' or (empresa is not null and nota_foto is not null))
);
create index if not exists lanc_obra on public.lancamentos (obra_id, data desc);
alter table public.lancamentos enable row level security;
drop policy if exists lanc_fin on public.lancamentos;
create policy lanc_fin on public.lancamentos for all to authenticated
  using (public.eh_financeiro(obra_id)) with check (public.eh_financeiro(obra_id));

-- Pagamentos de mão de obra: financeiro também lança
drop policy if exists pag_gestor on public.pagamentos;
create policy pag_gestor on public.pagamentos for all to authenticated
  using (public.eh_financeiro(obra_id)) with check (public.eh_financeiro(obra_id));
drop policy if exists pag_ver on public.pagamentos;
create policy pag_ver on public.pagamentos for select to authenticated
  using (public.eh_financeiro(obra_id) or (profissional_id = auth.uid() and public.pode_ver(obra_id)));
alter table public.pagamentos drop constraint if exists pagamentos_tipo_check;
alter table public.pagamentos add constraint pagamentos_tipo_check
  check (tipo in ('empreitada','diaria','semanal','mensal','equipamento','outro'));

-- ---------------------------------------------------------------------
-- 6. MATERIAIS: código, categoria, unidades, aberto, lotes
-- ---------------------------------------------------------------------
create sequence if not exists public.seq_material;
create sequence if not exists public.seq_ferramenta;

alter table public.itens drop constraint if exists itens_tipo_check;
alter table public.itens add constraint itens_tipo_check check (tipo in ('consumivel','ferramenta','epi','acessorio'));
alter table public.itens
  add column if not exists codigo text unique,
  add column if not exists categoria text,
  add column if not exists uso_geral boolean not null default false,
  add column if not exists situacao text not null default 'ativo',
  add column if not exists unidades_uso jsonb not null default '[]';
alter table public.itens drop constraint if exists itens_situacao_check;
alter table public.itens add constraint itens_situacao_check check (situacao in ('ativo','parado'));

create or replace function public.trg_codigo_item() returns trigger language plpgsql as $$
begin
  if new.codigo is null or trim(new.codigo) = '' then new.codigo := 'MAT-' || lpad(nextval('public.seq_material')::text, 5, '0'); end if;
  new.codigo := upper(trim(new.codigo));
  return new;
end $$;
drop trigger if exists a_codigo on public.itens;
create trigger a_codigo before insert or update of codigo on public.itens for each row execute function public.trg_codigo_item();
update public.itens set codigo = null where codigo is null;   -- gera código para os antigos

alter table public.estoque_saldos add column if not exists aberto numeric(14,3) not null default 0;

alter table public.retiradas
  add column if not exists ferramenta_id uuid references public.ferramentas(id),
  add column if not exists unidade_informada text,
  add column if not exists quantidade_informada numeric(14,3),
  add column if not exists aberta boolean not null default false;

alter table public.movimentacoes drop constraint if exists movimentacoes_tipo_check;
alter table public.movimentacoes add constraint movimentacoes_tipo_check check (tipo in (
  'entrada_compra','entrada_avulsa','saida_uso','devolucao','transferencia_saida','transferencia_entrada','perda',
  'ajuste_mais','ajuste_menos','estorno','venda','doacao','devolucao_compra'));
alter table public.movimentacoes
  add column if not exists ferramenta_id uuid references public.ferramentas(id),
  add column if not exists aberta boolean not null default false,
  add column if not exists fornecedor_id uuid references public.fornecedores(id);

create table if not exists public.estoque_lotes (
  id                   uuid primary key default gen_random_uuid(),
  obra_id              uuid not null references public.obras(id) on delete cascade,
  item_id              uuid not null references public.itens(id),
  fornecedor_id        uuid references public.fornecedores(id),
  custo_unitario       numeric(14,4) not null,
  quantidade_inicial   numeric(14,3) not null,
  quantidade_restante  numeric(14,3) not null check (quantidade_restante >= 0),
  movimentacao_id      uuid references public.movimentacoes(id),
  criado_em            timestamptz not null default now()
);
create index if not exists lotes_item on public.estoque_lotes (obra_id, item_id, criado_em);
alter table public.estoque_lotes enable row level security;
drop policy if exists lotes_ver on public.estoque_lotes;
create policy lotes_ver on public.estoque_lotes for select to authenticated using (public.eh_financeiro(obra_id));

-- Sinal, validações, saldo, saco aberto e lotes (cada compra mantém o próprio valor)
create or replace function public.trg_mov_antes() returns trigger
language plpgsql security definer set search_path = public as $$
declare v_orig movimentacoes; v_item itens;
begin
  select * into v_item from itens where id = new.item_id;
  if v_item.gestor_id <> (select gestor_id from obras where id = new.obra_id) then
    raise exception 'Item não pertence ao almoxarifado deste gestor.';
  end if;
  if v_item.tipo = 'ferramenta' then raise exception 'Ferramentas são controladas no módulo Ferramentas.'; end if;
  if new.tipo = 'estorno' then
    select * into v_orig from movimentacoes where id = new.estorno_de;
    if v_orig.id is null then raise exception 'Movimentação original não encontrada.'; end if;
    new.sinal := -v_orig.sinal;
  else
    new.sinal := case when new.tipo in ('entrada_compra','entrada_avulsa','devolucao','transferencia_entrada','ajuste_mais') then 1 else -1 end;
  end if;
  if new.usuario_id is null then new.usuario_id := auth.uid(); end if;
  return new;
end $$;

create or replace function public.trg_mov_depois() returns trigger
language plpgsql security definer set search_path = public as $$
declare v_saldo numeric; v_total numeric; v_item itens; l record; v_falta numeric;
begin
  insert into estoque_saldos (obra_id, item_id, quantidade)
  values (new.obra_id, new.item_id, new.sinal * new.quantidade)
  on conflict (obra_id, item_id)
  do update set quantidade = estoque_saldos.quantidade + excluded.quantidade, atualizado_em = now()
  returning quantidade into v_saldo;

  if v_saldo < 0 then
    select * into v_item from itens where id = new.item_id;
    raise exception 'Estoque insuficiente de "%": faltam % %.', v_item.nome, -v_saldo, v_item.unidade;
  end if;

  -- saco / embalagem aberta
  if new.tipo = 'devolucao' and new.aberta then
    update estoque_saldos set aberto = least(quantidade, aberto + new.quantidade) where obra_id = new.obra_id and item_id = new.item_id;
  elsif new.sinal = -1 then
    update estoque_saldos set aberto = greatest(0, least(aberto - new.quantidade, quantidade)) where obra_id = new.obra_id and item_id = new.item_id;
  end if;

  -- lotes: entrada cria um lote com o próprio custo; saída consome do mais antigo
  if new.sinal = 1 then
    insert into estoque_lotes (obra_id, item_id, fornecedor_id, custo_unitario, quantidade_inicial, quantidade_restante, movimentacao_id)
    values (new.obra_id, new.item_id, new.fornecedor_id,
            coalesce(new.custo_unitario, (select custo_medio from itens where id = new.item_id), 0),
            new.quantidade, new.quantidade, new.id);
  else
    v_falta := new.quantidade;
    for l in select id, quantidade_restante from estoque_lotes
             where obra_id = new.obra_id and item_id = new.item_id and quantidade_restante > 0
             order by criado_em, id for update loop
      exit when v_falta <= 0;
      update estoque_lotes set quantidade_restante = quantidade_restante - least(v_falta, l.quantidade_restante) where id = l.id;
      v_falta := v_falta - least(v_falta, l.quantidade_restante);
    end loop;
  end if;

  if new.sinal = 1 and new.tipo in ('entrada_compra','entrada_avulsa') and new.custo_unitario is not null then
    select sum(quantidade) into v_total from estoque_saldos where item_id = new.item_id;
    update itens set custo_medio = case when v_total > 0
      then ((custo_medio * greatest(v_total - new.quantidade, 0)) + new.custo_unitario * new.quantidade) / v_total
      else new.custo_unitario end
    where id = new.item_id;
  end if;
  return null;
end $$;

-- Retirada: etapa obrigatória (menos uso geral e acessório), acessório pede a ferramenta, aberto vai junto
create or replace function public.trg_retirada_valida() returns trigger
language plpgsql security definer set search_path = public as $$
declare v_item itens; v_aberto numeric;
begin
  select * into v_item from itens where id = new.item_id;
  if v_item.tipo = 'acessorio' and new.tipo = 'retirada' and new.ferramenta_id is null then
    raise exception 'Informe em qual ferramenta o acessório "%" será usado.', v_item.nome;
  end if;
  if new.tipo = 'retirada' and new.etapa_id is null and not v_item.uso_geral and v_item.tipo <> 'acessorio' then
    raise exception '"%" não é de uso geral: informe a etapa ou tarefa onde será usado.', v_item.nome;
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
drop trigger if exists a_retirada_valida on public.retiradas;
create trigger a_retirada_valida before insert on public.retiradas for each row execute function public.trg_retirada_valida();

create or replace function public.decidir_retirada(p_id uuid, p_aprovar boolean, p_obs text default null)
returns void language plpgsql security definer set search_path = public as $$
declare v retiradas;
begin
  select * into v from retiradas where id = p_id for update;
  if v.id is null or not public.eh_gestor(v.obra_id) then raise exception 'Solicitação não encontrada.'; end if;
  if v.status <> 'pendente' then raise exception 'Esta solicitação já foi decidida.'; end if;
  if p_aprovar then
    insert into movimentacoes (obra_id, item_id, tipo, quantidade, custo_unitario, etapa_id, usuario_id,
                               aprovado_por, origem_tipo, origem_id, motivo, ferramenta_id, aberta)
    select v.obra_id, v.item_id, case when v.tipo = 'retirada' then 'saida_uso' else 'devolucao' end,
           v.quantidade, i.custo_medio, v.etapa_id, v.solicitante_id, auth.uid(), 'retirada', v.id, v.observacao,
           v.ferramenta_id, v.aberta
    from itens i where i.id = v.item_id;
  end if;
  update retiradas set status = case when p_aprovar then 'aprovada' else 'recusada' end,
         decidido_por = auth.uid(), decidido_em = now(), observacao = coalesce(nullif(trim(p_obs), ''), observacao)
  where id = p_id;
end $$;

-- Sobras: vender (vira receita) ou doar
create or replace function public.baixar_sobra(p_obra uuid, p_item uuid, p_quantidade numeric, p_tipo text,
                                               p_valor numeric default null, p_destino text default null)
returns void language plpgsql security definer set search_path = public as $$
declare v_mov uuid; v_nome text;
begin
  if not public.eh_financeiro(p_obra) then raise exception 'Só o gestor ou o financeiro vende ou doa material.'; end if;
  if p_tipo not in ('venda','doacao') then raise exception 'Escolha venda ou doação.'; end if;
  if p_tipo = 'venda' and coalesce(p_valor, 0) <= 0 then raise exception 'Informe o valor da venda.'; end if;
  select nome into v_nome from itens where id = p_item;
  insert into movimentacoes (obra_id, item_id, tipo, quantidade, usuario_id, aprovado_por, origem_tipo, motivo)
  values (p_obra, p_item, p_tipo, p_quantidade, auth.uid(), auth.uid(), 'sobra',
          case when p_tipo = 'venda' then 'Venda' else 'Doação' end || coalesce(' para ' || nullif(trim(p_destino), ''), ''))
  returning id into v_mov;
  if p_tipo = 'venda' then
    insert into lancamentos (obra_id, tipo, categoria, descricao, valor, origem_tipo, origem_id, empresa)
    values (p_obra, 'receita', 'venda_material', format('Venda de %s %s', p_quantidade, v_nome), p_valor, 'movimentacao', v_mov, nullif(trim(p_destino), ''));
  end if;
end $$;

-- ---------------------------------------------------------------------
-- 7. FERRAMENTAS
-- ---------------------------------------------------------------------
alter table public.ferramentas drop constraint if exists ferramentas_estado_check;
update public.ferramentas set estado = 'inativa' where estado = 'baixada';
alter table public.ferramentas add constraint ferramentas_estado_check
  check (estado in ('disponivel','em_uso','quebrada','manutencao','inativa','alugada'));
alter table public.ferramentas
  add column if not exists codigo text unique,
  add column if not exists tipo text,
  add column if not exists eletrica boolean not null default false,
  add column if not exists fonte_energia text,
  add column if not exists medir_consumo boolean not null default false,
  add column if not exists usa_acessorio boolean not null default false,
  add column if not exists propriedade text not null default 'obra',
  add column if not exists dono_id uuid references public.usuarios(id),
  add column if not exists fornecedor_id uuid references public.fornecedores(id),
  add column if not exists aluguel_valor numeric(14,2),
  add column if not exists aluguel_cobranca text,
  add column if not exists aluguel_inicio date,
  add column if not exists aluguel_fim date,
  add column if not exists observacao text;
alter table public.ferramentas drop constraint if exists ferramentas_fonte_check;
alter table public.ferramentas add constraint ferramentas_fonte_check check (fonte_energia is null or fonte_energia in ('rede','bateria','solar'));
alter table public.ferramentas drop constraint if exists ferramentas_propriedade_check;
alter table public.ferramentas add constraint ferramentas_propriedade_check check (propriedade in ('obra','propria_profissional','alugada_terceiro'));
alter table public.ferramentas alter column patrimonio drop not null;

create or replace function public.trg_codigo_ferramenta() returns trigger language plpgsql as $$
begin
  if new.codigo is null or trim(new.codigo) = '' then new.codigo := 'FER-' || lpad(nextval('public.seq_ferramenta')::text, 5, '0'); end if;
  new.codigo := upper(trim(new.codigo));
  if new.patrimonio is null then new.patrimonio := new.codigo; end if;
  if not new.eletrica then new.fonte_energia := null; new.medir_consumo := false; end if;
  if new.fonte_energia is distinct from 'rede' then new.medir_consumo := false; end if;
  return new;
end $$;
drop trigger if exists a_codigo on public.ferramentas;
create trigger a_codigo before insert or update on public.ferramentas for each row execute function public.trg_codigo_ferramenta();
update public.ferramentas set codigo = null where codigo is null;

-- Histórico de ocorrências (quebra, manutenção, retorno, inativação)
create table if not exists public.ocorrencias_ferramenta (
  id                 uuid primary key default gen_random_uuid(),
  ferramenta_id      uuid not null references public.ferramentas(id) on delete cascade,
  obra_id            uuid references public.obras(id) on delete set null,
  tipo               text not null check (tipo in ('quebra','manutencao','retorno','inativacao','reativacao')),
  informado_por      uuid not null default auth.uid() references public.usuarios(id),
  responsavel_id     uuid references public.usuarios(id),
  indenizar          boolean,
  valor_indenizacao  numeric(14,2),
  observacao         text,
  criado_em          timestamptz not null default now()
);
alter table public.ocorrencias_ferramenta enable row level security;
drop policy if exists ocorr_ver on public.ocorrencias_ferramenta;
create policy ocorr_ver on public.ocorrencias_ferramenta for select to authenticated
  using (exists (select 1 from ferramentas f where f.id = ferramenta_id and f.gestor_id = auth.uid())
         or (obra_id is not null and public.pode_ver(obra_id)));

-- Profissional pega uma ferramenta disponível (vira "em uso" no nome dele)
create or replace function public.pegar_ferramenta(p_ferramenta uuid, p_obra uuid) returns uuid
language plpgsql security definer set search_path = public as $$
declare f ferramentas; v_id uuid;
begin
  if not public.pode_editar(p_obra, 'almoxarifado') then raise exception 'Sem acesso a esta obra.'; end if;
  select * into f from ferramentas where id = p_ferramenta for update;
  if f.id is null or f.gestor_id <> public.gestor_de(p_obra) then raise exception 'Ferramenta não encontrada.'; end if;
  if f.estado <> 'disponivel' then raise exception 'A ferramenta não está disponível (%).', f.estado; end if;
  insert into emprestimos (ferramenta_id, obra_id, profissional_id, entregue_por) values (p_ferramenta, p_obra, auth.uid(), auth.uid())
  returning id into v_id;
  update ferramentas set estado = 'em_uso', obra_id = p_obra where id = p_ferramenta;
  return v_id;
end $$;

create or replace function public.devolver_ferramenta(p_emprestimo uuid, p_estado text, p_obs text default null)
returns uuid language plpgsql security definer set search_path = public as $$
declare e emprestimos; v_plug uuid;
begin
  select * into e from emprestimos where id = p_emprestimo for update;
  if e.id is null or not (public.eh_gestor(e.obra_id) or e.profissional_id = auth.uid()) then raise exception 'Empréstimo não encontrado.'; end if;
  if e.devolvido_em is not null then raise exception 'Esta ferramenta já foi devolvida.'; end if;
  if p_estado not in ('ok','avariada') then raise exception 'Estado inválido.'; end if;
  update emprestimos set devolvido_em = now(), estado_devolucao = p_estado, observacao = nullif(trim(p_obs), '') where id = p_emprestimo;
  update ferramentas set estado = case when p_estado = 'ok' then 'disponivel' else 'quebrada' end
  where id = e.ferramenta_id returning plug_id into v_plug;
  if p_estado = 'avariada' then
    insert into ocorrencias_ferramenta (ferramenta_id, obra_id, tipo, responsavel_id, observacao)
    values (e.ferramenta_id, e.obra_id, 'quebra', e.profissional_id, coalesce(nullif(trim(p_obs), ''), 'Devolvida com avaria'));
  end if;
  return v_plug;
end $$;

-- Informar quebra (profissional ou gestor): mostra quem estava com ela
create or replace function public.informar_quebra(p_ferramenta uuid, p_obra uuid, p_obs text) returns uuid
language plpgsql security definer set search_path = public as $$
declare f ferramentas; e emprestimos; v_id uuid;
begin
  if not public.pode_ver(p_obra) then raise exception 'Sem acesso.'; end if;
  select * into f from ferramentas where id = p_ferramenta for update;
  if f.id is null or f.gestor_id <> public.gestor_de(p_obra) then raise exception 'Ferramenta não encontrada.'; end if;
  if f.estado in ('inativa','quebrada') then raise exception 'A ferramenta já está %.', f.estado; end if;
  if coalesce(trim(p_obs), '') = '' then raise exception 'Descreva o que aconteceu.'; end if;
  select * into e from emprestimos where ferramenta_id = p_ferramenta and devolvido_em is null;
  if e.id is not null then
    update emprestimos set devolvido_em = now(), estado_devolucao = 'avariada', observacao = p_obs where id = e.id;
  end if;
  insert into ocorrencias_ferramenta (ferramenta_id, obra_id, tipo, responsavel_id, observacao)
  values (p_ferramenta, p_obra, 'quebra', coalesce(e.profissional_id, auth.uid()), p_obs) returning id into v_id;
  update ferramentas set estado = 'quebrada' where id = p_ferramenta;
  perform notificar(f.gestor_id, p_obra, 'ferramenta_quebrada',
    format('%s informou que "%s" (%s) quebrou: %s', nome_de(auth.uid()), f.nome, f.codigo, p_obs), 'ferramentas');
  return v_id;
end $$;

-- Gestor: manutenção, retorno, inativar / reativar
create or replace function public.mudar_estado_ferramenta(p_ferramenta uuid, p_estado text, p_obs text default null, p_obra uuid default null)
returns void language plpgsql security definer set search_path = public as $$
declare f ferramentas;
begin
  select * into f from ferramentas where id = p_ferramenta for update;
  if f.id is null or f.gestor_id <> auth.uid() then raise exception 'Só o gestor muda o estado da ferramenta.'; end if;
  if p_estado not in ('manutencao','disponivel','inativa') then raise exception 'Estado inválido.'; end if;
  if f.estado in ('em_uso','alugada') then raise exception 'Registre a devolução antes.'; end if;
  update ferramentas set estado = p_estado where id = p_ferramenta;
  insert into ocorrencias_ferramenta (ferramenta_id, obra_id, tipo, observacao)
  values (p_ferramenta, coalesce(p_obra, f.obra_id),
          case p_estado when 'manutencao' then 'manutencao' when 'inativa' then 'inativacao'
                        else case when f.estado = 'inativa' then 'reativacao' else 'retorno' end end,
          nullif(trim(p_obs), ''));
end $$;

-- Indenização: só para ferramenta própria do profissional
create or replace function public.decidir_indenizacao(p_ocorrencia uuid, p_indenizar boolean, p_valor numeric default null)
returns void language plpgsql security definer set search_path = public as $$
declare o ocorrencias_ferramenta; f ferramentas;
begin
  select * into o from ocorrencias_ferramenta where id = p_ocorrencia for update;
  select * into f from ferramentas where id = o.ferramenta_id;
  if o.id is null or o.tipo <> 'quebra' then raise exception 'Ocorrência de quebra não encontrada.'; end if;
  if not public.eh_financeiro(o.obra_id) then raise exception 'Só o gestor ou o financeiro decide a indenização.'; end if;
  if f.propriedade <> 'propria_profissional' then raise exception 'Indenização vale só para ferramenta própria do profissional.'; end if;
  if o.indenizar is not null then raise exception 'A indenização já foi decidida.'; end if;
  if p_indenizar and coalesce(p_valor, 0) <= 0 then raise exception 'Informe o valor da indenização.'; end if;
  update ocorrencias_ferramenta set indenizar = p_indenizar, valor_indenizacao = case when p_indenizar then p_valor end where id = o.id;
  if p_indenizar then
    insert into lancamentos (obra_id, tipo, categoria, descricao, valor, profissional_id, origem_tipo, origem_id)
    values (o.obra_id, 'despesa', 'indenizacao', format('Indenização: %s (%s)', f.nome, f.codigo), p_valor, f.dono_id, 'ocorrencia', o.id);
  end if;
end $$;

-- Uso simulado (sem tomada inteligente): só um cálculo de energia por obra
create table if not exists public.usos_ferramenta (
  id             uuid primary key default gen_random_uuid(),
  ferramenta_id  uuid not null references public.ferramentas(id) on delete cascade,
  obra_id        uuid not null references public.obras(id) on delete cascade,
  usuario_id     uuid not null default auth.uid() references public.usuarios(id),
  inicio         timestamptz not null default now(),
  fim            timestamptz,
  kwh            numeric(12,4)
);
create unique index if not exists uso_aberto on public.usos_ferramenta (ferramenta_id) where fim is null;
alter table public.usos_ferramenta enable row level security;
drop policy if exists usos_ver on public.usos_ferramenta;
create policy usos_ver on public.usos_ferramenta for select to authenticated using (public.pode_ver(obra_id));

create or replace function public.iniciar_uso(p_ferramenta uuid, p_obra uuid) returns uuid
language plpgsql security definer set search_path = public as $$
declare f ferramentas; v_id uuid;
begin
  if not public.pode_editar(p_obra, 'ferramentas') then raise exception 'Sem acesso.'; end if;
  select * into f from ferramentas where id = p_ferramenta;
  if f.id is null or f.gestor_id <> public.gestor_de(p_obra) then raise exception 'Ferramenta não encontrada.'; end if;
  if not f.eletrica then raise exception 'Esta ferramenta não é elétrica.'; end if;
  insert into usos_ferramenta (ferramenta_id, obra_id) values (p_ferramenta, p_obra) returning id into v_id;
  return v_id;
end $$;

create or replace function public.parar_uso(p_uso uuid) returns numeric
language plpgsql security definer set search_path = public as $$
declare u usos_ferramenta; f ferramentas; v_kwh numeric := 0;
begin
  select * into u from usos_ferramenta where id = p_uso for update;
  if u.id is null or u.fim is not null or not public.pode_ver(u.obra_id) then raise exception 'Uso não encontrado.'; end if;
  select * into f from ferramentas where id = u.ferramenta_id;
  if f.fonte_energia = 'rede' and coalesce(f.potencia_w, 0) > 0 then
    v_kwh := round((f.potencia_w * extract(epoch from (now() - u.inicio)) / 3600 / 1000)::numeric, 4);
  end if;
  update usos_ferramenta set fim = now(), kwh = v_kwh where id = p_uso;
  return v_kwh;
end $$;

-- Aluguel da ferramenta para outras pessoas (receita)
create table if not exists public.alugueis_ferramenta (
  id                uuid primary key default gen_random_uuid(),
  ferramenta_id     uuid not null references public.ferramentas(id) on delete cascade,
  obra_id           uuid not null references public.obras(id) on delete cascade,
  cliente           text not null,
  contato           text,
  inicio            date not null default (now() at time zone 'America/Sao_Paulo')::date,
  previsao_retorno  date,
  cobranca          text not null check (cobranca in ('diaria','semanal','mensal','fixo')),
  valor             numeric(14,2) not null check (valor > 0),
  valor_recebido    numeric(14,2),
  retorno_em        timestamptz,
  status            text not null default 'ativo' check (status in ('ativo','devolvido','cancelado')),
  observacao        text,
  criado_por        uuid default auth.uid() references public.usuarios(id),
  criado_em         timestamptz not null default now()
);
alter table public.alugueis_ferramenta enable row level security;
drop policy if exists alug_ver on public.alugueis_ferramenta;
create policy alug_ver on public.alugueis_ferramenta for select to authenticated using (public.eh_financeiro(obra_id));

create or replace function public.alugar_ferramenta(p_ferramenta uuid, p_obra uuid, p_cliente text, p_contato text,
  p_cobranca text, p_valor numeric, p_previsao date default null, p_obs text default null) returns uuid
language plpgsql security definer set search_path = public as $$
declare f ferramentas; v_id uuid;
begin
  if not public.eh_financeiro(p_obra) then raise exception 'Só o gestor ou o financeiro aluga ferramentas.'; end if;
  select * into f from ferramentas where id = p_ferramenta for update;
  if f.id is null or f.gestor_id <> public.gestor_de(p_obra) then raise exception 'Ferramenta não encontrada.'; end if;
  if f.estado <> 'disponivel' then raise exception 'A ferramenta não está disponível (%).', f.estado; end if;
  if f.propriedade <> 'obra' then raise exception 'Só ferramentas da obra podem ser alugadas para terceiros.'; end if;
  insert into alugueis_ferramenta (ferramenta_id, obra_id, cliente, contato, cobranca, valor, previsao_retorno, observacao)
  values (p_ferramenta, p_obra, trim(p_cliente), nullif(trim(p_contato), ''), p_cobranca, p_valor, p_previsao, nullif(trim(p_obs), ''))
  returning id into v_id;
  update ferramentas set estado = 'alugada' where id = p_ferramenta;
  return v_id;
end $$;

create or replace function public.receber_aluguel(p_aluguel uuid, p_valor_recebido numeric, p_estado text default 'ok')
returns void language plpgsql security definer set search_path = public as $$
declare a alugueis_ferramenta; f ferramentas;
begin
  select * into a from alugueis_ferramenta where id = p_aluguel for update;
  if a.id is null or not public.eh_financeiro(a.obra_id) then raise exception 'Aluguel não encontrado.'; end if;
  if a.status <> 'ativo' then raise exception 'Este aluguel já foi encerrado.'; end if;
  select * into f from ferramentas where id = a.ferramenta_id;
  update alugueis_ferramenta set status = 'devolvido', retorno_em = now(), valor_recebido = p_valor_recebido where id = a.id;
  update ferramentas set estado = case when p_estado = 'ok' then 'disponivel' else 'quebrada' end where id = a.ferramenta_id;
  if coalesce(p_valor_recebido, 0) > 0 then
    insert into lancamentos (obra_id, tipo, categoria, descricao, valor, empresa, origem_tipo, origem_id)
    values (a.obra_id, 'receita', 'aluguel_ferramenta', format('Aluguel de %s (%s)', f.nome, f.codigo), p_valor_recebido, a.cliente, 'aluguel', a.id);
  end if;
  if p_estado <> 'ok' then
    insert into ocorrencias_ferramenta (ferramenta_id, obra_id, tipo, observacao)
    values (a.ferramenta_id, a.obra_id, 'quebra', 'Voltou avariada do aluguel para ' || a.cliente);
  end if;
end $$;

-- ---------------------------------------------------------------------
-- 8. FORNECEDORES, PREÇOS, COMPARAÇÃO, DEVOLUÇÃO DE COMPRA
-- ---------------------------------------------------------------------
alter table public.fornecedores
  add column if not exists telefone text, add column if not exists email text, add column if not exists endereco text,
  add column if not exists cidade text, add column if not exists contato_nome text,
  add column if not exists frete_tipo text not null default 'gratis', add column if not exists frete_valor numeric(14,2) not null default 0,
  add column if not exists prazo_dias int, add column if not exists observacoes text, add column if not exists ativo boolean not null default true;
alter table public.fornecedores drop constraint if exists fornecedores_frete_check;
alter table public.fornecedores add constraint fornecedores_frete_check check (frete_tipo in ('gratis','valor','percentual'));

create table if not exists public.precos_fornecedor (
  id              uuid primary key default gen_random_uuid(),
  gestor_id       uuid not null default auth.uid() references public.usuarios(id),
  fornecedor_id   uuid not null references public.fornecedores(id) on delete cascade,
  item_id         uuid not null references public.itens(id) on delete cascade,
  valor_unitario  numeric(14,4) not null check (valor_unitario >= 0),
  origem          text not null default 'manual' check (origem in ('manual','cotacao','compra')),
  data            date not null default (now() at time zone 'America/Sao_Paulo')::date,
  criado_em       timestamptz not null default now()
);
create index if not exists precos_item on public.precos_fornecedor (item_id, fornecedor_id, criado_em desc);
alter table public.precos_fornecedor enable row level security;
drop policy if exists precos_gestor on public.precos_fornecedor;
create policy precos_gestor on public.precos_fornecedor for all to authenticated
  using (gestor_id = auth.uid()) with check (gestor_id = auth.uid());

alter table public.cotacoes add column if not exists frete numeric(14,2) not null default 0;
create table if not exists public.cotacao_itens (
  id                 uuid primary key default gen_random_uuid(),
  cotacao_id         uuid not null references public.cotacoes(id) on delete cascade,
  requisicao_item_id uuid not null references public.requisicao_itens(id) on delete cascade,
  valor_unitario     numeric(14,4) not null check (valor_unitario >= 0),
  unique (cotacao_id, requisicao_item_id)
);
alter table public.cotacao_itens enable row level security;
drop policy if exists cotitens_gestor on public.cotacao_itens;
create policy cotitens_gestor on public.cotacao_itens for all to authenticated
  using (exists (select 1 from cotacoes c where c.id = cotacao_id and public.eh_gestor(c.obra_id)))
  with check (exists (select 1 from cotacoes c where c.id = cotacao_id and public.eh_gestor(c.obra_id)));

-- Preço cotado alimenta o histórico do fornecedor
create or replace function public.trg_preco_cotado() returns trigger
language plpgsql security definer set search_path = public as $$
declare v_item uuid; v_forn uuid; v_gestor uuid;
begin
  select ri.item_id into v_item from requisicao_itens ri where ri.id = new.requisicao_item_id;
  select c.fornecedor_id, o.gestor_id into v_forn, v_gestor from cotacoes c join obras o on o.id = c.obra_id where c.id = new.cotacao_id;
  if v_item is not null then
    insert into precos_fornecedor (gestor_id, fornecedor_id, item_id, valor_unitario, origem) values (v_gestor, v_forn, v_item, new.valor_unitario, 'cotacao');
  end if;
  update cotacoes set valor_total = (select coalesce(sum(ci.valor_unitario * coalesce(ri.quantidade_aprovada, ri.quantidade)), 0)
                                     from cotacao_itens ci join requisicao_itens ri on ri.id = ci.requisicao_item_id where ci.cotacao_id = new.cotacao_id) + frete
  where id = new.cotacao_id;
  return null;
end $$;
drop trigger if exists y_preco_cotado on public.cotacao_itens;
create trigger y_preco_cotado after insert or update on public.cotacao_itens for each row execute function public.trg_preco_cotado();

-- Comparação de fornecedores para uma requisição (com frete) + recomendação
create or replace function public.comparar_fornecedores(p_req uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare r requisicoes; v_res jsonb;
begin
  select * into r from requisicoes where id = p_req;
  if r.id is null or not public.eh_gestor(r.obra_id) then raise exception 'Requisição não encontrada.'; end if;
  with linhas as (
    select ri.id, ri.item_id, coalesce(ri.quantidade_aprovada, ri.quantidade) q from requisicao_itens ri where ri.requisicao_id = p_req and ri.item_id is not null),
  ultimos as (
    select distinct on (p.fornecedor_id, p.item_id) p.fornecedor_id, p.item_id, p.valor_unitario, p.data, p.origem
    from precos_fornecedor p where p.gestor_id = auth.uid() and p.item_id in (select item_id from linhas)
    order by p.fornecedor_id, p.item_id, p.criado_em desc),
  por_forn as (
    select f.id, f.nome, f.frete_tipo, f.frete_valor, f.prazo_dias,
           count(u.item_id) itens_cotados, (select count(*) from linhas) itens_total,
           sum(u.valor_unitario * l.q) subtotal, max(u.data) atualizado,
           jsonb_agg(jsonb_build_object('linha', l.id, 'valor_unitario', u.valor_unitario, 'origem', u.origem, 'data', u.data)) precos
    from fornecedores f join ultimos u on u.fornecedor_id = f.id join linhas l on l.item_id = u.item_id
    where f.ativo group by f.id)
  select coalesce(jsonb_agg(jsonb_build_object(
      'fornecedor_id', id, 'nome', nome, 'itens_cotados', itens_cotados, 'itens_total', itens_total,
      'subtotal', subtotal, 'prazo_dias', prazo_dias, 'atualizado', atualizado, 'precos', precos,
      'frete', case frete_tipo when 'valor' then frete_valor when 'percentual' then round(subtotal * frete_valor / 100, 2) else 0 end,
      'total', subtotal + case frete_tipo when 'valor' then frete_valor when 'percentual' then round(subtotal * frete_valor / 100, 2) else 0 end)
      order by (itens_cotados = itens_total) desc,
               subtotal + case frete_tipo when 'valor' then frete_valor when 'percentual' then round(subtotal * frete_valor / 100, 2) else 0 end), '[]')
  into v_res from por_forn;
  return jsonb_build_object('fornecedores', v_res,
    'ultimo_fornecedor', (select jsonb_build_object('fornecedor_id', p.fornecedor_id, 'nome', f.nome, 'data', p.data)
                          from precos_fornecedor p join fornecedores f on f.id = p.fornecedor_id
                          where p.gestor_id = auth.uid() and p.origem = 'compra' and p.item_id in (select item_id from requisicao_itens where requisicao_id = p_req)
                          order by p.criado_em desc limit 1));
end $$;

alter table public.requisicao_itens add column if not exists unidade text;
alter table public.requisicoes drop constraint if exists requisicoes_status_check;
alter table public.requisicoes add constraint requisicoes_status_check
  check (status in ('solicitado','cotando','aprovado','comprado','entregue','devolvido','cancelado'));
alter table public.requisicoes add column if not exists devolucao_motivo text, add column if not exists origem_requisicao uuid references public.requisicoes(id);

-- Aprovação: linha sem vínculo é permitida (vira item do almoxarifado ao receber); usa preços da cotação escolhida
create or replace function public.aprovar_requisicao(
  p_id uuid, p_modalidade text, p_itens jsonb,
  p_comprador uuid default null, p_fornecedor uuid default null,
  p_previsao date default null, p_cotacao uuid default null)
returns void language plpgsql security definer set search_path = public as $$
declare r requisicoes; x record; v_total numeric := 0; v_frete numeric := 0;
begin
  select * into r from requisicoes where id = p_id for update;
  if r.id is null or not public.eh_gestor(r.obra_id) then raise exception 'Requisição não encontrada.'; end if;
  if r.status not in ('solicitado','cotando') then raise exception 'Esta requisição já foi aprovada ou encerrada.'; end if;
  if p_modalidade not in ('fornecedor','profissional') then raise exception 'Escolha como será a compra.'; end if;
  if p_modalidade = 'profissional' then
    if p_comprador is null then raise exception 'Escolha o profissional que vai comprar.'; end if;
    if p_comprador <> auth.uid() and not exists (select 1 from obra_membros where obra_id = r.obra_id and usuario_id = p_comprador and status = 'ativo') then
      raise exception 'O comprador precisa ser da equipe da obra.';
    end if;
  end if;
  for x in select (e->>'id')::uuid id, nullif(e->>'item_id','')::uuid item_id,
                  (e->>'quantidade_aprovada')::numeric qa, nullif(e->>'valor_unitario','')::numeric vu
           from jsonb_array_elements(p_itens) e loop
    if x.qa is null or x.qa <= 0 then raise exception 'Informe a quantidade aprovada de todas as linhas.'; end if;
    update requisicao_itens set quantidade_aprovada = x.qa,
           valor_unitario = coalesce(x.vu, (select ci.valor_unitario from cotacao_itens ci where ci.cotacao_id = p_cotacao and ci.requisicao_item_id = x.id)),
           item_id = coalesce(x.item_id, item_id)
    where id = x.id and requisicao_id = p_id;
  end loop;
  select coalesce(sum(quantidade_aprovada * coalesce(valor_unitario, 0)), 0) into v_total from requisicao_itens where requisicao_id = p_id;
  if p_cotacao is not null then
    update cotacoes set escolhida = (id = p_cotacao) where requisicao_id = p_id;
    select coalesce(p_fornecedor, fornecedor_id), frete into p_fornecedor, v_frete from cotacoes where id = p_cotacao;
  elsif p_fornecedor is not null then
    select case frete_tipo when 'valor' then frete_valor when 'percentual' then round(v_total * frete_valor / 100, 2) else 0 end
      into v_frete from fornecedores where id = p_fornecedor;
  end if;
  v_total := v_total + coalesce(v_frete, 0);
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

-- Recebimento: cria item para linha sem vínculo, grava preço de compra, lote com fornecedor
create or replace function public.receber_requisicao(
  p_id uuid, p_nota_foto text, p_itens jsonb,
  p_nota_numero text default null, p_valor_nota numeric default null, p_obs text default null)
returns uuid language plpgsql security definer set search_path = public as $$
declare r requisicoes; l record; v_rec uuid; v_base numeric; v_fator numeric := null; v_qtd_total numeric; v_custo numeric;
        v_gestor uuid; v_item uuid;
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
  v_gestor := gestor_de(r.obra_id);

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

  -- material sem vínculo vira item do almoxarifado
  for l in select * from requisicao_itens where requisicao_id = p_id and item_id is null and quantidade_recebida > 0 loop
    select id into v_item from itens where gestor_id = v_gestor and lower(nome) = lower(trim(l.descricao));
    if v_item is null then
      insert into itens (gestor_id, nome, tipo, unidade, categoria) values (v_gestor, trim(l.descricao), 'consumivel', coalesce(nullif(trim(l.unidade), ''), 'un'), 'Sem categoria')
      returning id into v_item;
    end if;
    update requisicao_itens set item_id = v_item where id = l.id;
  end loop;

  if p_valor_nota is not null and p_valor_nota > 0 then
    select sum(quantidade_recebida * coalesce(valor_unitario, 0)), sum(quantidade_recebida)
      into v_base, v_qtd_total from requisicao_itens where requisicao_id = p_id;
    if v_base > 0 then v_fator := p_valor_nota / v_base; end if;
  end if;

  insert into recebimentos (requisicao_id, obra_id, recebido_por, nota_numero, nota_foto, valor_nota, observacao)
  values (p_id, r.obra_id, auth.uid(), nullif(trim(p_nota_numero), ''), p_nota_foto, p_valor_nota, nullif(trim(p_obs), ''))
  returning id into v_rec;

  for l in select * from requisicao_itens where requisicao_id = p_id and quantidade_recebida > 0 loop
    v_custo := case when v_fator is not null then l.valor_unitario * v_fator
                    when p_valor_nota > 0 and v_qtd_total > 0 then p_valor_nota / v_qtd_total
                    else l.valor_unitario end;
    insert into movimentacoes (obra_id, item_id, tipo, quantidade, custo_unitario, etapa_id, usuario_id,
                               aprovado_por, origem_tipo, origem_id, motivo, fornecedor_id)
    values (r.obra_id, l.item_id, 'entrada_compra', l.quantidade_recebida, v_custo, r.etapa_id, auth.uid(), r.aprovado_por,
            'requisicao', r.id, 'NF ' || coalesce(nullif(trim(p_nota_numero), ''), 's/n'), r.fornecedor_id);
    if r.fornecedor_id is not null and v_custo is not null then
      insert into precos_fornecedor (gestor_id, fornecedor_id, item_id, valor_unitario, origem) values (v_gestor, r.fornecedor_id, l.item_id, v_custo, 'compra');
    end if;
  end loop;

  update requisicoes set status = 'entregue' where id = p_id;
  perform notificar(v_gestor, r.obra_id, 'recebimento',
    format('%s recebeu o material da requisição em "%s" (NF %s).', nome_de(auth.uid()), obra_nome(r.obra_id),
           coalesce(nullif(trim(p_nota_numero), ''), 's/n')), 'compras');
  return v_rec;
end $$;

-- Devolução de compra: refazer (nova requisição igual) ou cancelar (desistiu / estorno)
create or replace function public.devolver_compra(p_id uuid, p_itens jsonb, p_motivo text, p_acao text) returns uuid
language plpgsql security definer set search_path = public as $$
declare r requisicoes; x record; l requisicao_itens; v_nova uuid; v_total numeric := 0;
begin
  select * into r from requisicoes where id = p_id for update;
  if r.id is null or not public.eh_gestor(r.obra_id) then raise exception 'Requisição não encontrada.'; end if;
  if r.status <> 'entregue' then raise exception 'Só compras já recebidas podem ser devolvidas.'; end if;
  if p_acao not in ('refazer','cancelar') then raise exception 'Escolha refazer ou cancelar.'; end if;
  if coalesce(trim(p_motivo), '') = '' then raise exception 'Informe o motivo da devolução.'; end if;
  if p_acao = 'refazer' then
    insert into requisicoes (obra_id, etapa_id, solicitante_id, urgencia, observacao, origem_requisicao)
    values (r.obra_id, r.etapa_id, r.solicitante_id, r.urgencia, 'Refazer compra devolvida: ' || trim(p_motivo), r.id)
    returning id into v_nova;
  end if;
  for x in select (e->>'id')::uuid id, (e->>'quantidade')::numeric q from jsonb_array_elements(p_itens) e loop
    continue when coalesce(x.q, 0) <= 0;
    select * into l from requisicao_itens where id = x.id and requisicao_id = p_id;
    if l.id is null then raise exception 'Linha inválida.'; end if;
    if x.q > l.quantidade_recebida then raise exception 'Devolução maior que o recebido.'; end if;
    insert into movimentacoes (obra_id, item_id, tipo, quantidade, custo_unitario, usuario_id, aprovado_por, origem_tipo, origem_id, motivo, fornecedor_id)
    values (r.obra_id, l.item_id, 'devolucao_compra', x.q,
            (select custo_unitario from movimentacoes where origem_id = r.id and item_id = l.item_id and tipo = 'entrada_compra' limit 1),
            auth.uid(), auth.uid(), 'requisicao', r.id, 'Devolução: ' || trim(p_motivo), r.fornecedor_id);
    v_total := v_total + x.q;
    if v_nova is not null then
      insert into requisicao_itens (requisicao_id, item_id, descricao, unidade, quantidade) values (v_nova, l.item_id, l.descricao, l.unidade, x.q);
    end if;
  end loop;
  if v_total = 0 then raise exception 'Informe a quantidade a devolver.'; end if;
  update requisicoes set status = 'devolvido', devolucao_motivo = trim(p_motivo) where id = p_id;
  return v_nova;
end $$;

-- Requisição editável e apagável
drop policy if exists req_editar on public.requisicoes;
create policy req_editar on public.requisicoes for update to authenticated
  using ((public.eh_gestor(obra_id) and status in ('solicitado','cotando')) or (solicitante_id = auth.uid() and status = 'solicitado'))
  with check (public.pode_ver(obra_id));
drop policy if exists req_apagar on public.requisicoes;
create policy req_apagar on public.requisicoes for delete to authenticated
  using (public.eh_gestor(obra_id) and status not in ('entregue','devolvido'));
drop policy if exists reqitens_criar on public.requisicao_itens;
create policy reqitens_criar on public.requisicao_itens for insert to authenticated
  with check (exists (select 1 from requisicoes r where r.id = requisicao_id
                      and ((r.status in ('solicitado','cotando') and public.eh_gestor(r.obra_id)) or (r.status = 'solicitado' and r.solicitante_id = auth.uid()))));
drop policy if exists reqitens_editar on public.requisicao_itens;
create policy reqitens_editar on public.requisicao_itens for update to authenticated
  using (exists (select 1 from requisicoes r where r.id = requisicao_id
                 and ((r.status in ('solicitado','cotando') and public.eh_gestor(r.obra_id)) or (r.status = 'solicitado' and r.solicitante_id = auth.uid()))));
drop policy if exists reqitens_apagar on public.requisicao_itens;
create policy reqitens_apagar on public.requisicao_itens for delete to authenticated
  using (exists (select 1 from requisicoes r where r.id = requisicao_id
                 and ((r.status in ('solicitado','cotando') and public.eh_gestor(r.obra_id)) or (r.status = 'solicitado' and r.solicitante_id = auth.uid()))));

-- ---------------------------------------------------------------------
-- 9. CUSTOS DA OBRA (inclui lançamentos e receitas) e permissões
-- ---------------------------------------------------------------------
create or replace function public.custos_obra(p_obra uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare o obras; v_mat numeric; v_mao numeric; v_terc numeric; v_eqp numeric; v_eqp_l numeric; v_out numeric; v_out_l numeric;
        v_ene numeric; v_estoque numeric; v_receitas numeric;
begin
  if not public.eh_financeiro(p_obra) then raise exception 'Só o gestor ou o financeiro vê os custos da obra.'; end if;
  select * into o from obras where id = p_obra;
  select coalesce(sum(sinal * quantidade * coalesce(custo_unitario, 0)), 0) into v_mat
    from movimentacoes where obra_id = p_obra and origem_tipo = 'requisicao';
  select coalesce(sum(valor) filter (where tipo in ('empreitada','diaria','semanal','mensal')), 0),
         coalesce(sum(valor) filter (where tipo = 'equipamento'), 0),
         coalesce(sum(valor) filter (where tipo = 'outro'), 0)
    into v_mao, v_eqp, v_out from pagamentos where obra_id = p_obra;
  select coalesce(sum(valor) filter (where categoria = 'terceirizado'), 0),
         coalesce(sum(valor) filter (where categoria in ('cacamba','aluguel_equipamento')), 0),
         coalesce(sum(valor) filter (where categoria in ('alimentacao','indenizacao','transporte','taxas','outros')), 0),
         coalesce(sum(valor) filter (where tipo = 'receita'), 0)
    into v_terc, v_eqp_l, v_out_l, v_receitas from lancamentos where obra_id = p_obra;
  select coalesce(sum(custo), 0) into v_ene from vw_energia_diaria where obra_id = p_obra;
  select coalesce(sum(quantidade_restante * custo_unitario), 0) into v_estoque from estoque_lotes where obra_id = p_obra;
  return jsonb_build_object(
    'area_m2', o.area_m2, 'orcamento_total', o.orcamento_total, 'estoque_disponivel', v_estoque, 'receitas', v_receitas,
    'categorias', jsonb_build_array(
      jsonb_build_object('chave','mao_obra','nome','Mão de obra e terceirizados','orcado', o.orc_mao_obra,'realizado', v_mao + v_terc),
      jsonb_build_object('chave','material','nome','Material','orcado', o.orc_material,'realizado', v_mat),
      jsonb_build_object('chave','equipamentos','nome','Equipamentos, aluguéis e energia','orcado', o.orc_equipamentos,'realizado', v_eqp + v_eqp_l + v_ene),
      jsonb_build_object('chave','outros','nome','Outros (alimentação, transporte...)','orcado', o.orc_outros,'realizado', v_out + v_out_l)),
    'por_etapa', (
      select coalesce(jsonb_agg(jsonb_build_object('numero', e.numero, 'nome', e.nome, 'percentual', e.percentual,
        'material', (select coalesce(sum(m.sinal * m.quantidade * coalesce(m.custo_unitario,0)), 0) from movimentacoes m
                     where m.origem_tipo = 'requisicao' and m.etapa_id in (select id from etapas where id = e.id or parent_id = e.id)),
        'mao_obra', (select coalesce(sum(p.valor), 0) from pagamentos p where p.etapa_id in (select id from etapas where id = e.id or parent_id = e.id))
                  + (select coalesce(sum(l.valor), 0) from lancamentos l where l.tipo = 'despesa' and l.etapa_id in (select id from etapas where id = e.id or parent_id = e.id)),
        'energia',  (select coalesce(sum(v.custo), 0) from vw_energia_diaria v where v.etapa_id in (select id from etapas where id = e.id or parent_id = e.id)))
        order by e.numero), '[]')
      from etapas e where e.obra_id = p_obra and e.parent_id is null));
end $$;

create or replace function public.minhas_permissoes(p_obra uuid) returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object(
    'gestor', public.eh_gestor(p_obra),
    'membro', public.eh_membro(p_obra),
    'financeiro', public.eh_financeiro(p_obra),
    'status', (select status from obras where id = p_obra),
    'etapas', coalesce((select etapas from obra_membros where obra_id = p_obra and usuario_id = auth.uid() and status = 'ativo'), '{}'),
    'especialidades', coalesce((select especialidades from obra_membros where obra_id = p_obra and usuario_id = auth.uid() and status = 'ativo'), '{}'),
    'funcao', (select funcao from obra_membros where obra_id = p_obra and usuario_id = auth.uid() and status = 'ativo'),
    'editar', jsonb_build_object(
      'cronograma',   public.pode_editar(p_obra, 'cronograma'),
      'diario',       public.pode_editar(p_obra, 'diario'),
      'almoxarifado', public.pode_editar(p_obra, 'almoxarifado'),
      'compras',      public.pode_editar(p_obra, 'compras'),
      'ferramentas',  public.pode_editar(p_obra, 'ferramentas'),
      'financeiro',   public.pode_editar(p_obra, 'financeiro')));
$$;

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
      'kwh_simulado_mes', (select coalesce(sum(kwh), 0) from usos_ferramenta where obra_id = p_obra and inicio >= v_mes),
      'plugs', (select coalesce(jsonb_agg(jsonb_build_object('id', id, 'nome', nome, 'online', online, 'ligado', ligado,
                       'potencia_w', potencia_atual_w, 'ultima_leitura_em', ultima_leitura_em) order by nome), '[]')
                from plugs where obra_id = p_obra)),
    'alertas_estoque', (select coalesce(jsonb_agg(jsonb_build_object('item', i.nome, 'saldo', coalesce(s.quantidade, 0),
                              'minimo', i.estoque_minimo, 'unidade', i.unidade)), '[]')
                        from itens i left join estoque_saldos s on s.item_id = i.id and s.obra_id = p_obra
                        where i.gestor_id = (select gestor_id from obras where id = p_obra)
                          and i.ativo and i.situacao = 'ativo' and i.tipo <> 'ferramenta' and i.estoque_minimo > 0
                          and coalesce(s.quantidade, 0) < i.estoque_minimo
                          and exists (select 1 from movimentacoes m where m.obra_id = p_obra and m.item_id = i.id)),
    'ultimo_impedimento', (select jsonb_build_object('data', data, 'impedimento', impedimento, 'situacao', situacao)
                           from diario where obra_id = p_obra and (situacao <> 'normal' or impedimento is not null)
                           order by data desc, criado_em desc limit 1),
    'pendencias', jsonb_build_object(
      'convites_pendentes', case when v_gestor then (select count(*) from convites where obra_id = p_obra and status = 'pendente' and expira_em > now()) end,
      'retiradas_pendentes', (select count(*) from retiradas where obra_id = p_obra and status = 'pendente' and (v_gestor or solicitante_id = auth.uid())),
      'requisicoes_abertas', (select count(*) from requisicoes where obra_id = p_obra and status in ('solicitado','cotando') and (v_gestor or solicitante_id = auth.uid())),
      'entregas_previstas', (select count(*) from requisicoes where obra_id = p_obra
                               and (status = 'comprado' or (status = 'aprovado' and modalidade = 'profissional' and (v_gestor or comprador_id = auth.uid())))),
      'ferramentas_emprestadas', (select count(*) from emprestimos where obra_id = p_obra and devolvido_em is null and (v_gestor or profissional_id = auth.uid())),
      'ferramentas_quebradas', (select count(*) from ferramentas where gestor_id = (select gestor_id from obras where id = p_obra) and estado = 'quebrada'),
      'minhas_tarefas', (select count(*) from tarefas t where t.obra_id = p_obra and t.status <> 'concluida' and public.pode_trabalhar_tarefa(t.id)
                          and (v_gestor is false or t.responsavel_id = auth.uid())))
  );
  if public.eh_financeiro(p_obra) then
    v_res := v_res || jsonb_build_object('custos', public.custos_obra(p_obra));
  end if;
  return v_res;
end $$;

-- Ferramentas e catálogo visíveis para quem é da obra (pegar, pesquisar por código)
drop policy if exists ferramentas_ver on public.ferramentas;
create policy ferramentas_ver on public.ferramentas for select to authenticated
  using (gestor_id = auth.uid() or exists (select 1 from obras o where o.gestor_id = ferramentas.gestor_id and public.pode_ver(o.id)));

-- Gatilhos padrão nas tabelas novas
do $$
declare r record; t text;
begin
  for r in select * from (values ('apontamentos','cronograma'),('empreitadas','financeiro'),('lancamentos','financeiro'),
                                 ('usos_ferramenta','ferramentas'),('alugueis_ferramenta','financeiro')) v(t, m) loop
    execute format('drop trigger if exists b_trava_obra on public.%I', r.t);
    execute format('create trigger b_trava_obra before insert or update or delete on public.%I for each row execute function public.trg_trava_obra(%L)', r.t, r.m);
  end loop;
  foreach t in array array['apontamentos','remuneracoes','empreitadas','lancamentos','ocorrencias_ferramenta','alugueis_ferramenta','precos_fornecedor'] loop
    execute format('drop trigger if exists z_auditoria on public.%I', t);
    execute format('create trigger z_auditoria after insert or update or delete on public.%I for each row execute function public.trg_auditoria()', t);
  end loop;
end $$;

-- Permissões
grant select, insert, update, delete on all tables in schema public to authenticated;
grant usage, select on all sequences in schema public to authenticated, service_role;
grant all on all tables in schema public to service_role;
revoke all on public.usuarios_segredos from authenticated;
revoke insert, update, delete on public.auditoria, public.recebimentos, public.apontamentos, public.estoque_lotes,
       public.ocorrencias_ferramenta, public.usos_ferramenta, public.alugueis_ferramenta from authenticated;
revoke all on all tables in schema public from anon;
revoke execute on all functions in schema public from anon;
grant execute on all functions in schema public to authenticated, service_role;
revoke execute on function public.verificar_codigo_recuperacao(text, text), public.gestor_pode_resetar(uuid, uuid),
  public.definir_codigo_recuperacao(uuid, text), public.encerrar_sessoes(uuid), public.notificar(uuid, uuid, text, text, text),
  public.limpar_notificacoes(), public.recalcular_etapa(uuid), public.nome_de(uuid), public.obra_nome(uuid), public.gestor_de(uuid)
  from authenticated;

do $$
declare t text;
begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    foreach t in array array['apontamentos','lancamentos','ferramentas'] loop
      if not exists (select 1 from pg_publication_tables where pubname = 'supabase_realtime' and tablename = t) then
        execute format('alter publication supabase_realtime add table public.%I', t);
      end if;
    end loop;
  end if;
end $$;

notify pgrst, 'reload schema';
