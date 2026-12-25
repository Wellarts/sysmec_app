-- 019_custo_medio_ao_desfazer_compra
-- Base: migrações 001 a 018. O app não precisa mudar.
--
--  1. Desfazer uma compra também desfaz o efeito dela no custo médio e no último custo da peça.
--  2. Acerta o custo das peças que já tiveram compra desfeita.
--
-- Não muda o custo já gravado em vendas e OS feitas enquanto a compra valia.

-- ---------------------------------------------------------------- 1
-- Refaz a conta do custo pelo histórico da peça, como se as compras desfeitas não existissem.
-- Usa a mesma fórmula de trg_mov_after; se uma mudar, a outra precisa mudar junto.
create or replace function _recalcular_custo_peca(p_peca uuid) returns void
language plpgsql security definer set search_path = public as $$
declare m record; v_estoque numeric := 0; v_base numeric; v_medio bigint := 0; v_ultimo bigint := 0;
begin
  perform 1 from pecas where id = p_peca for update;
  for m in
    select tipo, quantidade, custo_unitario_centavos from movimentos_estoque
     where peca_id = p_peca and deleted_at is null
       and not (tipo = 'entrada' and pagamento_id is not null and desfeito_em is not null)  -- compra desfeita
       and not (tipo = 'ajuste' and pagamento_id is not null)                              -- saída que a desfez
     order by created_at, id
  loop
    if m.tipo = 'entrada' and m.custo_unitario_centavos is not null then
      v_base := greatest(v_estoque, 0);
      v_medio := coalesce(round((v_base * v_medio + m.quantidade * m.custo_unitario_centavos)
                                / nullif(v_base + m.quantidade, 0)), v_medio);
      v_ultimo := m.custo_unitario_centavos;
    end if;
    v_estoque := v_estoque + m.quantidade;
  end loop;
  update pecas_custo set custo_medio_centavos = v_medio, ultimo_custo_centavos = v_ultimo
   where id = p_peca and (custo_medio_centavos, ultimo_custo_centavos) is distinct from (v_medio, v_ultimo);
end $$;
revoke all on function _recalcular_custo_peca(uuid) from public, anon, authenticated;

-- Igual à anterior, mais o laço que recalcula o custo.
create or replace function desfazer_compra(p_pagamento uuid, p_motivo text default null) returns void
language plpgsql security definer set search_path = public as $$
declare p pagamentos%rowtype; m record;
begin
  perform _exigir_admin();
  select * into p from pagamentos
   where id = p_pagamento and oficina_id = oficina_atual() and origem = 'compra' and deleted_at is null for update;
  if not found then raise exception 'Compra não encontrada.'; end if;
  if p.status = 'pago' then perform _desfazer_baixa_pagamento(p_pagamento); end if;
  for m in select * from movimentos_estoque
            where pagamento_id = p_pagamento and tipo = 'entrada' and deleted_at is null loop
    insert into movimentos_estoque (oficina_id, peca_id, tipo, quantidade, pagamento_id, observacao)
    values (m.oficina_id, m.peca_id, 'ajuste', -m.quantidade, p_pagamento, 'Desfazer compra de peças');
    update movimentos_estoque set desfeito_em = now() where id = m.id;
  end loop;
  for m in select distinct peca_id from movimentos_estoque
            where pagamento_id = p_pagamento and tipo = 'entrada' and deleted_at is null
            order by peca_id loop
    perform _recalcular_custo_peca(m.peca_id);
  end loop;
  perform set_config('app.desfazer', '1', true);
  update pagamentos set status = 'cancelado', deleted_at = now() where id = p_pagamento;
  perform _auditar('desfazer_compra', 'pagamentos', p_pagamento, p_motivo);
  perform set_config('app.desfazer', '0', true);
end $$;

-- ---------------------------------------------------------------- 2
do $$
declare r record;
begin
  for r in select distinct peca_id from movimentos_estoque
            where tipo = 'entrada' and pagamento_id is not null and desfeito_em is not null
              and deleted_at is null
            order by peca_id loop
    perform _recalcular_custo_peca(r.peca_id);
  end loop;
end $$;
