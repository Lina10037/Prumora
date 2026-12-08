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
