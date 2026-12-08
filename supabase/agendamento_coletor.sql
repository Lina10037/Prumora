-- =====================================================================
-- Agenda o coletor de energia a cada 15 minutos.
-- Rode UMA VEZ no SQL Editor do Supabase, depois de publicar as funções.
-- Troque COLE_A_MESMA_CHAVE_DO_SECRET_COLETOR_CHAVE pela chave que você
-- definiu no secret COLETOR_CHAVE das Edge Functions.
-- =====================================================================
create extension if not exists pg_cron;
create extension if not exists pg_net;

select vault.create_secret('COLE_A_MESMA_CHAVE_DO_SECRET_COLETOR_CHAVE', 'prumora_coletor_chave');

select cron.schedule(
  'prumora-energia-15min',
  '*/15 * * * *',
  $$
  select net.http_post(
    url := 'https://capvsuxxlplootdknubj.supabase.co/functions/v1/energia-coletor',
    headers := jsonb_build_object(
      'Content-Type', 'application/json',
      'x-coletor-chave', (select decrypted_secret from vault.decrypted_secrets where name = 'prumora_coletor_chave')
    ),
    body := '{}'::jsonb,
    timeout_milliseconds := 60000
  );
  $$
);

-- Para conferir:   select * from cron.job_run_details order by start_time desc limit 10;
-- Para cancelar:   select cron.unschedule('prumora-energia-15min');
