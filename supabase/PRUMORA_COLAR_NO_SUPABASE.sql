-- PRUMORA: TUDO EM UM. Cole este arquivo inteiro no SQL Editor do Supabase e clique em Run (só uma vez, em banco vazio).

-- ===== 20261208000001_prumora_schema.sql =====
-- =====================================================================
-- PRUMORA - Esquema do banco (Supabase / PostgreSQL)
-- Perfis: gestor e profissional | Login só com usuário e senha
-- =====================================================================

create schema if not exists extensions;
create extension if not exists pgcrypto with schema extensions;

-- ---------------------------------------------------------------------
-- 1. ACESSO
-- ---------------------------------------------------------------------
create table public.usuarios (
  id             uuid primary key references auth.users(id) on delete cascade,
  usuario        text not null unique check (usuario ~ '^[a-z0-9._]{3,30}$'),
  nome_exibicao  text not null check (char_length(nome_exibicao) between 1 and 80),
  perfil         text not null check (perfil in ('gestor','profissional')),
  ativo          boolean not null default true,
  criado_em      timestamptz not null default now(),
  atualizado_em  timestamptz not null default now()
);

-- Segredos ficam em tabela separada, sem nenhuma política de leitura
create table public.usuarios_segredos (
  usuario_id     uuid primary key references public.usuarios(id) on delete cascade,
  codigo_hash    text not null,
  atualizado_em  timestamptz not null default now()
);

-- ---------------------------------------------------------------------
-- 2. OBRA, EQUIPE, CONVITES, LIBERAÇÕES
-- ---------------------------------------------------------------------
create table public.obras (
  id               uuid primary key default gen_random_uuid(),
  gestor_id        uuid not null default auth.uid() references public.usuarios(id),
  nome             text not null check (char_length(nome) between 2 and 120),
  endereco         text,
  status           text not null default 'planejamento'
                   check (status in ('planejamento','em_andamento','finalizada')),
  data_inicio      date,
  data_fim         date,
  finalizada_em    timestamptz,
  orcamento_total  numeric(14,2) not null default 0 check (orcamento_total >= 0),
  criado_em        timestamptz not null default now(),
  atualizado_em    timestamptz not null default now()
);
create index on public.obras (gestor_id);

create table public.obra_membros (
  id          uuid primary key default gen_random_uuid(),
  obra_id     uuid not null references public.obras(id) on delete cascade,
  usuario_id  uuid not null references public.usuarios(id),
  funcao      text not null,
  etapas      int[] not null default '{}',
  status      text not null default 'ativo' check (status in ('ativo','removido')),
  entrou_em   timestamptz not null default now(),
  saiu_em     timestamptz,
  unique (obra_id, usuario_id)
);
create index on public.obra_membros (usuario_id);

create table public.convites (
  id             uuid primary key default gen_random_uuid(),
  obra_id        uuid not null references public.obras(id) on delete cascade,
  convidado_id   uuid not null references public.usuarios(id),
  convidado_por  uuid not null references public.usuarios(id),
  funcao         text not null,
  etapas         int[] not null default '{}',
  mensagem       text,
  status         text not null default 'pendente'
                 check (status in ('pendente','aceito','recusado','cancelado','expirado')),
  motivo_recusa  text,
  expira_em      timestamptz not null default now() + interval '7 days',
  respondido_em  timestamptz,
  criado_em      timestamptz not null default now()
);
create unique index convites_um_pendente on public.convites (obra_id, convidado_id) where status = 'pendente';
create index on public.convites (convidado_id);

create table public.liberacoes_edicao (
  id            uuid primary key default gen_random_uuid(),
  obra_id       uuid not null references public.obras(id) on delete cascade,
  usuario_id    uuid references public.usuarios(id),          -- null = todos
  liberado_por  uuid not null references public.usuarios(id),
  motivo        text not null,
  modulos       text[] not null,                               -- 'todos' ou lista
  inicio        timestamptz not null default now(),
  fim           timestamptz not null,
  revogada_em   timestamptz,
  criado_em     timestamptz not null default now(),
  check (fim > inicio)
);

-- ---------------------------------------------------------------------
-- 3. CRONOGRAMA
-- ---------------------------------------------------------------------
create table public.etapas (
  id               uuid primary key default gen_random_uuid(),
  obra_id          uuid not null references public.obras(id) on delete cascade,
  numero           int not null check (numero between 1 and 5),
  nome             text not null,
  profissionais    text,
  previsto_inicio  date,
  previsto_fim     date,
  real_inicio      date,
  real_fim         date,
  percentual       int not null default 0 check (percentual between 0 and 100),
  atualizado_em    timestamptz not null default now(),
  unique (obra_id, numero)
);

create table public.tarefas (
  id              uuid primary key default gen_random_uuid(),
  obra_id         uuid not null references public.obras(id) on delete cascade,
  etapa_id        uuid not null references public.etapas(id) on delete cascade,
  titulo          text not null,
  responsavel_id  uuid references public.usuarios(id),
  status          text not null default 'pendente' check (status in ('pendente','em_andamento','concluida')),
  percentual      int not null default 0 check (percentual between 0 and 100),
  previsto_fim    date,
  depende_de      uuid references public.tarefas(id) on delete set null,
  criado_em       timestamptz not null default now(),
  atualizado_em   timestamptz not null default now()
);
create index on public.tarefas (etapa_id);

-- ---------------------------------------------------------------------
-- 4. ALMOXARIFADO
-- ---------------------------------------------------------------------
create table public.itens (
  id              uuid primary key default gen_random_uuid(),
  gestor_id       uuid not null default auth.uid() references public.usuarios(id),
  nome            text not null,
  tipo            text not null check (tipo in ('consumivel','ferramenta','epi')),
  unidade         text not null default 'un',
  estoque_minimo  numeric(14,3) not null default 0 check (estoque_minimo >= 0),
  custo_medio     numeric(14,4) not null default 0,
  ativo           boolean not null default true,
  criado_em       timestamptz not null default now(),
  atualizado_em   timestamptz not null default now(),
  unique (gestor_id, nome)
);

create table public.plugs (
  id                 uuid primary key default gen_random_uuid(),
  obra_id            uuid not null references public.obras(id) on delete cascade,
  nome               text not null,
  device_id          text not null unique,
  plataforma         text not null default 'tuya' check (plataforma in ('tuya','smartthings')),
  amperagem          int not null default 10 check (amperagem in (10,16,20)),
  online             boolean not null default false,
  ligado             boolean,
  potencia_atual_w   numeric(10,1),
  kwh_total_bruto    numeric(14,4),
  ultima_leitura_em  timestamptz,
  criado_em          timestamptz not null default now(),
  atualizado_em      timestamptz not null default now()
);

create table public.ferramentas (
  id          uuid primary key default gen_random_uuid(),
  gestor_id   uuid not null default auth.uid() references public.usuarios(id),
  item_id     uuid references public.itens(id),
  nome        text not null,
  patrimonio  text not null,
  potencia_w  int,
  estado      text not null default 'disponivel'
              check (estado in ('disponivel','em_uso','manutencao','baixada')),
  obra_id     uuid references public.obras(id) on delete set null,   -- onde está agora
  plug_id     uuid unique references public.plugs(id) on delete set null,
  criado_em   timestamptz not null default now(),
  atualizado_em timestamptz not null default now(),
  unique (gestor_id, patrimonio)
);

create table public.estoque_saldos (
  obra_id        uuid not null references public.obras(id) on delete cascade,
  item_id        uuid not null references public.itens(id),
  quantidade     numeric(14,3) not null default 0,
  atualizado_em  timestamptz not null default now(),
  primary key (obra_id, item_id)
);

create table public.movimentacoes (
  id              uuid primary key default gen_random_uuid(),
  obra_id         uuid not null references public.obras(id) on delete cascade,
  item_id         uuid not null references public.itens(id),
  tipo            text not null check (tipo in (
                    'entrada_compra','entrada_avulsa','saida_uso','devolucao',
                    'transferencia_saida','transferencia_entrada','perda',
                    'ajuste_mais','ajuste_menos','estorno')),
  sinal           smallint not null default 1 check (sinal in (-1,1)),
  quantidade      numeric(14,3) not null check (quantidade > 0),
  custo_unitario  numeric(14,4),
  etapa_id        uuid references public.etapas(id),
  usuario_id      uuid references public.usuarios(id),
  aprovado_por    uuid references public.usuarios(id),
  origem_tipo     text,          -- requisicao | retirada | transferencia | inventario | manual
  origem_id       uuid,
  estorno_de      uuid unique references public.movimentacoes(id),
  motivo          text,
  criado_em       timestamptz not null default now()
);
create index on public.movimentacoes (obra_id, criado_em desc);
create index on public.movimentacoes (item_id);

create table public.retiradas (
  id              uuid primary key default gen_random_uuid(),
  obra_id         uuid not null references public.obras(id) on delete cascade,
  item_id         uuid not null references public.itens(id),
  etapa_id        uuid references public.etapas(id),
  tipo            text not null default 'retirada' check (tipo in ('retirada','devolucao')),
  quantidade      numeric(14,3) not null check (quantidade > 0),
  solicitante_id  uuid not null default auth.uid() references public.usuarios(id),
  status          text not null default 'pendente'
                  check (status in ('pendente','aprovada','recusada','cancelada')),
  observacao      text,
  decidido_por    uuid references public.usuarios(id),
  decidido_em     timestamptz,
  criado_em       timestamptz not null default now()
);

create table public.emprestimos (
  id                  uuid primary key default gen_random_uuid(),
  ferramenta_id       uuid not null references public.ferramentas(id),
  obra_id             uuid not null references public.obras(id) on delete cascade,
  profissional_id     uuid not null references public.usuarios(id),
  entregue_por        uuid references public.usuarios(id),
  saida_em            timestamptz not null default now(),
  devolucao_prevista  date,
  devolvido_em        timestamptz,
  estado_devolucao    text check (estado_devolucao in ('ok','avariada')),
  observacao          text
);
create unique index emprestimo_aberto on public.emprestimos (ferramenta_id) where devolvido_em is null;

-- ---------------------------------------------------------------------
-- 5. COMPRAS
-- ---------------------------------------------------------------------
create table public.fornecedores (
  id         uuid primary key default gen_random_uuid(),
  gestor_id  uuid not null default auth.uid() references public.usuarios(id),
  nome       text not null,
  contato    text,
  documento  text,
  criado_em  timestamptz not null default now()
);

create table public.requisicoes (
  id              uuid primary key default gen_random_uuid(),
  obra_id         uuid not null references public.obras(id) on delete cascade,
  etapa_id        uuid references public.etapas(id),
  solicitante_id  uuid not null default auth.uid() references public.usuarios(id),
  status          text not null default 'solicitado'
                  check (status in ('solicitado','cotando','comprado','entregue','cancelado')),
  urgencia        text not null default 'media' check (urgencia in ('baixa','media','alta')),
  observacao      text,
  criado_em       timestamptz not null default now(),
  atualizado_em   timestamptz not null default now()
);

create table public.requisicao_itens (
  id              uuid primary key default gen_random_uuid(),
  requisicao_id   uuid not null references public.requisicoes(id) on delete cascade,
  obra_id         uuid references public.obras(id) on delete cascade,  -- preenchido automático
  item_id         uuid references public.itens(id),
  descricao       text,
  quantidade      numeric(14,3) not null check (quantidade > 0),
  valor_unitario  numeric(14,4),
  check (item_id is not null or descricao is not null)
);

create table public.cotacoes (
  id              uuid primary key default gen_random_uuid(),
  requisicao_id   uuid not null references public.requisicoes(id) on delete cascade,
  obra_id         uuid references public.obras(id) on delete cascade,  -- preenchido automático
  fornecedor_id   uuid not null references public.fornecedores(id),
  valor_total     numeric(14,2) not null check (valor_total >= 0),
  prazo_dias      int,
  escolhida       boolean not null default false,
  observacao      text,
  criado_em       timestamptz not null default now()
);

-- ---------------------------------------------------------------------
-- 6. ENERGIA
-- ---------------------------------------------------------------------
create table public.leituras_energia (
  id               bigint generated always as identity primary key,
  plug_id          uuid not null references public.plugs(id) on delete cascade,
  obra_id          uuid not null references public.obras(id) on delete cascade,
  ferramenta_id    uuid references public.ferramentas(id) on delete set null,
  profissional_id  uuid references public.usuarios(id),
  etapa_id         uuid references public.etapas(id) on delete set null,
  lido_em          timestamptz not null default now(),
  potencia_w       numeric(10,1),
  tensao_v         numeric(6,1),
  corrente_a       numeric(8,3),
  kwh_incremento   numeric(14,4) not null default 0 check (kwh_incremento >= 0)
);
create index on public.leituras_energia (obra_id, lido_em desc);
create index on public.leituras_energia (plug_id, lido_em desc);

create table public.tarifas (
  id               uuid primary key default gen_random_uuid(),
  obra_id          uuid not null references public.obras(id) on delete cascade,
  distribuidora    text not null,
  valor_kwh        numeric(10,5) not null check (valor_kwh > 0),
  vigencia_inicio  date not null,
  vigencia_fim     date,
  criado_em        timestamptz not null default now()
);

create table public.horarios_obra (
  obra_id     uuid not null references public.obras(id) on delete cascade,
  dia_semana  int not null check (dia_semana between 0 and 6),   -- 0 = domingo
  inicio      time not null,
  fim         time not null,
  primary key (obra_id, dia_semana),
  check (fim > inicio)
);

-- ---------------------------------------------------------------------
-- 7. DIÁRIO, FOTOS, PAGAMENTOS, AUDITORIA
-- ---------------------------------------------------------------------
create table public.diario (
  id           uuid primary key default gen_random_uuid(),
  obra_id      uuid not null references public.obras(id) on delete cascade,
  data         date not null default (now() at time zone 'America/Sao_Paulo')::date,
  clima        text,
  equipe       text,
  texto        text not null,
  ocorrencias  text,
  autor_id     uuid not null default auth.uid() references public.usuarios(id),
  criado_em    timestamptz not null default now()
);

create table public.fotos (
  id         uuid primary key default gen_random_uuid(),
  obra_id    uuid not null references public.obras(id) on delete cascade,
  etapa_id   uuid references public.etapas(id),
  diario_id  uuid references public.diario(id) on delete set null,
  autor_id   uuid not null default auth.uid() references public.usuarios(id),
  caminho    text not null unique,
  legenda    text,
  tirada_em  date not null default (now() at time zone 'America/Sao_Paulo')::date,
  criado_em  timestamptz not null default now()
);

create table public.pagamentos (
  id               uuid primary key default gen_random_uuid(),
  obra_id          uuid not null references public.obras(id) on delete cascade,
  profissional_id  uuid references public.usuarios(id),
  etapa_id         uuid references public.etapas(id),
  tipo             text not null check (tipo in ('empreitada','diaria','outro')),
  referencia       text not null,
  valor            numeric(14,2) not null check (valor > 0),
  pago_em          date not null,
  criado_por       uuid not null default auth.uid() references public.usuarios(id),
  criado_em        timestamptz not null default now()
);

create table public.auditoria (
  id           bigint generated always as identity primary key,
  usuario_id   uuid,
  obra_id      uuid,
  acao         text not null,
  tabela       text not null,
  registro_id  text,
  antes        jsonb,
  depois       jsonb,
  ip           text,
  criado_em    timestamptz not null default now()
);
create index on public.auditoria (obra_id, criado_em desc);

-- =====================================================================
-- FUNÇÕES DE PERMISSÃO
-- =====================================================================
create or replace function public.eh_gestor(p_obra uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from obras where id = p_obra and gestor_id = auth.uid());
$$;

create or replace function public.eh_membro(p_obra uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from obra_membros
                 where obra_id = p_obra and usuario_id = auth.uid() and status = 'ativo');
$$;

create or replace function public.pode_ver(p_obra uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select public.eh_gestor(p_obra) or public.eh_membro(p_obra);
$$;

create or replace function public.tem_liberacao(p_obra uuid, p_modulo text) returns boolean
language sql stable security definer set search_path = public as $$
  select public.pode_ver(p_obra) and exists (
    select 1 from liberacoes_edicao l
    where l.obra_id = p_obra
      and l.revogada_em is null
      and now() between l.inicio and l.fim
      and (l.usuario_id is null or l.usuario_id = auth.uid())
      and (p_modulo = any(l.modulos) or 'todos' = any(l.modulos)));
$$;

create or replace function public.pode_editar(p_obra uuid, p_modulo text) returns boolean
language sql stable security definer set search_path = public as $$
  select case
    when not public.pode_ver(p_obra) then false
    when (select status from obras where id = p_obra) <> 'finalizada' then true
    else public.tem_liberacao(p_obra, p_modulo)
  end;
$$;

create or replace function public.gestor_do_usuario_compartilhado(p_outro uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select p_outro = auth.uid()
  or exists ( -- sou gestor de obra onde o outro é/foi membro ou foi convidado
    select 1 from obras o
    where o.gestor_id = auth.uid()
      and (exists (select 1 from obra_membros m where m.obra_id = o.id and m.usuario_id = p_outro)
        or exists (select 1 from convites c where c.obra_id = o.id and c.convidado_id = p_outro)))
  or exists ( -- sou membro ativo e o outro é o gestor ou outro membro da mesma obra
    select 1 from obra_membros m
    join obras o on o.id = m.obra_id
    where m.usuario_id = auth.uid() and m.status = 'ativo'
      and (o.gestor_id = p_outro
        or exists (select 1 from obra_membros m2 where m2.obra_id = o.id and m2.usuario_id = p_outro)))
  or exists ( -- o outro me convidou
    select 1 from convites c where c.convidado_id = auth.uid() and c.convidado_por = p_outro);
$$;

create or replace function public.meu_perfil() returns text
language sql stable security definer set search_path = public as $$
  select perfil from usuarios where id = auth.uid();
$$;

create or replace function public.dentro_horario(p_obra uuid, p_ts timestamptz default now()) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from horarios_obra h
    where h.obra_id = p_obra
      and h.dia_semana = extract(dow from p_ts at time zone 'America/Sao_Paulo')::int
      and (p_ts at time zone 'America/Sao_Paulo')::time between h.inicio and h.fim);
$$;

-- =====================================================================
-- TRIGGERS GENÉRICOS
-- =====================================================================
create or replace function public.trg_atualizado_em() returns trigger
language plpgsql as $$
begin new.atualizado_em := now(); return new; end $$;

do $$
declare t text;
begin
  foreach t in array array['usuarios','obras','etapas','tarefas','itens','plugs','ferramentas','requisicoes']
  loop
    execute format('create trigger a_atualizado_em before update on public.%I
                    for each row execute function public.trg_atualizado_em()', t);
  end loop;
end $$;

-- Trava de obra finalizada (vale também dentro das funções RPC)
create or replace function public.trg_trava_obra() returns trigger
language plpgsql security definer set search_path = public as $$
declare
  v_row jsonb := case when tg_op = 'DELETE' then to_jsonb(old) else to_jsonb(new) end;
  v_obra uuid := (v_row->>'obra_id')::uuid;
  v_status text;
begin
  if auth.uid() is null or v_obra is null then      -- rotinas do sistema (coletor)
    return case when tg_op = 'DELETE' then old else new end;
  end if;
  select status into v_status from obras where id = v_obra;
  if v_status = 'finalizada' and not public.tem_liberacao(v_obra, tg_argv[0]) then
    raise exception 'Obra finalizada: somente leitura. Peça ao gestor para liberar a edição.'
      using errcode = 'P0001';
  end if;
  return case when tg_op = 'DELETE' then old else new end;
end $$;

-- Preenche obra_id de tabelas filhas de requisição
create or replace function public.trg_obra_da_requisicao() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  select obra_id into new.obra_id from requisicoes where id = new.requisicao_id;
  return new;
end $$;
create trigger a_obra before insert or update on public.requisicao_itens
  for each row execute function public.trg_obra_da_requisicao();
create trigger a_obra before insert or update on public.cotacoes
  for each row execute function public.trg_obra_da_requisicao();

do $$
declare r record;
begin
  for r in select * from (values
      ('etapas','cronograma'),('tarefas','cronograma'),
      ('movimentacoes','almoxarifado'),('retiradas','almoxarifado'),('emprestimos','almoxarifado'),
      ('requisicoes','compras'),('requisicao_itens','compras'),('cotacoes','compras'),
      ('diario','diario'),('fotos','diario'),
      ('pagamentos','financeiro'),
      ('plugs','ferramentas'),('tarifas','ferramentas'),('horarios_obra','ferramentas')) v(tabela, modulo)
  loop
    execute format('create trigger b_trava_obra before insert or update or delete on public.%I
                    for each row execute function public.trg_trava_obra(%L)', r.tabela, r.modulo);
  end loop;
end $$;

-- Auditoria
create or replace function public.trg_auditoria() returns trigger
language plpgsql security definer set search_path = public as $$
declare
  v_novo jsonb := case when tg_op = 'DELETE' then null else to_jsonb(new) end;
  v_velho jsonb := case when tg_op = 'INSERT' then null else to_jsonb(old) end;
  v_ref jsonb := coalesce(v_novo, v_velho);
  v_ip text;
begin
  begin
    v_ip := split_part(nullif(current_setting('request.headers', true), '')::json->>'x-forwarded-for', ',', 1);
  exception when others then v_ip := null;
  end;
  insert into auditoria (usuario_id, obra_id, acao, tabela, registro_id, antes, depois, ip)
  values (auth.uid(),
          case when tg_table_name = 'obras' then (v_ref->>'id')::uuid else (v_ref->>'obra_id')::uuid end,
          lower(tg_op), tg_table_name, v_ref->>'id', v_velho, v_novo, v_ip);
  return null;
end $$;

do $$
declare t text;
begin
  foreach t in array array['obras','obra_membros','convites','liberacoes_edicao','etapas','tarefas',
                           'movimentacoes','retiradas','emprestimos','requisicoes','cotacoes',
                           'pagamentos','plugs','tarifas','diario','fotos']
  loop
    execute format('create trigger z_auditoria after insert or update or delete on public.%I
                    for each row execute function public.trg_auditoria()', t);
  end loop;
end $$;

-- =====================================================================
-- TRIGGERS ESPECÍFICOS
-- =====================================================================

-- Novo usuário do Auth -> perfil em public.usuarios
create or replace function public.trg_novo_usuario() returns trigger
language plpgsql security definer set search_path = public as $$
declare
  v_meta jsonb := coalesce(new.raw_user_meta_data, '{}'::jsonb);
  v_usuario text := lower(trim(coalesce(v_meta->>'usuario', split_part(new.email, '@', 1))));
begin
  insert into public.usuarios (id, usuario, nome_exibicao, perfil)
  values (new.id, v_usuario,
          coalesce(nullif(trim(v_meta->>'nome_exibicao'), ''), v_usuario),
          coalesce(v_meta->>'perfil', 'profissional'));
  return new;
end $$;
create trigger prumora_novo_usuario after insert on auth.users
  for each row execute function public.trg_novo_usuario();

-- Usuário não troca o próprio login nem perfil
create or replace function public.trg_usuario_imutavel() returns trigger
language plpgsql as $$
begin
  if auth.uid() is not null and (new.usuario <> old.usuario or new.perfil <> old.perfil or new.id <> old.id) then
    raise exception 'Nome de usuário e perfil não podem ser alterados.';
  end if;
  return new;
end $$;
create trigger b_usuario_imutavel before update on public.usuarios
  for each row execute function public.trg_usuario_imutavel();

-- Nova obra: só gestor; cria 5 etapas e horário padrão
create or replace function public.trg_obra_nova() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if (select perfil from usuarios where id = new.gestor_id) <> 'gestor' then
    raise exception 'Somente contas de gestor podem criar obras.';
  end if;
  insert into etapas (obra_id, numero, nome, profissionais) values
    (new.id, 1, 'Estrutura e Infraestrutura Base', 'Pedreiro e Eletricista'),
    (new.id, 2, 'Perímetro e Área Externa', 'Pedreiro e Serralheiro'),
    (new.id, 3, 'Forros e Esquadrias', 'Gesseiro e Vidraceiro'),
    (new.id, 4, 'Acabamentos Internos e Hidráulica', 'Pedreiro e Eletricista'),
    (new.id, 5, 'Marcenaria e Automação Inteligente', 'Marceneiro e Automação');
  insert into horarios_obra (obra_id, dia_semana, inicio, fim)
  select new.id, d, '07:00', case when d = 6 then '12:00'::time else '17:00'::time end
  from generate_series(1, 6) d;
  return new;
end $$;
create trigger c_obra_nova after insert on public.obras
  for each row execute function public.trg_obra_nova();

-- Status da obra: finalizar/reabrir só pelas funções próprias
create or replace function public.trg_obra_status() returns trigger
language plpgsql as $$
begin
  if new.gestor_id <> old.gestor_id then
    raise exception 'O gestor da obra não pode ser trocado.';
  end if;
  if new.status is distinct from old.status
     and (old.status = 'finalizada' or new.status = 'finalizada')
     and coalesce(current_setting('prumora.rpc', true), '') <> '1' then
    raise exception 'Use as opções Finalizar ou Reabrir obra.';
  end if;
  if old.status = 'finalizada' and new.status = 'finalizada'
     and coalesce(current_setting('prumora.rpc', true), '') <> '1' then
    raise exception 'Obra finalizada: somente leitura.';
  end if;
  return new;
end $$;
create trigger b_obra_status before update on public.obras
  for each row execute function public.trg_obra_status();

-- Percentual da etapa = média das tarefas
create or replace function public.trg_percentual_etapa() returns trigger
language plpgsql security definer set search_path = public as $$
declare v_etapa uuid := case when tg_op = 'DELETE' then old.etapa_id else new.etapa_id end;
begin
  update etapas e set percentual = coalesce((select round(avg(percentual))::int from tarefas where etapa_id = v_etapa), 0)
  where e.id = v_etapa;
  return null;
end $$;
create trigger c_percentual after insert or update of percentual, etapa_id or delete on public.tarefas
  for each row execute function public.trg_percentual_etapa();

-- Movimentação: sinal, validação, saldo e custo médio
create or replace function public.trg_mov_antes() returns trigger
language plpgsql security definer set search_path = public as $$
declare v_orig movimentacoes; v_item itens;
begin
  select * into v_item from itens where id = new.item_id;
  if v_item.gestor_id <> (select gestor_id from obras where id = new.obra_id) then
    raise exception 'Item não pertence ao almoxarifado deste gestor.';
  end if;
  if v_item.tipo = 'ferramenta' then
    raise exception 'Ferramentas são controladas por empréstimo, não por estoque.';
  end if;
  if new.tipo = 'estorno' then
    select * into v_orig from movimentacoes where id = new.estorno_de;
    if v_orig.id is null then raise exception 'Movimentação original não encontrada.'; end if;
    new.sinal := -v_orig.sinal;
  else
    new.sinal := case when new.tipo in ('entrada_compra','entrada_avulsa','devolucao',
                                        'transferencia_entrada','ajuste_mais') then 1 else -1 end;
  end if;
  if new.usuario_id is null then new.usuario_id := auth.uid(); end if;
  return new;
end $$;
create trigger a_mov_antes before insert on public.movimentacoes
  for each row execute function public.trg_mov_antes();

create or replace function public.trg_mov_depois() returns trigger
language plpgsql security definer set search_path = public as $$
declare v_saldo numeric; v_total numeric; v_item itens;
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

  if new.sinal = 1 and new.tipo in ('entrada_compra','entrada_avulsa') and new.custo_unitario is not null then
    select sum(quantidade) into v_total from estoque_saldos where item_id = new.item_id;
    update itens set custo_medio =
      case when v_total > 0
           then ((custo_medio * greatest(v_total - new.quantidade, 0)) + new.custo_unitario * new.quantidade) / v_total
           else new.custo_unitario end
    where id = new.item_id;
  end if;
  return null;
end $$;
create trigger c_mov_depois after insert on public.movimentacoes
  for each row execute function public.trg_mov_depois();

create or replace function public.trg_bloqueia_alteracao() returns trigger
language plpgsql as $$
begin
  raise exception 'Registro imutável: use estorno para corrigir.';
end $$;
create trigger a_imutavel before update or delete on public.movimentacoes
  for each row execute function public.trg_bloqueia_alteracao();
create trigger a_imutavel before update or delete on public.auditoria
  for each row execute function public.trg_bloqueia_alteracao();

-- =====================================================================
-- RLS (ROW LEVEL SECURITY)
-- =====================================================================
alter table public.usuarios           enable row level security;
alter table public.usuarios_segredos  enable row level security;
alter table public.obras              enable row level security;
alter table public.obra_membros       enable row level security;
alter table public.convites           enable row level security;
alter table public.liberacoes_edicao  enable row level security;
alter table public.etapas             enable row level security;
alter table public.tarefas            enable row level security;
alter table public.itens              enable row level security;
alter table public.plugs              enable row level security;
alter table public.ferramentas        enable row level security;
alter table public.estoque_saldos     enable row level security;
alter table public.movimentacoes      enable row level security;
alter table public.retiradas          enable row level security;
alter table public.emprestimos        enable row level security;
alter table public.fornecedores       enable row level security;
alter table public.requisicoes        enable row level security;
alter table public.requisicao_itens   enable row level security;
alter table public.cotacoes           enable row level security;
alter table public.leituras_energia   enable row level security;
alter table public.tarifas            enable row level security;
alter table public.horarios_obra      enable row level security;
alter table public.diario             enable row level security;
alter table public.fotos              enable row level security;
alter table public.pagamentos         enable row level security;
alter table public.auditoria          enable row level security;

-- usuarios
create policy usuarios_ver on public.usuarios for select to authenticated
  using (public.gestor_do_usuario_compartilhado(id));
create policy usuarios_editar on public.usuarios for update to authenticated
  using (id = auth.uid()) with check (id = auth.uid());

-- obras
create policy obras_ver on public.obras for select to authenticated
  using (public.pode_ver(id)
         or exists (select 1 from convites c where c.obra_id = obras.id
                    and c.convidado_id = auth.uid() and c.status = 'pendente'));
create policy obras_criar on public.obras for insert to authenticated
  with check (gestor_id = auth.uid() and public.meu_perfil() = 'gestor');
create policy obras_editar on public.obras for update to authenticated
  using (gestor_id = auth.uid()) with check (gestor_id = auth.uid());
create policy obras_apagar on public.obras for delete to authenticated
  using (gestor_id = auth.uid() and status = 'planejamento');

-- equipe, convites, liberações (escrita só por funções)
create policy membros_ver on public.obra_membros for select to authenticated
  using (public.pode_ver(obra_id));
create policy convites_ver on public.convites for select to authenticated
  using (convidado_id = auth.uid() or public.eh_gestor(obra_id));
create policy liberacoes_ver on public.liberacoes_edicao for select to authenticated
  using (public.pode_ver(obra_id));

-- cronograma
create policy etapas_ver on public.etapas for select to authenticated
  using (public.pode_ver(obra_id));
create policy etapas_editar on public.etapas for update to authenticated
  using (public.eh_gestor(obra_id)
         or exists (select 1 from obra_membros m where m.obra_id = etapas.obra_id
                    and m.usuario_id = auth.uid() and m.status = 'ativo' and etapas.numero = any(m.etapas)))
  with check (public.pode_ver(obra_id));

create policy tarefas_ver on public.tarefas for select to authenticated
  using (public.pode_ver(obra_id));
create policy tarefas_gestor on public.tarefas for all to authenticated
  using (public.eh_gestor(obra_id)) with check (public.eh_gestor(obra_id));
create policy tarefas_responsavel on public.tarefas for update to authenticated
  using (responsavel_id = auth.uid() and public.eh_membro(obra_id))
  with check (responsavel_id = auth.uid());

-- almoxarifado
create policy itens_ver on public.itens for select to authenticated
  using (gestor_id = auth.uid()
         or exists (select 1 from obras o where o.gestor_id = itens.gestor_id and public.eh_membro(o.id)));
create policy itens_gestor on public.itens for all to authenticated
  using (gestor_id = auth.uid())
  with check (gestor_id = auth.uid() and public.meu_perfil() = 'gestor');

create policy ferramentas_ver on public.ferramentas for select to authenticated
  using (gestor_id = auth.uid() or (obra_id is not null and public.eh_membro(obra_id)));
create policy ferramentas_gestor on public.ferramentas for all to authenticated
  using (gestor_id = auth.uid())
  with check (gestor_id = auth.uid() and public.meu_perfil() = 'gestor');

create policy saldos_ver on public.estoque_saldos for select to authenticated
  using (public.pode_ver(obra_id));
create policy mov_ver on public.movimentacoes for select to authenticated
  using (public.pode_ver(obra_id));

create policy retiradas_ver on public.retiradas for select to authenticated
  using (public.eh_gestor(obra_id) or solicitante_id = auth.uid());
create policy retiradas_criar on public.retiradas for insert to authenticated
  with check (solicitante_id = auth.uid() and status = 'pendente' and public.pode_ver(obra_id));

create policy emprestimos_ver on public.emprestimos for select to authenticated
  using (public.eh_gestor(obra_id) or profissional_id = auth.uid());

-- compras
create policy fornecedores_gestor on public.fornecedores for all to authenticated
  using (gestor_id = auth.uid()) with check (gestor_id = auth.uid());

create policy req_ver on public.requisicoes for select to authenticated
  using (public.eh_gestor(obra_id) or (solicitante_id = auth.uid() and public.pode_ver(obra_id)));
create policy req_criar on public.requisicoes for insert to authenticated
  with check (solicitante_id = auth.uid() and status = 'solicitado' and public.pode_ver(obra_id));

create policy reqitens_ver on public.requisicao_itens for select to authenticated
  using (exists (select 1 from requisicoes r where r.id = requisicao_id
                 and (public.eh_gestor(r.obra_id) or r.solicitante_id = auth.uid())));
create policy reqitens_criar on public.requisicao_itens for insert to authenticated
  with check (exists (select 1 from requisicoes r where r.id = requisicao_id and r.status = 'solicitado'
                      and (public.eh_gestor(r.obra_id) or r.solicitante_id = auth.uid())));
create policy reqitens_editar on public.requisicao_itens for update to authenticated
  using (exists (select 1 from requisicoes r where r.id = requisicao_id and public.eh_gestor(r.obra_id)
                 and r.status in ('solicitado','cotando','comprado')));
create policy reqitens_apagar on public.requisicao_itens for delete to authenticated
  using (exists (select 1 from requisicoes r where r.id = requisicao_id and r.status = 'solicitado'
                 and (public.eh_gestor(r.obra_id) or r.solicitante_id = auth.uid())));

create policy cotacoes_gestor on public.cotacoes for all to authenticated
  using (exists (select 1 from requisicoes r where r.id = requisicao_id and public.eh_gestor(r.obra_id)))
  with check (exists (select 1 from requisicoes r where r.id = requisicao_id and public.eh_gestor(r.obra_id)
                      and r.status in ('solicitado','cotando')));

-- energia
create policy plugs_ver on public.plugs for select to authenticated
  using (public.pode_ver(obra_id));
create policy plugs_gestor on public.plugs for all to authenticated
  using (public.eh_gestor(obra_id)) with check (public.eh_gestor(obra_id));

create policy leituras_ver on public.leituras_energia for select to authenticated
  using (public.eh_gestor(obra_id) or (profissional_id = auth.uid() and public.eh_membro(obra_id)));

create policy tarifas_ver on public.tarifas for select to authenticated
  using (public.pode_ver(obra_id));
create policy tarifas_gestor on public.tarifas for all to authenticated
  using (public.eh_gestor(obra_id)) with check (public.eh_gestor(obra_id));

create policy horarios_ver on public.horarios_obra for select to authenticated
  using (public.pode_ver(obra_id));
create policy horarios_gestor on public.horarios_obra for all to authenticated
  using (public.eh_gestor(obra_id)) with check (public.eh_gestor(obra_id));

-- diário e fotos
create policy diario_ver on public.diario for select to authenticated
  using (public.pode_ver(obra_id));
create policy diario_criar on public.diario for insert to authenticated
  with check (autor_id = auth.uid() and public.pode_ver(obra_id));
create policy diario_editar on public.diario for update to authenticated
  using (autor_id = auth.uid() or public.eh_gestor(obra_id))
  with check (public.pode_ver(obra_id));
create policy diario_apagar on public.diario for delete to authenticated
  using (autor_id = auth.uid() or public.eh_gestor(obra_id));

create policy fotos_ver on public.fotos for select to authenticated
  using (public.pode_ver(obra_id));
create policy fotos_criar on public.fotos for insert to authenticated
  with check (autor_id = auth.uid() and public.pode_ver(obra_id));
create policy fotos_apagar on public.fotos for delete to authenticated
  using (autor_id = auth.uid() or public.eh_gestor(obra_id));

-- financeiro
create policy pag_ver on public.pagamentos for select to authenticated
  using (public.eh_gestor(obra_id) or (profissional_id = auth.uid() and public.pode_ver(obra_id)));
create policy pag_gestor on public.pagamentos for all to authenticated
  using (public.eh_gestor(obra_id)) with check (public.eh_gestor(obra_id));

-- auditoria
create policy auditoria_ver on public.auditoria for select to authenticated
  using (obra_id is not null and public.eh_gestor(obra_id));

-- =====================================================================
-- VISÃO DE ENERGIA (custo por dia com a tarifa vigente)
-- =====================================================================
create or replace view public.vw_energia_diaria with (security_invoker = true) as
select d.obra_id, d.plug_id, d.ferramenta_id, d.etapa_id, d.dia, d.kwh,
       round(d.kwh * coalesce(t.valor_kwh, 0), 2) as custo
from (
  select obra_id, plug_id, ferramenta_id, etapa_id,
         (lido_em at time zone 'America/Sao_Paulo')::date as dia,
         sum(kwh_incremento) as kwh
  from public.leituras_energia
  group by 1, 2, 3, 4, 5
) d
left join lateral (
  select valor_kwh from public.tarifas t
  where t.obra_id = d.obra_id and d.dia >= t.vigencia_inicio
    and (t.vigencia_fim is null or d.dia <= t.vigencia_fim)
  order by t.vigencia_inicio desc limit 1
) t on true;

-- ===== 20261208000002_prumora_funcoes.sql =====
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

-- ===== 20261208000003_prumora_storage.sql =====
-- =====================================================================
-- PRUMORA - Armazenamento de fotos (bucket privado "fotos")
-- Caminho dos arquivos: <obra_id>/<ano-mes>/<arquivo>
-- =====================================================================

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('fotos', 'fotos', false, 10485760, array['image/jpeg','image/png','image/webp','image/heic'])
on conflict (id) do nothing;

create or replace function public.obra_do_caminho(p_nome text) returns uuid
language plpgsql immutable as $$
begin
  return split_part(p_nome, '/', 1)::uuid;
exception when others then
  return null;
end $$;
grant execute on function public.obra_do_caminho(text) to authenticated;

create policy "prumora fotos ver" on storage.objects for select to authenticated
  using (bucket_id = 'fotos' and public.pode_ver(public.obra_do_caminho(name)));

create policy "prumora fotos enviar" on storage.objects for insert to authenticated
  with check (bucket_id = 'fotos' and public.pode_editar(public.obra_do_caminho(name), 'diario'));

create policy "prumora fotos apagar" on storage.objects for delete to authenticated
  using (bucket_id = 'fotos' and (owner = auth.uid() or public.eh_gestor(public.obra_do_caminho(name))));

-- ===== 20261208000004_prumora_notificacoes_realtime.sql =====
-- =====================================================================
-- PRUMORA - Notificações por conta + atualização em tempo real
-- =====================================================================

create table public.notificacoes (
  id          bigint generated always as identity primary key,
  usuario_id  uuid not null references public.usuarios(id) on delete cascade,
  obra_id     uuid references public.obras(id) on delete cascade,
  tipo        text not null,
  texto       text not null,
  link        text,
  lida        boolean not null default false,
  criado_em   timestamptz not null default now()
);
create index on public.notificacoes (usuario_id, lida, criado_em desc);

alter table public.notificacoes enable row level security;
create policy notif_ver on public.notificacoes for select to authenticated using (usuario_id = auth.uid());
create policy notif_marcar on public.notificacoes for update to authenticated
  using (usuario_id = auth.uid()) with check (usuario_id = auth.uid());
create policy notif_apagar on public.notificacoes for delete to authenticated using (usuario_id = auth.uid());

-- Só a coluna "lida" pode ser alterada pelo usuário
create or replace function public.trg_notif_so_lida() returns trigger language plpgsql as $$
begin
  if auth.uid() is not null and (new.texto <> old.texto or new.tipo <> old.tipo or new.usuario_id <> old.usuario_id
     or new.obra_id is distinct from old.obra_id or new.link is distinct from old.link) then
    raise exception 'Só é possível marcar a notificação como lida.';
  end if;
  return new;
end $$;
create trigger a_so_lida before update on public.notificacoes for each row execute function public.trg_notif_so_lida();

create or replace function public.notificar(p_usuario uuid, p_obra uuid, p_tipo text, p_texto text, p_aba text default 'painel')
returns void language sql security definer set search_path = public as $$
  insert into notificacoes (usuario_id, obra_id, tipo, texto, link)
  select p_usuario, p_obra, p_tipo, p_texto,
         case when p_obra is null then '#/inicio' else '#/obra/' || p_obra || '/' || p_aba end
  where p_usuario is not null and p_usuario is distinct from auth.uid();   -- não avisa a própria pessoa
$$;

create or replace function public.nome_de(p uuid) returns text language sql stable security definer set search_path = public as $$
  select coalesce((select nome_exibicao from usuarios where id = p), 'Alguém');
$$;
create or replace function public.obra_nome(p uuid) returns text language sql stable security definer set search_path = public as $$
  select coalesce((select nome from obras where id = p), 'obra');
$$;
create or replace function public.gestor_de(p uuid) returns uuid language sql stable security definer set search_path = public as $$
  select gestor_id from obras where id = p;
$$;

-- Gatilho central: decide quem avisar a partir de cada mudança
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
    if tg_op = 'INSERT' then
      perform notificar(gestor_de(new.obra_id), new.obra_id, 'retirada',
        format('%s pediu %s de material em "%s".', v_quem,
               case new.tipo when 'retirada' then 'retirada' else 'devolução' end, obra_nome(new.obra_id)), 'almoxarifado');
    elsif new.status <> old.status and new.status in ('aprovada','recusada') then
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

do $$
declare t text;
begin
  foreach t in array array['convites','retiradas','requisicoes','emprestimos','liberacoes_edicao','obras','tarefas']
  loop
    execute format('create trigger y_notificacoes after insert or update on public.%I
                    for each row execute function public.trg_notificacoes()', t);
  end loop;
end $$;

-- Limpa notificações lidas com mais de 90 dias (chamado pelo coletor)
create or replace function public.limpar_notificacoes() returns int
language sql security definer set search_path = public as $$
  with x as (delete from notificacoes where lida and criado_em < now() - interval '90 days' returning 1)
  select count(*)::int from x;
$$;

revoke execute on function public.notificar(uuid, uuid, text, text, text) from public, anon, authenticated;
revoke execute on function public.limpar_notificacoes() from public, anon, authenticated;
grant execute on function public.limpar_notificacoes() to service_role;
revoke execute on function public.nome_de(uuid), public.obra_nome(uuid), public.gestor_de(uuid) from public, anon, authenticated;

-- ---------------------------------------------------------------------
-- TEMPO REAL: o site recebe as mudanças na hora (respeitando o RLS)
-- ---------------------------------------------------------------------
do $$
declare t text;
begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    foreach t in array array['notificacoes','plugs','retiradas','requisicoes','emprestimos','diario',
                             'tarefas','etapas','estoque_saldos','obra_membros','convites','obras']
    loop
      if not exists (select 1 from pg_publication_tables
                     where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = t) then
        execute format('alter publication supabase_realtime add table public.%I', t);
      end if;
    end loop;
  end if;
end $$;

-- ===== 20261208000005_prumora_permissoes.sql =====
-- =====================================================================
-- PRUMORA - Libera as tabelas para o site (Data API)
-- Projetos novos do Supabase não dão acesso automático às tabelas criadas
-- por SQL. Aqui o acesso é dado só a usuários logados; o que cada um vê
-- continua limitado pelas regras RLS (cada conta só enxerga o que é dela).
-- Pode rodar mais de uma vez sem problema.
-- =====================================================================

grant usage on schema public to authenticated, service_role;

grant select, insert, update, delete on all tables in schema public to authenticated;
grant all on all tables in schema public to service_role;
grant usage, select on all sequences in schema public to authenticated, service_role;

-- Segredos e auditoria: o site nunca escreve direto
revoke all on public.usuarios_segredos from authenticated;
revoke insert, update, delete on public.auditoria from authenticated;

-- Visitante sem login não acessa nenhuma tabela
revoke all on all tables in schema public from anon;

-- Tabelas criadas no futuro seguem a mesma regra
alter default privileges in schema public grant select, insert, update, delete on tables to authenticated;
alter default privileges in schema public grant all on tables to service_role;
alter default privileges in schema public grant usage, select on sequences to authenticated, service_role;

-- Funções usadas pelas Edge Functions
grant execute on all functions in schema public to service_role;

notify pgrst, 'reload schema';

-- ===== 20261208000006_prumora_v2.sql =====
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

-- ===== CORRIGIR_LOGIN.sql =====
-- =====================================================================
-- PRUMORA - Corrige cadastro e login (cole no SQL Editor e clique Run)
-- 1. Confirma automaticamente as contas do Prumora (o login não usa e-mail)
-- 2. Destrava as contas que já foram criadas e ficaram sem confirmar
-- 3. Cria o perfil das contas que ficaram sem perfil
-- Pode rodar mais de uma vez sem problema.
-- =====================================================================

create or replace function public.trg_autoconfirmar() returns trigger
language plpgsql security definer set search_path = public, auth as $$
begin
  if new.email like '%@usuarios.prumora.app' and new.email_confirmed_at is null then
    new.email_confirmed_at := now();
  end if;
  return new;
end $$;

drop trigger if exists prumora_autoconfirmar on auth.users;
create trigger prumora_autoconfirmar before insert on auth.users
  for each row execute function public.trg_autoconfirmar();

update auth.users set email_confirmed_at = now()
where email like '%@usuarios.prumora.app' and email_confirmed_at is null;

insert into public.usuarios (id, usuario, nome_exibicao, perfil)
select u.id,
       lower(coalesce(u.raw_user_meta_data->>'usuario', split_part(u.email, '@', 1))),
       coalesce(nullif(trim(u.raw_user_meta_data->>'nome_exibicao'), ''), split_part(u.email, '@', 1)),
       coalesce(u.raw_user_meta_data->>'perfil', 'profissional')
from auth.users u
where u.email like '%@usuarios.prumora.app'
  and not exists (select 1 from public.usuarios p where p.id = u.id)
on conflict do nothing;

-- Confira o resultado: cada conta deve aparecer com "confirmada = true" e um perfil
select split_part(u.email, '@', 1) as usuario,
       u.email_confirmed_at is not null as confirmada,
       p.perfil,
       u.created_at as criada_em
from auth.users u
left join public.usuarios p on p.id = u.id
where u.email like '%@usuarios.prumora.app'
order by u.created_at;
