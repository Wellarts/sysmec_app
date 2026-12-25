-- 016_venda_em_uma_operacao
-- Base: migrações 001 a 015. Não altera tabelas nem dados existentes.
--
--  1. registrar_venda: grava venda, itens, desconto e recebimentos e conclui, tudo ou nada.
--  2. Cancelar uma venda aberta estorna os recebimentos dela.
--  3. A mensagem de pagamentos diferentes do total passa a mostrar reais.

-- ---------------------------------------------------------------- 1
-- Sem "security definer" de propósito: valem as permissões (RLS) e as travas de quem chama.
-- Os ids vêm do app, então reenviar a mesma venda não duplica nada.
create or replace function registrar_venda(p_venda jsonb) returns uuid
language plpgsql set search_path = public as $$
declare
  v_oficina uuid := oficina_atual();
  v_id uuid := (p_venda ->> 'id')::uuid;
  v_desconto bigint := coalesce((p_venda ->> 'desconto_centavos')::bigint, 0);
begin
  if v_oficina is null then raise exception 'Usuário sem oficina ativa'; end if;
  if v_id is null then raise exception 'Venda sem identificador'; end if;

  -- A RLS só mostra registros da própria oficina: o que não aparece aqui não pode ser usado.
  if p_venda ->> 'cliente_id' is not null
     and not exists (select 1 from clientes where id = (p_venda ->> 'cliente_id')::uuid) then
    raise exception 'Cliente não encontrado nesta oficina';
  end if;
  if exists (select 1 from jsonb_array_elements(coalesce(p_venda -> 'itens', '[]')) i
             where not exists (select 1 from pecas p where p.id = (i ->> 'peca_id')::uuid)) then
    raise exception 'Peça não encontrada nesta oficina';
  end if;

  insert into vendas (id, oficina_id, cliente_id, status)
  values (v_id, v_oficina, (p_venda ->> 'cliente_id')::uuid, 'aberta')
  on conflict (id) do nothing;
  if not found then return v_id; end if;

  insert into venda_itens (id, oficina_id, venda_id, peca_id, quantidade, preco_unitario_centavos, desconto_centavos)
  select i.id, v_oficina, v_id, i.peca_id, i.quantidade, i.preco_unitario_centavos, coalesce(i.desconto_centavos, 0)
  from jsonb_to_recordset(coalesce(p_venda -> 'itens', '[]')) as i(
    id uuid, peca_id uuid, quantidade numeric, preco_unitario_centavos bigint, desconto_centavos bigint);

  if v_desconto <> 0 then
    update vendas set desconto_centavos = v_desconto where id = v_id;
  end if;

  insert into recebimentos (id, oficina_id, venda_id, forma, valor_centavos, parcelas, status)
  select r.id, v_oficina, v_id, r.forma, r.valor_centavos, coalesce(r.parcelas, 1), r.status
  from jsonb_to_recordset(coalesce(p_venda -> 'recebimentos', '[]')) as r(
    id uuid, forma forma_pagamento, valor_centavos bigint, parcelas int, status status_recebimento);

  update vendas set status = 'concluida' where id = v_id;
  return v_id;
end $$;

revoke all on function registrar_venda(jsonb) from public, anon;
grant execute on function registrar_venda(jsonb) to authenticated;

-- ---------------------------------------------------------------- 2
create or replace function trg_vendas_after() returns trigger
language plpgsql security definer set search_path = public as $$
declare r record;
begin
  if new.status is distinct from old.status then
    if new.status = 'concluida' then
      insert into venda_itens_custo (id, oficina_id, custo_unitario_centavos)
      select vi.id, vi.oficina_id, coalesce(c.custo_medio_centavos, 0)
      from venda_itens vi left join pecas_custo c on c.id = vi.peca_id
      where vi.venda_id = new.id and vi.deleted_at is null
      on conflict (id) do update set custo_unitario_centavos = excluded.custo_unitario_centavos;

      insert into movimentos_estoque (oficina_id, peca_id, tipo, quantidade, custo_unitario_centavos, venda_id, observacao)
      select vi.oficina_id, vi.peca_id, 'saida', -vi.quantidade, vic.custo_unitario_centavos, new.id, 'Venda de balcão'
      from venda_itens vi join venda_itens_custo vic on vic.id = vi.id
      where vi.venda_id = new.id and vi.deleted_at is null;

      for r in select id from recebimentos
               where venda_id = new.id and status = 'recebido' and deleted_at is null loop
        perform processar_recebimento(r.id);
      end loop;
    elsif new.status = 'cancelada' then
      if old.status = 'concluida' then
        insert into movimentos_estoque (oficina_id, peca_id, tipo, quantidade, custo_unitario_centavos, venda_id, observacao)
        select vi.oficina_id, vi.peca_id, 'devolucao', vi.quantidade, vic.custo_unitario_centavos, new.id, 'Cancelamento de venda'
        from venda_itens vi join venda_itens_custo vic on vic.id = vi.id
        where vi.venda_id = new.id and vi.deleted_at is null;
      end if;
      -- Vale também para a venda aberta: o recebimento dela não pode ficar como recebido.
      update recebimentos set status = 'estornado'
       where venda_id = new.id and status in ('recebido', 'pendente') and deleted_at is null;
    end if;
  end if;
  return new;
end $$;

-- ---------------------------------------------------------------- 3
create or replace function validar_conclusao_venda(v vendas) returns void
language plpgsql security definer set search_path = public as $$
declare r record; v_total bigint; v_pago bigint;
begin
  v_total := greatest(v.subtotal_centavos - v.desconto_centavos, 0);
  if not exists (select 1 from venda_itens where venda_id = v.id and deleted_at is null) then
    raise exception 'A venda não tem itens';
  end if;
  if v_total <= 0 then raise exception 'O total da venda deve ser maior que zero'; end if;
  if v.cliente_id is null and parametro_bool(v.oficina_id, 'venda.exigir_cliente') then
    raise exception 'Informe o cliente da venda';
  end if;
  if v.cliente_id is null and exists (
       select 1 from recebimentos where venda_id = v.id and forma = 'fiado' and deleted_at is null) then
    raise exception 'Venda no fiado exige cliente cadastrado';
  end if;
  select coalesce(sum(valor_centavos), 0) into v_pago from recebimentos
   where venda_id = v.id and deleted_at is null and status <> 'estornado';
  if v_pago <> v_total then
    raise exception 'A soma dos pagamentos (R$ %) difere do total da venda (R$ %)',
      replace(to_char(v_pago / 100.0, 'FM999999990.00'), '.', ','),
      replace(to_char(v_total / 100.0, 'FM999999990.00'), '.', ',');
  end if;
  for r in
    select p.nome, sum(vi.quantidade) as qtd, p.estoque_atual - p.estoque_reservado as disponivel
    from venda_itens vi join pecas p on p.id = vi.peca_id
    where vi.venda_id = v.id and vi.deleted_at is null
    group by p.id, p.nome, p.estoque_atual, p.estoque_reservado
  loop
    if r.qtd > r.disponivel and not parametro_bool(v.oficina_id, 'estoque.permitir_saldo_negativo') then
      raise exception 'Estoque disponível insuficiente para "%"', r.nome;
    end if;
  end loop;
end $$;
