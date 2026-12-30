-- 035: liga a rotina que conclui as exclusões vencidas (migração 034).
-- Publique antes a função supabase/functions/excluir-oficinas.
-- De hora em hora, e só chama a função quando há oficina com o prazo vencido.
create extension if not exists pg_net with schema extensions;
create extension if not exists pg_cron with schema pg_catalog;

select cron.schedule('excluir-oficinas', '17 * * * *', $$
  select net.http_post(
    url := 'https://jrmpibugrzzbukcantxd.supabase.co/functions/v1/excluir-oficinas',
    body := '{}'::jsonb, timeout_milliseconds := 60000)
  where exists (select 1 from public.oficinas_para_excluir())
$$);
