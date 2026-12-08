-- PRUMORA V4: cole este arquivo inteiro no SQL Editor do Supabase e clique em Run.
-- Rode DEPOIS do ATUALIZAR_V3.sql. Só precisa rodar uma vez (pode repetir sem problema).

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
