-- 026: a venda feita sem internet fica com a data e a hora em que foi feita, e não com as do envio.
--  1. registrar_venda aceita "vendida_em". Sem ela (versão antiga do app), vale a hora do servidor.
--  2. A data vale para a venda, para o recebimento e para o caixa.
--  3. Data no futuro ou com mais de 30 dias é ignorada: o relógio do aparelho está errado.
-- A comissão continua no dia do envio, porque o período da venda pode já ter sido pago.

-- ---------------------------------------------------------------- 1
create or replace function trg_vendas_before() returns trigger
language plpgsql security definer set search_path = public as $$
declare
  v_funcao text := coalesce(funcao_atual()::text, '');
  v_user boolean := (pg_trigger_depth() = 1 and auth.uid() is not null);
  v_bruto numeric; v_desc_itens numeric;
begin
  if tg_op = 'INSERT' then
    if v_user then
      new.status := 'aberta';
      new.subtotal_centavos := 0;
      if v_funcao <> 'admin' and new.desconto_centavos > 0 then
        raise exception 'Informe o desconto depois de lançar os itens';
      end if;
    end if;
    new.vendedor_id := coalesce(new.vendedor_id, auth.uid());
  else
    new.numero := old.numero;
    if v_user then
      new.subtotal_centavos := old.subtotal_centavos;
      new.vendedor_id := old.vendedor_id;
    end if;
    if new.status is distinct from old.status then
      if v_user and v_funcao = 'mecanico' and new.status = 'cancelada' then
        raise exception 'Mecânico não pode cancelar uma venda';
      end if;
      if not ((old.status::text, new.status::text) in (
        ('aberta', 'concluida'), ('aberta', 'cancelada'), ('concluida', 'cancelada'))) then
        raise exception 'Transição de status inválida: % -> %', old.status, new.status;
      end if;
      if new.status = 'concluida' then
        perform validar_conclusao_venda(new);
        -- Só registrar_venda preenche app.vendida_em, já conferida.
        new.concluida_em := coalesce(nullif(current_setting('app.vendida_em', true), '')::timestamptz, now());
      elsif new.status = 'cancelada' and old.status = 'concluida'
            and exists (select 1 from venda_devolucoes where venda_id = new.id and deleted_at is null) then
        raise exception 'Venda com devoluções não pode ser cancelada';
      end if;
    elsif v_user and old.status <> 'aberta'
          and (new.cliente_id, new.desconto_centavos) is distinct from (old.cliente_id, old.desconto_centavos) then
      raise exception 'Venda concluída não pode ser alterada';
    end if;
    if v_user and v_funcao in ('mecanico', 'atendente')
       and new.desconto_centavos is distinct from old.desconto_centavos then
      select coalesce(sum(round(quantidade * preco_unitario_centavos)), 0), coalesce(sum(desconto_centavos), 0)
        into v_bruto, v_desc_itens
        from venda_itens where venda_id = new.id and deleted_at is null;
      perform _validar_desconto_total(new.oficina_id, 'venda.desconto_maximo_percentual',
                                      v_bruto, v_desc_itens + new.desconto_centavos);
    end if;
  end if;
  new.total_centavos := greatest(new.subtotal_centavos - new.desconto_centavos, 0);
  return new;
end $$;

-- ---------------------------------------------------------------- 2
CREATE OR REPLACE FUNCTION public.registrar_venda(p_venda jsonb)
 RETURNS uuid
 LANGUAGE plpgsql
 SET search_path TO 'public'
AS $function$
declare
  v_oficina uuid := oficina_atual();
  v_id uuid := (p_venda ->> 'id')::uuid;
  v_desconto bigint := coalesce((p_venda ->> 'desconto_centavos')::bigint, 0);
  v_quando timestamptz := (p_venda ->> 'vendida_em')::timestamptz;
begin
  if v_oficina is null then raise exception 'Usuário sem oficina ativa'; end if;
  if v_id is null then raise exception 'Venda sem identificador'; end if;

  -- Relógio do aparelho adiantado ou muito atrasado: vale a hora do servidor.
  if v_quando is null or v_quando > now() or v_quando < now() - interval '30 days' then
    v_quando := now();
  end if;

  -- A RLS só mostra registros da própria oficina: o que não aparece aqui não pode ser usado.
  if p_venda ->> 'cliente_id' is not null
     and not exists (select 1 from clientes where id = (p_venda ->> 'cliente_id')::uuid) then
    raise exception 'Cliente não encontrado nesta oficina';
  end if;
  if exists (select 1 from jsonb_array_elements(coalesce(p_venda -> 'itens', '[]')) i
             where not exists (select 1 from pecas p where p.id = (i ->> 'peca_id')::uuid)) then
    raise exception 'Peça não encontrada nesta oficina';
  end if;

  -- Só o admin registra em nome de outro (ao aprovar a venda de um usuário desativado).
  insert into vendas (id, oficina_id, cliente_id, status, created_at, vendedor_id)
  values (v_id, v_oficina, (p_venda ->> 'cliente_id')::uuid, 'aberta', v_quando,
          case when funcao_atual() = 'admin' and p_venda ->> 'vendedor_id' is not null
               then (p_venda ->> 'vendedor_id')::uuid else auth.uid() end)
  on conflict (id) do nothing;
  if not found then return v_id; end if;

  insert into venda_itens (id, oficina_id, venda_id, peca_id, quantidade, preco_unitario_centavos, desconto_centavos)
  select i.id, v_oficina, v_id, i.peca_id, i.quantidade, i.preco_unitario_centavos, coalesce(i.desconto_centavos, 0)
  from jsonb_to_recordset(coalesce(p_venda -> 'itens', '[]')) as i(
    id uuid, peca_id uuid, quantidade numeric, preco_unitario_centavos bigint, desconto_centavos bigint);

  if v_desconto <> 0 then
    update vendas set desconto_centavos = v_desconto where id = v_id;
  end if;

  insert into recebimentos (id, oficina_id, venda_id, forma, valor_centavos, parcelas, status, conta_id, data_recebimento)
  select r.id, v_oficina, v_id, r.forma, r.valor_centavos, coalesce(r.parcelas, 1), r.status, r.conta_id,
         case when r.status = 'recebido' then (v_quando at time zone 'America/Sao_Paulo')::date end
  from jsonb_to_recordset(coalesce(p_venda -> 'recebimentos', '[]')) as r(
    id uuid, forma forma_pagamento, valor_centavos bigint, parcelas int, status status_recebimento, conta_id uuid);

  perform set_config('app.vendida_em', v_quando::text, true);
  update vendas set status = 'concluida' where id = v_id;
  perform set_config('app.vendida_em', '', true);
  return v_id;
end $function$;
