-- 023: "hoje" é o dia no Brasil. O servidor usa o horário mundial (UTC), então o que era recebido ou
-- pago depois das 21h entrava no caixa com a data do dia seguinte.
--
-- ATENÇÃO: "create or replace function" apaga esta configuração. Quem recriar uma destas funções
-- precisa repetir o "set timezone".
do $$
declare f regprocedure;
begin
  for f in select p.oid::regprocedure from pg_proc p
            where p.pronamespace = 'public'::regnamespace and p.prosrc ilike '%current_date%' loop
    execute format('alter function %s set timezone to ''America/Sao_Paulo''', f);
  end loop;
end $$;

alter table comissoes alter column competencia set default (now() at time zone 'America/Sao_Paulo')::date;
alter table venda_devolucoes alter column data set default (now() at time zone 'America/Sao_Paulo')::date;
