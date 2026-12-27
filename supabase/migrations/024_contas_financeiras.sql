-- 024: cadastro de contas (Caixa, Banco, Maquininha) e escolha da conta ao receber e pagar.
--  1. Cada forma de pagamento tem uma conta padrão, usada quando o app não informa a conta.
--  2. O recebimento pendente fica sem conta até o dinheiro entrar.
--  3. registrar_venda aceita a conta de cada pagamento.
--  4. Quem recebe ou vende lê o nome das contas. Os saldos (lancamentos) seguem só do admin.
--  5. A oficina sempre tem uma conta do tipo Caixa ativa; nomes não se repetem.
--  6. Cada conta tem no máximo um saldo inicial (lançamento de origem 'saldo_inicial').

-- ---------------------------------------------------------------- 1
create or replace function conta_padrao(p_oficina uuid, p_forma forma_pagamento) returns uuid
language sql stable security definer set search_path = public as $$
  select coalesce(
    (select id from contas_financeiras
      where oficina_id = p_oficina and ativa and deleted_at is null
        and ((p_forma in ('debito', 'credito') and tipo in ('maquininha', 'banco'))
             or (p_forma in ('pix', 'boleto') and tipo = 'banco'))
      -- Cartão: maquininha primeiro; sem ela, o banco.
      order by (tipo = 'maquininha') desc, created_at, id limit 1),
    conta_caixa(p_oficina))
$$;
revoke all on function conta_padrao(uuid, forma_pagamento) from public, anon, authenticated;

-- ---------------------------------------------------------------- 2
CREATE OR REPLACE FUNCTION public.trg_receb_before()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
 SET "TimeZone" TO 'America/Sao_Paulo'
AS $function$
declare v_cliente uuid; v_limite numeric; v_aberto numeric;
  v_total bigint; v_outros bigint; v_situacao text; v_conferir boolean;
begin
  -- Reenvio da sincronização (upsert): o recebimento já existe, então quem decide é o UPDATE.
  if tg_op = 'INSERT' and exists (select 1 from recebimentos where id = new.id) then
    return new;
  end if;
  if tg_op = 'UPDATE' then
    if old.status = 'recebido' and new.status = 'pendente' then
      raise exception 'Recebimento já baixado não pode voltar a pendente';
    end if;
    if old.status = 'estornado' and new.status <> 'estornado' then
      raise exception 'Recebimento estornado não pode ser reaberto';
    end if;
    if new.status = 'estornado' and old.status <> 'estornado'
       and pg_trigger_depth() = 1 and auth.uid() is not null and funcao_atual() <> 'admin' then
      raise exception 'Somente o admin pode estornar um recebimento';
    end if;
  end if;
  -- Um recebimento não troca de tipo: sair da OS ou da venda escaparia da conferência do saldo.
  if tg_op = 'UPDATE' and (new.os_id is null and new.venda_id is null) <> (old.os_id is null and old.venda_id is null) then
    raise exception 'O vínculo do recebimento com a OS ou a venda não pode ser alterado';
  end if;
  -- A conta é definida quando o dinheiro entra; enquanto está pendente, fica em branco.
  if new.status = 'recebido' then
    new.conta_id := coalesce(new.conta_id, conta_padrao(new.oficina_id, new.forma));
    new.data_recebimento := coalesce(new.data_recebimento, current_date);
  end if;

  -- Confere o saldo em aberto quando o recebimento é novo ou quando algo relevante muda.
  -- O avulso não tem OS nem venda, então não há saldo para conferir.
  v_conferir := new.status <> 'estornado' and new.deleted_at is null
                and (new.os_id is not null or new.venda_id is not null);
  if v_conferir and tg_op = 'UPDATE' then
    v_conferir := new.valor_centavos > old.valor_centavos or old.deleted_at is not null
                  or (new.status = 'recebido' and old.status <> 'recebido')
                  or row(new.os_id, new.venda_id) is distinct from row(old.os_id, old.venda_id);
  end if;
  if v_conferir then
    -- for update: dois recebimentos simultâneos são conferidos um de cada vez
    if new.os_id is not null then
      select total_centavos, status::text into v_total, v_situacao
        from ordens_servico where id = new.os_id for update;
    else
      select total_centavos, status::text into v_total, v_situacao
        from vendas where id = new.venda_id for update;
    end if;
    if v_situacao = 'cancelada' then
      raise exception 'Não é possível receber de uma % cancelada', case when new.os_id is not null then 'OS' else 'venda' end;
    end if;
    -- Venda aberta fica de fora: a soma é conferida ao concluir.
    if new.os_id is not null or v_situacao = 'concluida' then
      select coalesce(sum(valor_centavos), 0) into v_outros from recebimentos
       where id <> new.id and status <> 'estornado' and deleted_at is null
         and ((new.os_id is not null and os_id = new.os_id) or (new.venda_id is not null and venda_id = new.venda_id));
      if v_outros + new.valor_centavos > v_total then
        raise exception 'Recebimento acima do saldo em aberto (R$ %)',
          replace(to_char(greatest(v_total - v_outros, 0) / 100.0, 'FM999999990.00'), '.', ',');
      end if;
    end if;
  end if;

  -- Reduzir um fiado já lançado (devolução) não passa de novo pelo limite.
  if new.forma = 'fiado' and new.status = 'pendente'
     and (tg_op = 'INSERT' or old.forma <> 'fiado' or new.valor_centavos > old.valor_centavos
          or old.deleted_at is not null) then
    if not parametro_bool(new.oficina_id, 'financeiro.permitir_fiado') then
      raise exception 'Fiado não está habilitado nesta oficina';
    end if;
    select coalesce(new.cliente_id, o.cliente_id, v.cliente_id) into v_cliente
      from (select 1) x
      left join ordens_servico o on o.id = new.os_id
      left join vendas v on v.id = new.venda_id;
    if v_cliente is null then raise exception 'Fiado exige cliente cadastrado'; end if;
    v_limite := parametro_num(new.oficina_id, 'financeiro.limite_fiado_centavos');
    if v_limite > 0 then
      select coalesce(sum(r.valor_centavos), 0) into v_aberto
        from recebimentos r
        left join ordens_servico o on o.id = r.os_id
        left join vendas v on v.id = r.venda_id
       where r.forma = 'fiado' and r.status = 'pendente' and r.deleted_at is null
         and r.id <> new.id and coalesce(r.cliente_id, o.cliente_id, v.cliente_id) = v_cliente;
      if v_aberto + new.valor_centavos > v_limite then
        raise exception 'Limite de fiado do cliente excedido';
      end if;
    end if;
  end if;
  return new;
end $function$;

update recebimentos set conta_id = null where status = 'pendente' and conta_id is not null;

-- ---------------------------------------------------------------- 3
CREATE OR REPLACE FUNCTION public.registrar_venda(p_venda jsonb)
 RETURNS uuid
 LANGUAGE plpgsql
 SET search_path TO 'public'
AS $function$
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

  -- Só o admin registra em nome de outro (ao aprovar a venda de um usuário desativado).
  insert into vendas (id, oficina_id, cliente_id, status, vendedor_id)
  values (v_id, v_oficina, (p_venda ->> 'cliente_id')::uuid, 'aberta',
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

  insert into recebimentos (id, oficina_id, venda_id, forma, valor_centavos, parcelas, status, conta_id)
  select r.id, v_oficina, v_id, r.forma, r.valor_centavos, coalesce(r.parcelas, 1), r.status, r.conta_id
  from jsonb_to_recordset(coalesce(p_venda -> 'recebimentos', '[]')) as r(
    id uuid, forma forma_pagamento, valor_centavos bigint, parcelas int, status status_recebimento, conta_id uuid);

  update vendas set status = 'concluida' where id = v_id;
  return v_id;
end $function$;

-- ---------------------------------------------------------------- 4
create policy contas_financeiras_leitura on contas_financeiras for select to authenticated
  using (oficina_id = oficina_atual() and (funcao_atual() = 'atendente' or pode_vender()));

-- ---------------------------------------------------------------- 5
create or replace function trg_contas_before() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  new.nome := btrim(new.nome);
  if new.nome = '' then raise exception 'Informe o nome da conta'; end if;
  if exists (select 1 from contas_financeiras where oficina_id = new.oficina_id and id <> new.id
               and deleted_at is null and lower(nome) = lower(new.nome)) and new.deleted_at is null then
    raise exception 'Já existe uma conta com esse nome';
  end if;
  if tg_op = 'UPDATE' and old.tipo = 'caixa' and old.ativa and old.deleted_at is null
     and (new.tipo <> 'caixa' or not new.ativa or new.deleted_at is not null) then
    -- Trava a oficina: duas desativações ao mesmo tempo são conferidas uma de cada vez.
    perform 1 from oficinas where id = new.oficina_id for update;
    if not exists (select 1 from contas_financeiras where oficina_id = new.oficina_id and id <> new.id
                     and tipo = 'caixa' and ativa and deleted_at is null) then
      raise exception 'A oficina precisa ter ao menos uma conta do tipo Caixa ativa';
    end if;
  end if;
  return new;
end $$;
revoke all on function trg_contas_before() from public, anon, authenticated;
create trigger trg_contas_before before insert or update on contas_financeiras
  for each row execute function trg_contas_before();
create unique index contas_nome_uq on contas_financeiras (oficina_id, lower(nome)) where deleted_at is null;

-- ---------------------------------------------------------------- 6
alter table lancamentos drop constraint lancamentos_origem_check;
alter table lancamentos add constraint lancamentos_origem_check
  CHECK ((origem = ANY (ARRAY['recebimento'::text, 'estorno_recebimento'::text, 'pagamento'::text, 'devolucao_venda'::text, 'manual'::text, 'saldo_inicial'::text])));

create unique index lanc_saldo_inicial_uq on lancamentos (conta_id)
  where origem = 'saldo_inicial' and deleted_at is null;
