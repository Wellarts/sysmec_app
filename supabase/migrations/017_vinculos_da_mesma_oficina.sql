-- 017_vinculos_da_mesma_oficina
-- Base: migrações 001 a 016. Não altera dados, tabelas nem as funções existentes.
--
-- Problema: a RLS confere a oficina do registro gravado, mas não a do registro para o qual
-- ele aponta. Sabendo o id de uma peça de outra oficina, dava para baixar o estoque dela.
--
--  1. Todo vínculo (peça, OS, venda, cliente, conta...) precisa ser da mesma oficina.
--  2. Um lançamento manual não pode se passar pelo lançamento automático de outro registro.

-- ---------------------------------------------------------------- 1
-- Argumentos do gatilho, aos pares: coluna, tabela apontada.
-- "security definer" para enxergar o registro apontado mesmo quando a RLS o esconde.
-- A mensagem é a mesma se o registro não existe ou se é de outra oficina, para não revelar nada.
create or replace function trg_mesma_oficina() returns trigger
language plpgsql security definer set search_path = public as $$
declare
  v_novo jsonb := to_jsonb(new);
  v_velho jsonb := case when tg_op = 'UPDATE' then to_jsonb(old) end;
  v_id uuid;
  v_ok boolean;
begin
  for i in 0 .. tg_nargs / 2 - 1 loop
    v_id := (v_novo ->> tg_argv[i * 2])::uuid;
    continue when v_id is null;
    -- Na alteração, só confere o vínculo que mudou.
    continue when tg_op = 'UPDATE'
      and v_novo -> tg_argv[i * 2] = v_velho -> tg_argv[i * 2]
      and new.oficina_id = old.oficina_id;
    execute format('select exists (select 1 from public.%I where id = $1 and oficina_id = $2)', tg_argv[i * 2 + 1])
      into v_ok using v_id, new.oficina_id;
    if not v_ok then
      raise exception '% nesta oficina', case tg_argv[i * 2 + 1]
        when 'pecas' then 'Peça não encontrada'
        when 'clientes' then 'Cliente não encontrado'
        when 'veiculos' then 'Veículo não encontrado'
        when 'fornecedores' then 'Fornecedor não encontrado'
        when 'mecanicos' then 'Mecânico não encontrado'
        when 'usuarios' then 'Usuário não encontrado'
        when 'ordens_servico' then 'Ordem de serviço não encontrada'
        when 'os_itens' then 'Item da OS não encontrado'
        when 'vendas' then 'Venda não encontrada'
        when 'venda_itens' then 'Item da venda não encontrado'
        when 'venda_devolucoes' then 'Devolução não encontrada'
        when 'contas_financeiras' then 'Conta não encontrada'
        when 'recebimentos' then 'Recebimento não encontrado'
        when 'pagamentos' then 'Despesa não encontrada'
        else 'Registro vinculado não encontrado'
      end;
    end if;
  end loop;
  return new;
end $$;
revoke all on function trg_mesma_oficina() from public, anon, authenticated;

-- Cria o gatilho em cada tabela, a partir das chaves estrangeiras que existem hoje.
-- O "00" no nome faz este gatilho rodar antes dos demais.
do $$
declare r record;
begin
  for r in
    select f.relname as tabela,
           string_agg(quote_literal(a.attname) || ', ' || quote_literal(p.relname), ', ' order by a.attname) as pares
    from pg_constraint c
    join pg_class f on f.oid = c.conrelid
    join pg_class p on p.oid = c.confrelid
    join pg_attribute a on a.attrelid = c.conrelid and a.attnum = c.conkey[1]
    where c.contype = 'f' and c.connamespace = 'public'::regnamespace
      and p.relnamespace = 'public'::regnamespace
      and array_length(c.conkey, 1) = 1
      and exists (select 1 from pg_attribute x where x.attrelid = f.oid and x.attname = 'oficina_id' and not x.attisdropped)
      and exists (select 1 from pg_attribute x where x.attrelid = p.oid and x.attname = 'oficina_id' and not x.attisdropped)
    group by f.relname
  loop
    execute format('create trigger trg_00_mesma_oficina before insert or update on public.%I
                    for each row execute function trg_mesma_oficina(%s)', r.tabela, r.pares);
  end loop;
end $$;

-- ---------------------------------------------------------------- 2
-- (origem, origem_id) é único no banco inteiro. Um lançamento manual com o origem_id de outro
-- registro impediria, sem aviso, o lançamento automático dele. Só as funções do servidor preenchem.
-- Sem "security definer" de propósito: current_user mostra se quem grava é o app ou uma função.
create or replace function trg_lanc_origem() returns trigger
language plpgsql set search_path = public as $$
begin
  if current_user in ('authenticated', 'anon') and new.origem_id is not null
     and (tg_op = 'INSERT' or (new.origem, new.origem_id) is distinct from (old.origem, old.origem_id)) then
    raise exception 'A origem do lançamento é preenchida pelo sistema';
  end if;
  return new;
end $$;
revoke all on function trg_lanc_origem() from public, anon, authenticated;

create trigger trg_00_lanc_origem before insert or update on lancamentos
  for each row execute function trg_lanc_origem();
