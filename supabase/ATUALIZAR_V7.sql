-- PRUMORA V7: cole este arquivo inteiro no SQL Editor do Supabase e clique em Run.
-- Rode DEPOIS do ATUALIZAR_V6.sql. Pode rodar mais de uma vez sem problema.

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
