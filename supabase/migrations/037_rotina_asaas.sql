-- 037: liga a rotina que cancela cobranças no Asaas e tenta de novo os avisos que falharam (migração 036).
-- Publique antes a função supabase/functions/asaas-rotina.
-- A cada 5 minutos, e só chama a função quando há algo pendente.
select cron.schedule('asaas-rotina', '*/5 * * * *', $$
  select net.http_post(
    url := 'https://jrmpibugrzzbukcantxd.supabase.co/functions/v1/asaas-rotina',
    body := '{}'::jsonb, timeout_milliseconds := 60000)
  where public.asaas_ha_pendencias()
$$);
