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
