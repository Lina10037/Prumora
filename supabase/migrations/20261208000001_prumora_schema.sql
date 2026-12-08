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
