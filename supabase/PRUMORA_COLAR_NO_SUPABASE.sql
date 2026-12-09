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

-- ===== 20261208000007_prumora_v3.sql =====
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

-- ===== 20261208000008_prumora_v4.sql =====
-- =====================================================================
-- PRUMORA v4
--  * Código de barras: EAN do produto ligado ao material, etiqueta do
--    sistema (MAT-/FER-), busca por código; chave da NF-e no recebimento
--  * Proposta obrigatória para autônomo (valor + forma), aceita pelo
--    profissional; funcionário interno com vínculo comprovado entra
--    direto nas obras
--  * Responsável da obra preenche o diário com a presença da equipe
--  * Ganhos do profissional e "a pagar" do gestor, com dados de Pix
--  * Forma de pagamento das compras: à vista, débito, crédito em
--    parcelas, boleto, fiado, crediário, crédito na loja; contas a pagar
-- Rode depois do ATUALIZAR_V3.sql. Pode rodar mais de uma vez.
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1. CÓDIGO DE BARRAS
-- ---------------------------------------------------------------------
alter table public.itens add column if not exists codigos_barras text[] not null default '{}';
create index if not exists itens_codigos_barras on public.itens using gin (codigos_barras);
alter table public.ferramentas add column if not exists codigos_barras text[] not null default '{}';

create or replace function public.trg_codigos_barras() returns trigger language plpgsql as $$
declare c text; v_nome text;
begin
  new.codigos_barras := coalesce((select array_agg(distinct x) from (
      select upper(regexp_replace(trim(b), '\s', '', 'g')) x from unnest(new.codigos_barras) b) s where x <> ''), '{}');
  foreach c in array new.codigos_barras loop
    select nome into v_nome from itens where gestor_id = new.gestor_id and id <> new.id
      and (c = any(codigos_barras) or upper(codigo) = c) limit 1;
    if v_nome is not null then raise exception 'O código % já está ligado ao material "%".', c, v_nome; end if;
  end loop;
  return new;
end $$;
drop trigger if exists a_codigos_barras on public.itens;
create trigger a_codigos_barras before insert or update of codigos_barras on public.itens
  for each row execute function public.trg_codigos_barras();

-- Procura um código lido (etiqueta do sistema ou código do produto)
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
  return r;
end $$;

-- Chave de acesso da NF-e (44 números do código de barras do DANFE)
alter table public.recebimentos add column if not exists nota_chave text;
alter table public.lancamentos add column if not exists nota_chave text;
create index if not exists receb_chave on public.recebimentos (nota_chave);

-- ---------------------------------------------------------------------
-- 2. VÍNCULO: autônomo (proposta) ou interno (comprovado)
-- ---------------------------------------------------------------------
alter table public.obra_membros add column if not exists vinculo text not null default 'autonomo';
alter table public.obra_membros drop constraint if exists obra_membros_vinculo_check;
alter table public.obra_membros add constraint obra_membros_vinculo_check check (vinculo in ('autonomo','interno'));

create table if not exists public.vinculos_internos (
  id             uuid primary key default gen_random_uuid(),
  gestor_id      uuid not null default auth.uid() references public.usuarios(id),
  usuario_id     uuid not null references public.usuarios(id),
  cargo          text,
  matricula      text,
  comprovante    text not null,
  forma          text not null check (forma in ('diaria','semanal','mensal')),
  valor          numeric(14,2) not null check (valor > 0),
  status         text not null default 'pendente' check (status in ('pendente','ativo','recusado','encerrado')),
  criado_em      timestamptz not null default now(),
  respondido_em  timestamptz,
  encerrado_em   timestamptz
);
create unique index if not exists vinculo_unico on public.vinculos_internos (gestor_id, usuario_id) where status in ('pendente','ativo');
alter table public.vinculos_internos enable row level security;
drop policy if exists vinc_ver on public.vinculos_internos;
create policy vinc_ver on public.vinculos_internos for select to authenticated
  using (gestor_id = auth.uid() or usuario_id = auth.uid());

-- Propostas de remuneração (autônomo precisa aceitar)
create table if not exists public.propostas (
  id             uuid primary key default gen_random_uuid(),
  obra_id        uuid not null references public.obras(id) on delete cascade,
  usuario_id     uuid not null references public.usuarios(id),
  convite_id     uuid references public.convites(id) on delete cascade,
  forma          text not null check (forma in ('diaria','semanal','mensal','empreitada')),
  valor          numeric(14,2) not null check (valor > 0),
  etapa_id       uuid references public.etapas(id) on delete set null,
  descricao      text,
  status         text not null default 'pendente' check (status in ('pendente','aceita','recusada','cancelada')),
  motivo         text,
  criado_por     uuid not null default auth.uid() references public.usuarios(id),
  criado_em      timestamptz not null default now(),
  respondida_em  timestamptz
);
create index if not exists propostas_obra on public.propostas (obra_id, usuario_id, criado_em desc);
alter table public.propostas enable row level security;
drop policy if exists prop_ver on public.propostas;
create policy prop_ver on public.propostas for select to authenticated
  using (usuario_id = auth.uid() or public.eh_financeiro(obra_id));

alter table public.remuneracoes add column if not exists descricao text, add column if not exists aceita_em timestamptz,
  add column if not exists origem text not null default 'manual';

-- remuneração: o financeiro vê tudo, o profissional vê a própria; mudança só por função
drop policy if exists remun_fin on public.remuneracoes;
drop policy if exists remun_ver on public.remuneracoes;
create policy remun_ver on public.remuneracoes for select to authenticated
  using (public.eh_financeiro(obra_id) or usuario_id = auth.uid());

-- empreitada: proposta para autônomo; profissional vê as próprias
alter table public.empreitadas drop constraint if exists empreitadas_status_check;
alter table public.empreitadas add constraint empreitadas_status_check
  check (status in ('proposta','aberta','concluida','paga','cancelada','recusada'));
drop policy if exists empr_proprio on public.empreitadas;
create policy empr_proprio on public.empreitadas for select to authenticated using (profissional_id = auth.uid());

create or replace function public.trg_empreitada_proposta() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if tg_op = 'INSERT' and new.status = 'aberta'
     and coalesce((select vinculo from obra_membros where obra_id = new.obra_id and usuario_id = new.profissional_id), 'autonomo') = 'autonomo'
     and coalesce(current_setting('prumora.empreitada_aceita', true), '') <> 'sim' then
    new.status := 'proposta';
  end if;
  if tg_op = 'INSERT' and new.status = 'proposta' then
    perform notificar(new.profissional_id, new.obra_id, 'proposta',
      format('Proposta de empreitada em "%s": %s por R$ %s. Abra para aceitar ou recusar.',
             obra_nome(new.obra_id), coalesce((select nome from etapas where id = new.etapa_id), 'etapa'),
             translate(to_char(new.valor, 'FM999,999,990.00'), ',.', '.,')), 'painel');
  end if;
  return new;
end $$;
drop trigger if exists a_empreitada_proposta on public.empreitadas;
create trigger a_empreitada_proposta before insert on public.empreitadas
  for each row execute function public.trg_empreitada_proposta();

create or replace function public.responder_empreitada(p_id uuid, p_aceitar boolean, p_motivo text default null)
returns void language plpgsql security definer set search_path = public as $$
declare e empreitadas;
begin
  select * into e from empreitadas where id = p_id and profissional_id = auth.uid() for update;
  if e.id is null then raise exception 'Proposta não encontrada.'; end if;
  if e.status <> 'proposta' then raise exception 'Esta proposta já foi respondida.'; end if;
  update empreitadas set status = case when p_aceitar then 'aberta' else 'recusada' end,
         descricao = case when p_aceitar then descricao else concat_ws(' · ', descricao, 'Recusa: ' || nullif(trim(p_motivo), '')) end
  where id = p_id;
  perform notificar(gestor_de(e.obra_id), e.obra_id, 'proposta',
    format('%s %s a empreitada de R$ %s em "%s".', nome_de(auth.uid()), case when p_aceitar then 'aceitou' else 'recusou' end,
           translate(to_char(e.valor, 'FM999,999,990.00'), ',.', '.,'), obra_nome(e.obra_id)), 'financeiro');
end $$;

-- aplica uma proposta aceita
create or replace function public.aplicar_proposta(p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare p propostas;
begin
  select * into p from propostas where id = p_id;
  update propostas set status = 'cancelada' where obra_id = p.obra_id and usuario_id = p.usuario_id and status = 'pendente' and id <> p.id;
  update propostas set status = 'aceita', respondida_em = now() where id = p.id;
  insert into remuneracoes (obra_id, usuario_id, forma, valor, descricao, aceita_em, origem, atualizado_em)
  values (p.obra_id, p.usuario_id, p.forma, case when p.forma = 'empreitada' then 0 else p.valor end, p.descricao, now(), 'proposta', now())
  on conflict (obra_id, usuario_id) do update set forma = excluded.forma, valor = excluded.valor, descricao = excluded.descricao,
    aceita_em = now(), origem = 'proposta', atualizado_em = now();
  if p.forma = 'empreitada' and p.etapa_id is not null then
    perform set_config('prumora.empreitada_aceita', 'sim', true);
    insert into empreitadas (obra_id, etapa_id, profissional_id, descricao, valor, status)
    values (p.obra_id, p.etapa_id, p.usuario_id, p.descricao, p.valor, 'aberta');
    perform set_config('prumora.empreitada_aceita', '', true);
  end if;
end $$;

-- convite: autônomo exige proposta; interno ativo usa "Adicionar funcionário interno"
drop function if exists public.convidar(uuid, text, text, text[], text, text);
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
  if p_papel = 'profissional' and v_prof.perfil <> 'profissional' then
    raise exception '@% é uma conta de gestor. Convide como Financeiro / co-gestor.', v_login;
  end if;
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

create or replace function public.responder_convite(p_convite uuid, p_aceitar boolean, p_motivo text default null)
returns void language plpgsql security definer set search_path = public as $$
declare v convites; v_prop uuid;
begin
  select * into v from convites where id = p_convite and convidado_id = auth.uid() for update;
  if v.id is null then raise exception 'Convite não encontrado.'; end if;
  if v.status <> 'pendente' then raise exception 'Este convite já foi respondido ou cancelado.'; end if;
  if v.expira_em < now() then
    update convites set status = 'expirado' where id = v.id;
    raise exception 'Este convite expirou. Peça um novo ao gestor.';
  end if;
  select id into v_prop from propostas where convite_id = v.id and status = 'pendente' order by criado_em desc limit 1;
  if p_aceitar then
    if (select status from obras where id = v.obra_id) = 'finalizada' then raise exception 'A obra já foi finalizada.'; end if;
    if v.papel = 'profissional' and v_prop is null then
      raise exception 'Este convite está sem proposta de valor. Peça ao gestor para enviar de novo.';
    end if;
    insert into obra_membros (obra_id, usuario_id, funcao, etapas, especialidades, papel, vinculo, status, entrou_em, saiu_em)
    values (v.obra_id, auth.uid(), v.funcao, v.etapas, v.especialidades, v.papel, 'autonomo', 'ativo', now(), null)
    on conflict (obra_id, usuario_id) do update set funcao = excluded.funcao, etapas = excluded.etapas,
      especialidades = excluded.especialidades, papel = excluded.papel, vinculo = 'autonomo', status = 'ativo', entrou_em = now(), saiu_em = null;
    if v_prop is not null then perform aplicar_proposta(v_prop); end if;
    update convites set status = 'aceito', respondido_em = now() where id = v.id;
  else
    update convites set status = 'recusado', respondido_em = now(), motivo_recusa = nullif(trim(p_motivo), '') where id = v.id;
    update propostas set status = 'recusada', respondida_em = now(), motivo = nullif(trim(p_motivo), '') where convite_id = v.id and status = 'pendente';
  end if;
end $$;

-- gestor muda o valor: interno vale na hora, autônomo vira proposta para aceitar
create or replace function public.definir_remuneracao(p_obra uuid, p_usuario uuid, p_forma text, p_valor numeric,
  p_descricao text default null, p_etapa uuid default null) returns text
language plpgsql security definer set search_path = public as $$
declare m obra_membros; v_id uuid;
begin
  if not public.eh_financeiro(p_obra) then raise exception 'Só o gestor ou o financeiro define valores.'; end if;
  select * into m from obra_membros where obra_id = p_obra and usuario_id = p_usuario and status = 'ativo';
  if m.id is null then raise exception 'Esta pessoa não está na equipe.'; end if;
  if p_forma not in ('diaria','semanal','mensal','empreitada') then raise exception 'Forma de pagamento inválida.'; end if;
  if coalesce(p_valor, 0) <= 0 then raise exception 'Informe o valor.'; end if;
  if m.vinculo = 'interno' then
    insert into remuneracoes (obra_id, usuario_id, forma, valor, descricao, aceita_em, origem, atualizado_em)
    values (p_obra, p_usuario, p_forma, p_valor, nullif(trim(p_descricao), ''), now(), 'interno', now())
    on conflict (obra_id, usuario_id) do update set forma = excluded.forma, valor = excluded.valor,
      descricao = excluded.descricao, origem = 'interno', atualizado_em = now();
    return 'aplicada';
  end if;
  if p_forma = 'empreitada' and p_etapa is null then raise exception 'Na empreitada, escolha a etapa combinada.'; end if;
  update propostas set status = 'cancelada' where obra_id = p_obra and usuario_id = p_usuario and status = 'pendente';
  insert into propostas (obra_id, usuario_id, forma, valor, etapa_id, descricao)
  values (p_obra, p_usuario, p_forma, p_valor, p_etapa, nullif(trim(p_descricao), '')) returning id into v_id;
  perform notificar(p_usuario, p_obra, 'proposta',
    format('Nova proposta de valor em "%s": %s de R$ %s. Abra para aceitar ou recusar.', obra_nome(p_obra),
           case p_forma when 'diaria' then 'diária' when 'semanal' then 'semana' when 'mensal' then 'mês' else 'empreitada' end,
           translate(to_char(p_valor, 'FM999,999,990.00'), ',.', '.,')), 'painel');
  return 'proposta';
end $$;

create or replace function public.responder_proposta(p_id uuid, p_aceitar boolean, p_motivo text default null)
returns void language plpgsql security definer set search_path = public as $$
declare p propostas;
begin
  select * into p from propostas where id = p_id and usuario_id = auth.uid() for update;
  if p.id is null then raise exception 'Proposta não encontrada.'; end if;
  if p.status <> 'pendente' then raise exception 'Esta proposta já foi respondida.'; end if;
  if p.convite_id is not null then raise exception 'Responda pelo convite da obra.'; end if;
  if p_aceitar then
    perform aplicar_proposta(p.id);
  else
    update propostas set status = 'recusada', respondida_em = now(), motivo = nullif(trim(p_motivo), '') where id = p.id;
  end if;
  perform notificar(gestor_de(p.obra_id), p.obra_id, 'proposta',
    format('%s %s a proposta de valor em "%s".', nome_de(auth.uid()), case when p_aceitar then 'aceitou' else 'recusou' end,
           obra_nome(p.obra_id)), 'equipe');
end $$;

create or replace function public.cancelar_proposta(p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  update propostas set status = 'cancelada' where id = p_id and status = 'pendente' and public.eh_financeiro(obra_id);
  if not found then raise exception 'Proposta não encontrada.'; end if;
end $$;

-- funcionário interno: o gestor comprova (foto do registro/contrato/crachá) e o funcionário confirma uma vez
create or replace function public.registrar_interno(p_usuario text, p_comprovante text, p_forma text, p_valor numeric,
  p_cargo text default null, p_matricula text default null) returns uuid
language plpgsql security definer set search_path = public as $$
declare v_prof usuarios; v_id uuid; v_login text := lower(trim(leading '@' from trim(p_usuario)));
begin
  if public.meu_perfil() <> 'gestor' then raise exception 'Só gestor cadastra funcionário interno.'; end if;
  select * into v_prof from usuarios where usuario = v_login and ativo;
  if v_prof.id is null then raise exception 'Não existe usuário @%.', v_login; end if;
  if v_prof.perfil <> 'profissional' then raise exception '@% não é uma conta de profissional.', v_login; end if;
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

create or replace function public.responder_vinculo(p_id uuid, p_aceitar boolean) returns void
language plpgsql security definer set search_path = public as $$
declare v vinculos_internos;
begin
  select * into v from vinculos_internos where id = p_id and usuario_id = auth.uid() for update;
  if v.id is null or v.status <> 'pendente' then raise exception 'Vínculo não encontrado ou já respondido.'; end if;
  update vinculos_internos set status = case when p_aceitar then 'ativo' else 'recusado' end, respondido_em = now() where id = p_id;
  perform notificar(v.gestor_id, null, 'vinculo',
    format('%s %s o vínculo de funcionário interno.', nome_de(auth.uid()), case when p_aceitar then 'confirmou' else 'recusou' end), 'painel');
end $$;

create or replace function public.encerrar_vinculo(p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  update vinculos_internos set status = 'encerrado', encerrado_em = now()
  where id = p_id and gestor_id = auth.uid() and status in ('pendente','ativo');
  if not found then raise exception 'Vínculo não encontrado.'; end if;
end $$;

create or replace function public.vincular_interno(p_obra uuid, p_usuario uuid, p_funcao text, p_especialidades text[])
returns void language plpgsql security definer set search_path = public as $$
declare v vinculos_internos;
begin
  if not public.eh_gestor(p_obra) then raise exception 'Só o gestor da obra adiciona funcionários.'; end if;
  if (select status from obras where id = p_obra) = 'finalizada' then raise exception 'Obra finalizada não recebe novos membros.'; end if;
  select * into v from vinculos_internos where gestor_id = auth.uid() and usuario_id = p_usuario and status = 'ativo';
  if v.id is null then raise exception 'Este funcionário não tem vínculo interno confirmado.'; end if;
  if coalesce(array_length(p_especialidades, 1), 0) = 0 then raise exception 'Marque pelo menos uma especialidade.'; end if;
  insert into obra_membros (obra_id, usuario_id, funcao, etapas, especialidades, papel, vinculo, status, entrou_em, saiu_em)
  values (p_obra, p_usuario, coalesce(nullif(trim(p_funcao), ''), v.cargo, array_to_string(p_especialidades, ', ')), '{}',
          p_especialidades, 'profissional', 'interno', 'ativo', now(), null)
  on conflict (obra_id, usuario_id) do update set funcao = excluded.funcao, especialidades = excluded.especialidades,
    papel = 'profissional', vinculo = 'interno', status = 'ativo', entrou_em = now(), saiu_em = null;
  insert into remuneracoes (obra_id, usuario_id, forma, valor, aceita_em, origem, atualizado_em)
  values (p_obra, p_usuario, v.forma, v.valor, now(), 'interno', now())
  on conflict (obra_id, usuario_id) do update set forma = excluded.forma, valor = excluded.valor, origem = 'interno', atualizado_em = now();
  perform notificar(p_usuario, p_obra, 'convite', format('Você foi colocado na obra "%s" como funcionário interno.', obra_nome(p_obra)), 'painel');
end $$;

create or replace function public.meus_internos() returns jsonb
language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', v.id, 'usuario_id', v.usuario_id, 'usuario', u.usuario, 'nome', u.nome_exibicao,
    'cargo', v.cargo, 'matricula', v.matricula, 'forma', v.forma, 'valor', v.valor, 'status', v.status, 'comprovante', v.comprovante,
    'criado_em', v.criado_em) order by u.nome_exibicao), '[]')
  from vinculos_internos v join usuarios u on u.id = v.usuario_id
  where v.gestor_id = auth.uid() and v.status in ('pendente','ativo');
$$;

create or replace function public.meus_vinculos() returns jsonb
language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', v.id, 'gestor', nome_de(v.gestor_id), 'cargo', v.cargo, 'forma', v.forma,
    'valor', v.valor, 'status', v.status, 'criado_em', v.criado_em)), '[]')
  from vinculos_internos v where v.usuario_id = auth.uid() and v.status in ('pendente','ativo');
$$;

-- comprovantes do vínculo (bucket privado "documentos": <gestor_id>/<arquivo>)
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('documentos', 'documentos', false, 10485760, array['image/jpeg','image/png','image/webp','image/heic','application/pdf'])
on conflict (id) do nothing;
drop policy if exists "prumora documentos ver" on storage.objects;
create policy "prumora documentos ver" on storage.objects for select to authenticated
  using (bucket_id = 'documentos' and (split_part(name, '/', 1) = auth.uid()::text
         or exists (select 1 from public.vinculos_internos v where v.comprovante = name and v.usuario_id = auth.uid())));
drop policy if exists "prumora documentos enviar" on storage.objects;
create policy "prumora documentos enviar" on storage.objects for insert to authenticated
  with check (bucket_id = 'documentos' and split_part(name, '/', 1) = auth.uid()::text);

-- ---------------------------------------------------------------------
-- 3. RESPONSÁVEL DA OBRA E DIÁRIO COM PRESENÇA
-- ---------------------------------------------------------------------
alter table public.obras add column if not exists responsavel_id uuid references public.usuarios(id) on delete set null;

create or replace function public.eh_responsavel(p_obra uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from obras o where o.id = p_obra and o.responsavel_id = auth.uid())
     and public.eh_membro(p_obra);
$$;

-- quem preenche o diário: o responsável; sem responsável definido, o gestor
create or replace function public.pode_diario(p_obra uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select public.eh_responsavel(p_obra)
      or (public.eh_gestor(p_obra) and (select responsavel_id from obras where id = p_obra) is null);
$$;

create or replace function public.definir_responsavel(p_obra uuid, p_usuario uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not public.eh_gestor(p_obra) then raise exception 'Só o gestor escolhe o responsável.'; end if;
  if p_usuario is not null and not exists (select 1 from obra_membros where obra_id = p_obra and usuario_id = p_usuario
                                           and status = 'ativo' and papel = 'profissional') then
    raise exception 'O responsável precisa ser um profissional da equipe.';
  end if;
  update obras set responsavel_id = p_usuario where id = p_obra;
  if p_usuario is not null then
    perform notificar(p_usuario, p_obra, 'responsavel',
      format('Você é o responsável da obra "%s": preencha o diário com a presença da equipe.', obra_nome(p_obra)), 'diario');
  end if;
end $$;

alter table public.diario alter column texto set default '';

create table if not exists public.diario_presencas (
  diario_id   uuid not null references public.diario(id) on delete cascade,
  obra_id     uuid not null references public.obras(id) on delete cascade,
  usuario_id  uuid not null references public.usuarios(id),
  situacao    text not null check (situacao in ('presente','faltou','folga')),
  motivo      text check (motivo is null or motivo in ('doente','atestado','sem_aviso','pessoal','dispensado','chuva','outro')),
  observacao  text,
  primary key (diario_id, usuario_id),
  check (situacao <> 'faltou' or motivo is not null)
);
create index if not exists presencas_usuario on public.diario_presencas (usuario_id, obra_id);
alter table public.diario_presencas enable row level security;
drop policy if exists pres_ver on public.diario_presencas;
create policy pres_ver on public.diario_presencas for select to authenticated
  using (usuario_id = auth.uid() or public.eh_gestor(obra_id) or public.eh_financeiro(obra_id) or public.eh_responsavel(obra_id));

drop policy if exists diario_criar on public.diario;
create policy diario_criar on public.diario for insert to authenticated
  with check (autor_id = auth.uid() and public.pode_diario(obra_id));
drop policy if exists diario_editar on public.diario;
create policy diario_editar on public.diario for update to authenticated
  using (public.pode_diario(obra_id) or public.eh_gestor(obra_id)) with check (public.pode_ver(obra_id));

-- salva o dia (um registro por dia): presença, situação e resumo opcional
-- p_presencas: [{"usuario_id": "...", "situacao": "presente|faltou|folga", "motivo": "doente", "observacao": "..."}]
create or replace function public.salvar_diario(p_obra uuid, p_data date, p_presencas jsonb,
  p_clima text default null, p_texto text default null, p_situacao text default 'normal', p_impedimento text default null,
  p_etapa_parada uuid default null, p_remanejado_para uuid default null) returns uuid
language plpgsql security definer set search_path = public as $$
declare v_id uuid; x record; v_faltas text := ''; v_n int := 0;
begin
  if not (public.pode_diario(p_obra) or (public.eh_gestor(p_obra) and exists (select 1 from diario where obra_id = p_obra and data = p_data))) then
    raise exception 'Quem preenche o diário é o responsável da obra.';
  end if;
  if p_data is null or p_data > (now() at time zone 'America/Sao_Paulo')::date then raise exception 'Data inválida.'; end if;
  if coalesce(p_situacao, 'normal') not in ('normal','parada','remanejada') then raise exception 'Situação inválida.'; end if;
  if p_situacao <> 'normal' and p_impedimento is null then raise exception 'Informe o motivo (chuva, falta de material...).'; end if;
  select id into v_id from diario where obra_id = p_obra and data = p_data order by criado_em limit 1;
  if v_id is null then
    insert into diario (obra_id, data, clima, texto, autor_id, situacao, impedimento, etapa_parada, remanejado_para)
    values (p_obra, p_data, nullif(p_clima, ''), coalesce(trim(p_texto), ''), auth.uid(), coalesce(p_situacao, 'normal'),
            nullif(p_impedimento, ''), p_etapa_parada, p_remanejado_para)
    returning id into v_id;
  else
    update diario set clima = nullif(p_clima, ''), texto = coalesce(trim(p_texto), ''), situacao = coalesce(p_situacao, 'normal'),
           impedimento = nullif(p_impedimento, ''), etapa_parada = p_etapa_parada, remanejado_para = p_remanejado_para
    where id = v_id;
  end if;
  delete from diario_presencas where diario_id = v_id;
  for x in select (e->>'usuario_id')::uuid u, e->>'situacao' s, nullif(e->>'motivo', '') m, nullif(trim(e->>'observacao'), '') o
           from jsonb_array_elements(coalesce(p_presencas, '[]')) e loop
    if not exists (select 1 from obra_membros where obra_id = p_obra and usuario_id = x.u) then
      raise exception 'Pessoa fora da equipe na lista de presença.';
    end if;
    if x.s = 'faltou' and x.m is null then raise exception 'Informe o motivo da falta de %.', nome_de(x.u); end if;
    insert into diario_presencas (diario_id, obra_id, usuario_id, situacao, motivo, observacao)
    values (v_id, p_obra, x.u, x.s, case when x.s = 'faltou' then x.m end, x.o);
    if x.s = 'faltou' then v_n := v_n + 1; v_faltas := v_faltas || case when v_n > 1 then ', ' else '' end || nome_de(x.u); end if;
  end loop;
  update diario set equipe = (select string_agg(nome_de(usuario_id), ', ') from diario_presencas where diario_id = v_id and situacao = 'presente')
  where id = v_id;
  if v_n > 0 then
    perform notificar(gestor_de(p_obra), p_obra, 'falta',
      format('Faltas em "%s" (%s): %s.', obra_nome(p_obra), to_char(p_data, 'DD/MM'), v_faltas), 'diario');
  end if;
  return v_id;
end $$;

-- ---------------------------------------------------------------------
-- 4. APURAÇÃO DE MÃO DE OBRA (presença + registros), GANHOS E A PAGAR
-- ---------------------------------------------------------------------
-- dias trabalhados: presença no diário ou registro de trabalho fora de empreitada,
-- tirando os dias em que só trabalhou em etapa de empreitada
create or replace function public.dias_trabalhados(p_obra uuid, p_usuario uuid) returns setof date
language sql stable security definer set search_path = public as $$
  with ap as (
    select a.data, exists (select 1 from empreitadas em where em.profissional_id = p_usuario and em.status in ('aberta','concluida','paga')
                           and (em.etapa_id = e.id or em.etapa_id = e.parent_id)) emp
    from apontamentos a join tarefas t on t.id = a.tarefa_id join etapas e on e.id = t.etapa_id
    where a.obra_id = p_obra and a.profissional_id = p_usuario)
  (select d.data from diario_presencas p join diario d on d.id = p.diario_id
     where p.obra_id = p_obra and p.usuario_id = p_usuario and p.situacao = 'presente'
   union
   select data from ap where not emp)
  except
  (select data from ap where emp except select data from ap where not emp);
$$;

create or replace function public.calc_mao_obra(p_obra uuid, p_usuario uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare r remuneracoes; v_gestor uuid := gestor_de(p_obra); v_dias int; v_sem int; v_mes int; v_apurado numeric := 0;
        v_emp numeric; v_emp_ganho numeric; v_pago numeric; v_faltas int; v_todos jsonb; v_per text;
begin
  select * into r from remuneracoes where obra_id = p_obra and usuario_id = p_usuario;
  -- dias em todas as obras do mesmo gestor (para dividir semana/mês entre elas)
  select coalesce(jsonb_agg(jsonb_build_object('o', o.id, 'd', d)), '[]') into v_todos
    from obras o cross join lateral public.dias_trabalhados(o.id, p_usuario) d
    where o.gestor_id = v_gestor and exists (select 1 from obra_membros m where m.obra_id = o.id and m.usuario_id = p_usuario);
  select count(*), count(distinct date_trunc('week', (x->>'d')::date)), count(distinct date_trunc('month', (x->>'d')::date))
    into v_dias, v_sem, v_mes from jsonb_array_elements(v_todos) x where (x->>'o')::uuid = p_obra;
  if r.forma = 'diaria' then
    v_apurado := v_dias * r.valor;
  elsif r.forma in ('semanal','mensal') then
    v_per := case r.forma when 'semanal' then 'week' else 'month' end;
    select coalesce(sum(r.valor * a.n::numeric / t.n), 0) into v_apurado
    from (select date_trunc(v_per, (x->>'d')::date) p, count(*) n from jsonb_array_elements(v_todos) x
          where (x->>'o')::uuid = p_obra group by 1) a
    join (select date_trunc(v_per, (x->>'d')::date) p, count(*) n from jsonb_array_elements(v_todos) x group by 1) t on t.p = a.p;
  end if;
  select coalesce(sum(e.valor), 0),
         coalesce(sum(case when e.status in ('concluida','paga') then e.valor
                           when e.status = 'aberta' then round(e.valor * coalesce(et.percentual, 0) / 100.0, 2) else 0 end), 0)
    into v_emp, v_emp_ganho
    from empreitadas e left join etapas et on et.id = e.etapa_id
    where e.obra_id = p_obra and e.profissional_id = p_usuario and e.status in ('aberta','concluida','paga');
  select coalesce(sum(valor), 0) into v_pago from pagamentos where obra_id = p_obra and profissional_id = p_usuario;
  select count(*) into v_faltas from diario_presencas where obra_id = p_obra and usuario_id = p_usuario and situacao = 'faltou';
  return jsonb_build_object('forma', r.forma, 'valor', coalesce(r.valor, 0), 'descricao', r.descricao,
    'dias', v_dias, 'semanas', v_sem, 'meses', v_mes, 'faltas', v_faltas,
    'apurado', round(v_apurado, 2), 'empreitadas', v_emp, 'empreitadas_ganho', v_emp_ganho,
    'devido', round(v_apurado + v_emp_ganho, 2), 'pago', v_pago, 'saldo', round(v_apurado + v_emp_ganho - v_pago, 2));
end $$;

create or replace function public.apurar_mao_obra(p_obra uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
begin
  if not public.eh_financeiro(p_obra) then raise exception 'Só o gestor ou o financeiro vê a mão de obra.'; end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object('usuario_id', m.usuario_id, 'nome', u.nome_exibicao, 'usuario', u.usuario,
             'funcao', m.funcao, 'vinculo', m.vinculo) || public.calc_mao_obra(p_obra, m.usuario_id) order by u.nome_exibicao)
    from obra_membros m join usuarios u on u.id = m.usuario_id
    where m.obra_id = p_obra and m.papel = 'profissional'), '[]');
end $$;

-- dados para receber pagamento (o próprio profissional preenche)
create table if not exists public.dados_pagamento (
  usuario_id     uuid primary key default auth.uid() references public.usuarios(id) on delete cascade,
  preferencia    text not null default 'pix' check (preferencia in ('pix','dinheiro','transferencia')),
  pix_tipo       text check (pix_tipo is null or pix_tipo in ('cpf','cnpj','telefone','email','aleatoria')),
  pix_chave      text,
  titular        text,
  banco          text,
  agencia        text,
  conta          text,
  observacao     text,
  atualizado_em  timestamptz not null default now(),
  check (preferencia <> 'pix' or coalesce(trim(pix_chave), '') <> '')
);
alter table public.dados_pagamento enable row level security;
drop policy if exists dpag_proprio on public.dados_pagamento;
create policy dpag_proprio on public.dados_pagamento for all to authenticated
  using (usuario_id = auth.uid()) with check (usuario_id = auth.uid());
drop policy if exists dpag_gestor on public.dados_pagamento;
create policy dpag_gestor on public.dados_pagamento for select to authenticated
  using (exists (select 1 from obra_membros m where m.usuario_id = dados_pagamento.usuario_id and public.eh_financeiro(m.obra_id))
         or exists (select 1 from vinculos_internos v where v.usuario_id = dados_pagamento.usuario_id and v.gestor_id = auth.uid() and v.status = 'ativo'));

-- painel do profissional: quanto ganhou e quanto tem a receber
create or replace function public.meus_ganhos() returns jsonb
language plpgsql security definer set search_path = public as $$
begin
  return jsonb_build_object(
    'obras', coalesce((
      select jsonb_agg(jsonb_build_object('obra_id', o.id, 'obra', o.nome, 'status', o.status, 'vinculo', m.vinculo)
               || public.calc_mao_obra(o.id, auth.uid()) order by o.nome)
      from obra_membros m join obras o on o.id = m.obra_id
      where m.usuario_id = auth.uid() and m.papel = 'profissional'), '[]'),
    'propostas', coalesce((
      select jsonb_agg(jsonb_build_object('id', p.id, 'tipo', 'valor', 'obra_id', p.obra_id, 'obra', obra_nome(p.obra_id),
               'forma', p.forma, 'valor', p.valor, 'descricao', p.descricao, 'etapa', (select nome from etapas where id = p.etapa_id),
               'criado_em', p.criado_em) order by p.criado_em desc)
      from propostas p where p.usuario_id = auth.uid() and p.status = 'pendente' and p.convite_id is null), '[]')
      || coalesce((
      select jsonb_agg(jsonb_build_object('id', e.id, 'tipo', 'empreitada', 'obra_id', e.obra_id, 'obra', obra_nome(e.obra_id),
               'forma', 'empreitada', 'valor', e.valor, 'descricao', e.descricao, 'etapa', (select nome from etapas where id = e.etapa_id),
               'criado_em', e.criado_em) order by e.criado_em desc)
      from empreitadas e where e.profissional_id = auth.uid() and e.status = 'proposta'), '[]'),
    'pagamentos', coalesce((
      select jsonb_agg(jsonb_build_object('obra', obra_nome(p.obra_id), 'valor', p.valor, 'pago_em', p.pago_em,
               'tipo', p.tipo, 'referencia', p.referencia) order by p.pago_em desc)
      from (select * from pagamentos where profissional_id = auth.uid() order by pago_em desc limit 20) p), '[]'),
    'dados', (select to_jsonb(d) from dados_pagamento d where d.usuario_id = auth.uid()));
end $$;

-- painel do gestor/financeiro: quanto deve pagar a cada um e como pagar
create or replace function public.a_pagar() returns jsonb
language plpgsql security definer set search_path = public as $$
begin
  return coalesce((
    select jsonb_agg(jsonb_build_object('obra_id', o.id, 'obra', o.nome, 'usuario_id', u.id, 'nome', u.nome_exibicao,
             'usuario', u.usuario, 'vinculo', m.vinculo,
             'pagamento', (select to_jsonb(d) from dados_pagamento d where d.usuario_id = u.id))
             || public.calc_mao_obra(o.id, u.id) order by u.nome_exibicao, o.nome)
    from obra_membros m join obras o on o.id = m.obra_id join usuarios u on u.id = m.usuario_id
    where m.papel = 'profissional' and public.eh_financeiro(o.id)), '[]');
end $$;

-- ---------------------------------------------------------------------
-- 5. FORMA DE PAGAMENTO DAS COMPRAS, PARCELAS E CRÉDITO NA LOJA
-- ---------------------------------------------------------------------
alter table public.requisicoes
  add column if not exists pagamento_forma      text,
  add column if not exists parcelas             int not null default 1,
  add column if not exists juros                boolean not null default false,
  add column if not exists valor_juros          numeric(14,2) not null default 0,
  add column if not exists primeiro_vencimento  date,
  add column if not exists credito_usado        numeric(14,2) not null default 0,
  add column if not exists pagamento_obs        text;
alter table public.requisicoes drop constraint if exists requisicoes_pagamento_forma_check;
alter table public.requisicoes add constraint requisicoes_pagamento_forma_check check (pagamento_forma is null or pagamento_forma in
  ('dinheiro','pix','debito','transferencia','credito','boleto','fiado','crediario','credito_loja'));

create table if not exists public.parcelas_compra (
  id             uuid primary key default gen_random_uuid(),
  requisicao_id  uuid not null references public.requisicoes(id) on delete cascade,
  obra_id        uuid not null references public.obras(id) on delete cascade,
  numero         int not null,
  total          int not null,
  valor          numeric(14,2) not null check (valor > 0),
  vencimento     date,
  pago_em        date,
  criado_em      timestamptz not null default now()
);
create index if not exists parcelas_venc on public.parcelas_compra (obra_id, pago_em, vencimento);
alter table public.parcelas_compra enable row level security;
drop policy if exists parc_ver on public.parcelas_compra;
create policy parc_ver on public.parcelas_compra for select to authenticated using (public.eh_financeiro(obra_id));
drop policy if exists parc_pagar on public.parcelas_compra;
create policy parc_pagar on public.parcelas_compra for update to authenticated
  using (public.eh_financeiro(obra_id)) with check (public.eh_financeiro(obra_id));

create table if not exists public.creditos_fornecedor (
  id             uuid primary key default gen_random_uuid(),
  gestor_id      uuid not null references public.usuarios(id),
  fornecedor_id  uuid not null references public.fornecedores(id) on delete cascade,
  valor          numeric(14,2) not null check (valor <> 0),
  tipo           text not null check (tipo in ('devolucao','uso','ajuste')),
  descricao      text,
  requisicao_id  uuid references public.requisicoes(id) on delete set null,
  obra_id        uuid references public.obras(id) on delete set null,
  criado_por     uuid default auth.uid() references public.usuarios(id),
  criado_em      timestamptz not null default now()
);
create index if not exists creditos_forn on public.creditos_fornecedor (fornecedor_id);
alter table public.creditos_fornecedor enable row level security;
drop policy if exists cred_ver on public.creditos_fornecedor;
create policy cred_ver on public.creditos_fornecedor for select to authenticated
  using (gestor_id = auth.uid() or exists (select 1 from obras o where o.gestor_id = creditos_fornecedor.gestor_id and public.eh_financeiro(o.id)));

create or replace function public.saldo_credito(p_fornecedor uuid) returns numeric
language sql stable security definer set search_path = public as $$
  select coalesce(sum(valor), 0) from creditos_fornecedor where fornecedor_id = p_fornecedor;
$$;

create or replace function public.ajustar_credito(p_fornecedor uuid, p_valor numeric, p_descricao text) returns void
language plpgsql security definer set search_path = public as $$
declare v_gestor uuid;
begin
  select gestor_id into v_gestor from fornecedores where id = p_fornecedor;
  if v_gestor is null or v_gestor <> auth.uid() then raise exception 'Só o gestor ajusta o crédito na loja.'; end if;
  if coalesce(p_valor, 0) = 0 then raise exception 'Informe o valor.'; end if;
  if public.saldo_credito(p_fornecedor) + p_valor < 0 then raise exception 'O crédito na loja não pode ficar negativo.'; end if;
  insert into creditos_fornecedor (gestor_id, fornecedor_id, valor, tipo, descricao)
  values (v_gestor, p_fornecedor, p_valor, 'ajuste', coalesce(nullif(trim(p_descricao), ''), 'Ajuste manual'));
end $$;

-- grava a forma de pagamento e gera as parcelas (contas a pagar)
-- p_pag: {"forma":"credito","parcelas":3,"juros":true,"valor_juros":12.5,"primeiro_vencimento":"2026-12-20","credito_usado":0,"obs":""}
create or replace function public.aplicar_pagamento_compra(p_id uuid, p_pag jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare r requisicoes; v_forma text := p_pag->>'forma'; v_n int := coalesce(nullif(p_pag->>'parcelas', '')::int, 1);
        v_juros boolean := coalesce((p_pag->>'juros')::boolean, false); v_vj numeric := coalesce(nullif(p_pag->>'valor_juros', '')::numeric, 0);
        v_venc date := nullif(p_pag->>'primeiro_vencimento', '')::date; v_cred numeric := coalesce(nullif(p_pag->>'credito_usado', '')::numeric, 0);
        v_base numeric; v_resto numeric; v_parc numeric; v_saldo numeric; i int; v_gestor uuid;
        v_hoje date := (now() at time zone 'America/Sao_Paulo')::date;
begin
  select * into r from requisicoes where id = p_id for update;
  if v_forma is null or v_forma not in ('dinheiro','pix','debito','transferencia','credito','boleto','fiado','crediario','credito_loja') then
    raise exception 'Informe a forma de pagamento da compra.';
  end if;
  if exists (select 1 from parcelas_compra pc where pc.requisicao_id = p_id and pc.pago_em is not null)
     and r.pagamento_forma in ('credito','boleto','fiado','crediario') then
    raise exception 'Já tem parcela paga desta compra; a forma de pagamento não pode mais mudar.';
  end if;
  if v_forma not in ('credito','boleto','crediario') then v_n := 1; end if;
  if v_n < 1 or v_n > 48 then raise exception 'Número de parcelas inválido (1 a 48).'; end if;
  if not v_juros then v_vj := 0; end if;
  if v_vj < 0 or v_cred < 0 then raise exception 'Valores inválidos.'; end if;
  if v_juros and v_vj = 0 then raise exception 'Informe quanto foi de juros (em R$).'; end if;
  if (v_forma in ('fiado','crediario','credito_loja') or v_cred > 0) and r.fornecedor_id is null then
    raise exception 'Para fiado, crediário ou crédito na loja, escolha o fornecedor da compra.';
  end if;
  v_base := coalesce((select valor_nota from recebimentos where requisicao_id = p_id), r.valor_aprovado, 0) + v_vj;
  if v_forma = 'credito_loja' then v_cred := v_base; end if;
  v_gestor := gestor_de(r.obra_id);

  delete from parcelas_compra where requisicao_id = p_id;
  delete from creditos_fornecedor where requisicao_id = p_id and tipo = 'uso';
  if v_cred > 0 then
    v_saldo := public.saldo_credito(r.fornecedor_id);
    if v_cred > v_saldo then raise exception 'Crédito na loja insuficiente (saldo R$ %).', translate(to_char(v_saldo, 'FM999,999,990.00'), ',.', '.,'); end if;
    if v_cred > v_base and v_base > 0 then raise exception 'O crédito usado é maior que o valor da compra.'; end if;
    insert into creditos_fornecedor (gestor_id, fornecedor_id, valor, tipo, descricao, requisicao_id, obra_id)
    values (v_gestor, r.fornecedor_id, -v_cred, 'uso', 'Usado na compra de "' || obra_nome(r.obra_id) || '"', p_id, r.obra_id);
  end if;

  update requisicoes set pagamento_forma = v_forma, parcelas = v_n, juros = v_juros, valor_juros = v_vj,
         primeiro_vencimento = v_venc, credito_usado = v_cred, pagamento_obs = nullif(trim(p_pag->>'obs'), '')
  where id = p_id;

  v_resto := v_base - v_cred;
  if v_resto <= 0 then return; end if;
  for i in 1..v_n loop
    v_parc := case when i < v_n then round(v_resto / v_n, 2) else v_resto - round(v_resto / v_n, 2) * (v_n - 1) end;
    insert into parcelas_compra (requisicao_id, obra_id, numero, total, valor, vencimento, pago_em)
    values (p_id, r.obra_id, i, v_n, v_parc,
            case when v_forma in ('dinheiro','pix','debito','transferencia') then v_hoje
                 when v_forma = 'fiado' then v_venc
                 else (coalesce(v_venc, v_hoje + 30) + make_interval(months => i - 1))::date end,
            case when v_forma in ('dinheiro','pix','debito','transferencia') then v_hoje end);
  end loop;
end $$;

create or replace function public.definir_pagamento_compra(p_id uuid, p_pagamento jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare r requisicoes;
begin
  select * into r from requisicoes where id = p_id;
  if r.id is null or not public.eh_financeiro(r.obra_id) then raise exception 'Requisição não encontrada.'; end if;
  if r.status not in ('aprovado','comprado','entregue') then raise exception 'Só compras aprovadas têm forma de pagamento.'; end if;
  perform public.aplicar_pagamento_compra(p_id, p_pagamento);
end $$;

-- aprovação agora exige a forma de pagamento
drop function if exists public.aprovar_requisicao(uuid, text, jsonb, uuid, uuid, date, uuid);
create or replace function public.aprovar_requisicao(
  p_id uuid, p_modalidade text, p_itens jsonb,
  p_comprador uuid default null, p_fornecedor uuid default null,
  p_previsao date default null, p_cotacao uuid default null, p_pagamento jsonb default null)
returns void language plpgsql security definer set search_path = public as $$
declare r requisicoes; x record; v_total numeric := 0; v_frete numeric := 0;
begin
  select * into r from requisicoes where id = p_id for update;
  if r.id is null or not public.eh_gestor(r.obra_id) then raise exception 'Requisição não encontrada.'; end if;
  if r.status not in ('solicitado','cotando') then raise exception 'Esta requisição já foi aprovada ou encerrada.'; end if;
  if p_modalidade not in ('fornecedor','profissional') then raise exception 'Escolha como será a compra.'; end if;
  if p_pagamento is null or coalesce(p_pagamento->>'forma', '') = '' then raise exception 'Informe a forma de pagamento da compra.'; end if;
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
  perform public.aplicar_pagamento_compra(p_id, p_pagamento);
  if p_modalidade = 'profissional' then
    perform notificar(p_comprador, r.obra_id, 'compra_autorizada',
      format('Compra autorizada para você em "%s"%s. Pagamento: %s. Depois de comprar, registre o recebimento com a nota fiscal.',
             obra_nome(r.obra_id), case when v_total > 0 then ' (até R$ ' || translate(to_char(v_total, 'FM999,999,990.00'), ',.', '.,') || ')' else '' end,
             case p_pagamento->>'forma' when 'dinheiro' then 'dinheiro' when 'pix' then 'Pix' when 'debito' then 'débito'
               when 'transferencia' then 'transferência' when 'credito' then 'crédito' when 'boleto' then 'boleto'
               when 'fiado' then 'fiado' when 'crediario' then 'crediário' else 'crédito na loja' end),
      'compras');
  end if;
end $$;

-- recebimento com chave da NF-e; recalcula as parcelas pelo valor da nota
drop function if exists public.receber_requisicao(uuid, text, jsonb, text, numeric, text);
create or replace function public.receber_requisicao(
  p_id uuid, p_nota_foto text, p_itens jsonb,
  p_nota_numero text default null, p_valor_nota numeric default null, p_obs text default null, p_nota_chave text default null)
returns uuid language plpgsql security definer set search_path = public as $$
declare r requisicoes; l record; v_rec uuid; v_base numeric; v_fator numeric := null; v_qtd_total numeric; v_custo numeric;
        v_gestor uuid; v_item uuid; v_chave text := nullif(regexp_replace(coalesce(p_nota_chave, ''), '\D', '', 'g'), '');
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
  if v_chave is not null and length(v_chave) <> 44 then raise exception 'A chave da nota fiscal tem 44 números. Leia o código de barras de novo.'; end if;
  if v_chave is not null and coalesce(trim(p_nota_numero), '') = '' then p_nota_numero := ltrim(substr(v_chave, 26, 9), '0'); end if;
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

  insert into recebimentos (requisicao_id, obra_id, recebido_por, nota_numero, nota_foto, valor_nota, observacao, nota_chave)
  values (p_id, r.obra_id, auth.uid(), nullif(trim(p_nota_numero), ''), p_nota_foto, p_valor_nota, nullif(trim(p_obs), ''), v_chave)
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
  -- valor da nota diferente do aprovado: refaz as parcelas que ainda não foram pagas
  if p_valor_nota > 0 and r.pagamento_forma is not null
     and not exists (select 1 from parcelas_compra where requisicao_id = p_id and pago_em is not null and r.pagamento_forma in ('credito','boleto','fiado','crediario')) then
    begin
      perform public.aplicar_pagamento_compra(p_id, jsonb_build_object('forma', r.pagamento_forma, 'parcelas', r.parcelas, 'juros', r.juros,
        'valor_juros', r.valor_juros, 'primeiro_vencimento', r.primeiro_vencimento,
        'credito_usado', case when r.pagamento_forma = 'credito_loja' then null else r.credito_usado end, 'obs', r.pagamento_obs));
    exception when others then null;  -- ex.: crédito na loja insuficiente para a diferença; mantém as parcelas antigas
    end;
  end if;
  perform notificar(v_gestor, r.obra_id, 'recebimento',
    format('%s recebeu o material da requisição em "%s" (NF %s).', nome_de(auth.uid()), obra_nome(r.obra_id),
           coalesce(nullif(trim(p_nota_numero), ''), 's/n')), 'compras');
  return v_rec;
end $$;

-- devolução: escolhe se a loja devolveu em dinheiro, deixou crédito ou nada
drop function if exists public.devolver_compra(uuid, jsonb, text, text);
create or replace function public.devolver_compra(p_id uuid, p_itens jsonb, p_motivo text, p_acao text, p_reembolso text default 'dinheiro')
returns uuid language plpgsql security definer set search_path = public as $$
declare r requisicoes; x record; l requisicao_itens; v_nova uuid; v_total numeric := 0; v_valor numeric := 0; v_custo numeric;
begin
  select * into r from requisicoes where id = p_id for update;
  if r.id is null or not public.eh_gestor(r.obra_id) then raise exception 'Requisição não encontrada.'; end if;
  if r.status <> 'entregue' then raise exception 'Só compras já recebidas podem ser devolvidas.'; end if;
  if p_acao not in ('refazer','cancelar') then raise exception 'Escolha refazer ou cancelar.'; end if;
  if coalesce(p_reembolso, 'dinheiro') not in ('dinheiro','credito_loja','nenhum') then raise exception 'Escolha como a loja devolveu o valor.'; end if;
  if p_reembolso = 'credito_loja' and r.fornecedor_id is null then raise exception 'Crédito na loja precisa do fornecedor da compra.'; end if;
  if coalesce(trim(p_motivo), '') = '' then raise exception 'Informe o motivo da devolução.'; end if;
  if p_acao = 'refazer' then
    insert into requisicoes (obra_id, etapa_id, solicitante_id, urgencia, observacao, origem_requisicao, fornecedor_id)
    values (r.obra_id, r.etapa_id, r.solicitante_id, r.urgencia, 'Refazer compra devolvida: ' || trim(p_motivo), r.id, r.fornecedor_id)
    returning id into v_nova;
  end if;
  for x in select (e->>'id')::uuid id, (e->>'quantidade')::numeric q from jsonb_array_elements(p_itens) e loop
    continue when coalesce(x.q, 0) <= 0;
    select * into l from requisicao_itens where id = x.id and requisicao_id = p_id;
    if l.id is null then raise exception 'Linha inválida.'; end if;
    if x.q > l.quantidade_recebida then raise exception 'Devolução maior que o recebido.'; end if;
    v_custo := (select custo_unitario from movimentacoes where origem_id = r.id and item_id = l.item_id and tipo = 'entrada_compra' limit 1);
    insert into movimentacoes (obra_id, item_id, tipo, quantidade, custo_unitario, usuario_id, aprovado_por, origem_tipo, origem_id, motivo, fornecedor_id)
    values (r.obra_id, l.item_id, 'devolucao_compra', x.q, v_custo, auth.uid(), auth.uid(), 'requisicao', r.id, 'Devolução: ' || trim(p_motivo), r.fornecedor_id);
    v_total := v_total + x.q;
    v_valor := v_valor + x.q * coalesce(v_custo, 0);
    if v_nova is not null then
      insert into requisicao_itens (requisicao_id, item_id, descricao, unidade, quantidade) values (v_nova, l.item_id, l.descricao, l.unidade, x.q);
    end if;
  end loop;
  if v_total = 0 then raise exception 'Informe a quantidade a devolver.'; end if;
  if p_reembolso = 'credito_loja' and v_valor > 0 then
    insert into creditos_fornecedor (gestor_id, fornecedor_id, valor, tipo, descricao, requisicao_id, obra_id)
    values (gestor_de(r.obra_id), r.fornecedor_id, round(v_valor, 2), 'devolucao', 'Devolução: ' || trim(p_motivo), r.id, r.obra_id);
  end if;
  update requisicoes set status = 'devolvido', devolucao_motivo = trim(p_motivo) || case p_reembolso
           when 'credito_loja' then ' (ficou crédito na loja)' when 'nenhum' then ' (sem reembolso)' else ' (reembolso em dinheiro)' end
  where id = p_id;
  return v_nova;
end $$;

-- contas a pagar (parcelas abertas)
create or replace function public.contas_a_pagar() returns jsonb
language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', p.id, 'obra_id', p.obra_id, 'obra', o.nome, 'requisicao_id', p.requisicao_id,
    'numero', p.numero, 'total', p.total, 'valor', p.valor, 'vencimento', p.vencimento, 'pago_em', p.pago_em,
    'forma', r.pagamento_forma, 'fornecedor', f.nome, 'juros', r.juros) order by p.vencimento nulls last, o.nome), '[]')
  from parcelas_compra p join obras o on o.id = p.obra_id join requisicoes r on r.id = p.requisicao_id
  left join fornecedores f on f.id = r.fornecedor_id
  where p.pago_em is null and public.eh_financeiro(p.obra_id);
$$;

-- ---------------------------------------------------------------------
-- 6. CUSTOS (juros das compras), PERMISSÕES E RESUMO
-- ---------------------------------------------------------------------
create or replace function public.custos_obra(p_obra uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare o obras; v_mat numeric; v_mao numeric; v_terc numeric; v_eqp numeric; v_eqp_l numeric; v_out numeric; v_out_l numeric;
        v_ene numeric; v_estoque numeric; v_receitas numeric; v_juros numeric; v_parc numeric;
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
  select coalesce(sum(valor_juros), 0) into v_juros from requisicoes
    where obra_id = p_obra and status in ('aprovado','comprado','entregue','devolvido');
  select coalesce(sum(valor), 0) into v_parc from parcelas_compra where obra_id = p_obra and pago_em is null;
  select coalesce(sum(custo), 0) into v_ene from vw_energia_diaria where obra_id = p_obra;
  select coalesce(sum(quantidade_restante * custo_unitario), 0) into v_estoque from estoque_lotes where obra_id = p_obra;
  return jsonb_build_object(
    'area_m2', o.area_m2, 'orcamento_total', o.orcamento_total, 'estoque_disponivel', v_estoque, 'receitas', v_receitas,
    'juros_compras', v_juros, 'contas_a_pagar', v_parc,
    'categorias', jsonb_build_array(
      jsonb_build_object('chave','mao_obra','nome','Mão de obra e terceirizados','orcado', o.orc_mao_obra,'realizado', v_mao + v_terc),
      jsonb_build_object('chave','material','nome','Material','orcado', o.orc_material,'realizado', v_mat),
      jsonb_build_object('chave','equipamentos','nome','Equipamentos, aluguéis e energia','orcado', o.orc_equipamentos,'realizado', v_eqp + v_eqp_l + v_ene),
      jsonb_build_object('chave','outros','nome','Outros (alimentação, transporte, juros...)','orcado', o.orc_outros,'realizado', v_out + v_out_l + v_juros)),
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
    'responsavel', public.eh_responsavel(p_obra),
    'pode_diario', public.pode_diario(p_obra),
    'responsavel_id', (select responsavel_id from obras where id = p_obra),
    'responsavel_nome', (select nome_exibicao from usuarios where id = (select responsavel_id from obras where id = p_obra)),
    'status', (select status from obras where id = p_obra),
    'etapas', coalesce((select etapas from obra_membros where obra_id = p_obra and usuario_id = auth.uid() and status = 'ativo'), '{}'),
    'especialidades', coalesce((select especialidades from obra_membros where obra_id = p_obra and usuario_id = auth.uid() and status = 'ativo'), '{}'),
    'funcao', (select funcao from obra_membros where obra_id = p_obra and usuario_id = auth.uid() and status = 'ativo'),
    'vinculo', (select vinculo from obra_membros where obra_id = p_obra and usuario_id = auth.uid() and status = 'ativo'),
    'editar', jsonb_build_object(
      'cronograma',   public.pode_editar(p_obra, 'cronograma'),
      'diario',       public.pode_diario(p_obra) and public.pode_editar(p_obra, 'diario'),
      'almoxarifado', public.pode_editar(p_obra, 'almoxarifado'),
      'compras',      public.pode_editar(p_obra, 'compras'),
      'ferramentas',  public.pode_editar(p_obra, 'ferramentas'),
      'financeiro',   public.pode_editar(p_obra, 'financeiro')));
$$;

-- Gatilhos padrão nas tabelas novas
do $$
declare t text;
begin
  drop trigger if exists b_trava_obra on public.diario_presencas;
  create trigger b_trava_obra before insert or update or delete on public.diario_presencas
    for each row execute function public.trg_trava_obra('diario');
  foreach t in array array['diario_presencas','propostas','vinculos_internos','parcelas_compra','creditos_fornecedor','dados_pagamento'] loop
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
       public.ocorrencias_ferramenta, public.usos_ferramenta, public.alugueis_ferramenta,
       public.remuneracoes, public.propostas, public.vinculos_internos, public.diario_presencas, public.creditos_fornecedor from authenticated;
revoke insert, delete on public.parcelas_compra from authenticated;
revoke all on all tables in schema public from anon;
revoke execute on all functions in schema public from anon;
grant execute on all functions in schema public to authenticated, service_role;
revoke execute on function public.verificar_codigo_recuperacao(text, text), public.gestor_pode_resetar(uuid, uuid),
  public.definir_codigo_recuperacao(uuid, text), public.encerrar_sessoes(uuid), public.notificar(uuid, uuid, text, text, text),
  public.limpar_notificacoes(), public.recalcular_etapa(uuid), public.nome_de(uuid), public.obra_nome(uuid), public.gestor_de(uuid),
  public.aplicar_proposta(uuid), public.aplicar_pagamento_compra(uuid, jsonb), public.calc_mao_obra(uuid, uuid),
  public.dias_trabalhados(uuid, uuid)
  from authenticated;

do $$
declare t text;
begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    foreach t in array array['propostas','diario_presencas','parcelas_compra','vinculos_internos'] loop
      if not exists (select 1 from pg_publication_tables where pubname = 'supabase_realtime' and tablename = t) then
        execute format('alter publication supabase_realtime add table public.%I', t);
      end if;
    end loop;
  end if;
end $$;

notify pgrst, 'reload schema';

-- ===== 20261208000009_prumora_v5.sql =====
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

-- ===== 20261208000010_prumora_v6.sql =====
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

-- ===== 20261208000011_prumora_v7.sql =====
-- =====================================================================
-- PRUMORA v7
--  * Número da requisição por obra (REQ-0001), mostrado nas movimentações
--  * Gestor limpa o histórico de movimentações (Dados da obra).
--    O registro sai da lista, mas saldo do estoque e custos continuam certos.
-- Rode depois do ATUALIZAR_V6.sql. Pode rodar mais de uma vez.
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1. NÚMERO DA REQUISIÇÃO
-- ---------------------------------------------------------------------
alter table public.requisicoes add column if not exists numero int;
with n as (select id, row_number() over (partition by obra_id order by criado_em, id) rn from public.requisicoes where numero is null)
update public.requisicoes r set numero = n.rn + coalesce((select max(numero) from public.requisicoes x where x.obra_id = r.obra_id), 0)
from n where n.id = r.id;
create unique index if not exists requisicoes_numero on public.requisicoes (obra_id, numero);

create or replace function public.trg_numero_requisicao() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  perform pg_advisory_xact_lock(hashtext('req' || new.obra_id::text));
  select coalesce(max(numero), 0) + 1 into new.numero from requisicoes where obra_id = new.obra_id;
  return new;
end $$;
drop trigger if exists a_numero_requisicao on public.requisicoes;
create trigger a_numero_requisicao before insert on public.requisicoes for each row execute function public.trg_numero_requisicao();

-- ---------------------------------------------------------------------
-- 2. LIMPAR HISTÓRICO DE MOVIMENTAÇÕES (só o gestor)
-- ---------------------------------------------------------------------
alter table public.movimentacoes add column if not exists arquivada_em timestamptz;
create index if not exists mov_visiveis on public.movimentacoes (obra_id, criado_em desc) where arquivada_em is null;

-- movimentação continua imutável; a única mudança aceita é esconder do histórico pela função do gestor
create or replace function public.trg_mov_imutavel() returns trigger language plpgsql as $$
begin
  if tg_op = 'UPDATE' and coalesce(current_setting('prumora.arquivar', true), '') = 'sim'
     and (to_jsonb(new) - 'arquivada_em') = (to_jsonb(old) - 'arquivada_em') then
    return new;
  end if;
  raise exception 'Registro imutável: use estorno para corrigir.';
end $$;
drop trigger if exists a_imutavel on public.movimentacoes;
create trigger a_imutavel before update or delete on public.movimentacoes for each row execute function public.trg_mov_imutavel();

create or replace function public.limpar_movimentacoes(p_obra uuid, p_ate timestamptz default null) returns int
language plpgsql security definer set search_path = public as $$
declare n int;
begin
  if not public.eh_gestor(p_obra) then raise exception 'Só o gestor limpa o histórico de movimentações.'; end if;
  perform set_config('prumora.arquivar', 'sim', true);
  update movimentacoes set arquivada_em = now()
  where obra_id = p_obra and arquivada_em is null and (p_ate is null or criado_em <= p_ate);
  get diagnostics n = row_count;
  perform set_config('prumora.arquivar', '', true);
  insert into auditoria (usuario_id, obra_id, acao, tabela, registro_id, depois)
  values (auth.uid(), p_obra, 'limpar_historico', 'movimentacoes', null, jsonb_build_object('quantidade', n, 'ate', p_ate));
  return n;
end $$;

grant execute on all functions in schema public to authenticated, service_role;
revoke execute on all functions in schema public from anon;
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

