create or replace function trg_set_updated_at() returns trigger
language plpgsql as $$
begin
  if tg_op = 'UPDATE' then
    new.created_at := old.created_at;
    if to_jsonb(new) ? 'oficina_id'
       and (to_jsonb(new) ->> 'oficina_id') is distinct from (to_jsonb(old) ->> 'oficina_id') then
      raise exception 'oficina_id não pode ser alterado';
    end if;
  end if;
  new.updated_at := clock_timestamp();
  return new;
end $$;

create or replace function trg_atribuir_numero() returns trigger
language plpgsql security definer set search_path = public as $$
declare v_next bigint;
begin
  perform pg_advisory_xact_lock(hashtextextended(tg_table_name || new.oficina_id::text, 0));
  execute format('select coalesce(max(numero), 0) + 1 from %I where oficina_id = $1', tg_table_name)
    into v_next using new.oficina_id;
  new.numero := v_next;
  return new;
end $$;

create or replace function trg_usuarios_before() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if old.ativo and not new.ativo then
    new.desativado_em := now();
  elsif new.ativo then
    new.desativado_em := null;
  end if;
  if old.funcao = 'admin' and old.ativo and (new.funcao <> 'admin' or not new.ativo) then
    if not exists (
      select 1 from usuarios u
      where u.oficina_id = old.oficina_id and u.id <> old.id
        and u.funcao = 'admin' and u.ativo and u.deleted_at is null
    ) then
      raise exception 'A oficina precisa ter ao menos um admin ativo';
    end if;
  end if;
  return new;
end $$;

create or replace function trg_convites_before() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  new.codigo := case new.modo
    when 'codigo' then upper(substr(md5(random()::text || clock_timestamp()::text || new.id::text), 1, 10))
    else replace(gen_random_uuid()::text || gen_random_uuid()::text, '-', '')
  end;
  new.validade_em := coalesce(new.validade_em, now() + interval '7 days');
  new.usado_em := null;
  new.usado_por := null;
  return new;
end $$;

create or replace function trg_parametros_before() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  case new.tipo
    when 'numero' then
      perform new.valor::numeric;
    when 'moeda' then
      if new.valor::bigint < 0 then raise exception 'Valor monetário não pode ser negativo'; end if;
    when 'booleano' then
      if new.valor not in ('true', 'false') then raise exception 'Valor booleano deve ser true ou false'; end if;
    when 'opcao' then
      if new.opcoes is null or not (new.opcoes ? new.valor) then
        raise exception 'Valor "%" não está entre as opções permitidas', new.valor;
      end if;
    else
      null;
  end case;
  if pg_trigger_depth() = 1 and auth.uid() is not null then
    new.updated_by := auth.uid();
  end if;
  return new;
end $$;

create or replace function trg_parametros_after() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.valor is distinct from old.valor then
    insert into parametros_historico (oficina_id, parametro_id, chave, valor_anterior, valor_novo)
    values (new.oficina_id, new.id, new.chave, old.valor, new.valor);
  end if;
  return new;
end $$;

create or replace function trg_pecas_before() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if pg_trigger_depth() = 1 and auth.uid() is not null then
    if tg_op = 'INSERT' then
      new.estoque_atual := 0;
      new.estoque_reservado := 0;
    else
      new.estoque_atual := old.estoque_atual;
      new.estoque_reservado := old.estoque_reservado;
    end if;
  end if;
  return new;
end $$;

create or replace function trg_pecas_after() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  insert into pecas_custo (id, oficina_id) values (new.id, new.oficina_id) on conflict do nothing;
  return new;
end $$;

create or replace function trg_mov_before() returns trigger
language plpgsql security definer set search_path = public as $$
declare v_funcao text;
begin
  if pg_trigger_depth() = 1 and auth.uid() is not null then
    v_funcao := funcao_atual()::text;
    if v_funcao = 'atendente' then
      if new.tipo <> 'ajuste' or new.custo_unitario_centavos is not null then
        raise exception 'Atendente só pode lançar ajustes de estoque, sem custo';
      end if;
    elsif v_funcao is distinct from 'admin' then
      raise exception 'Sem permissão para lançar movimentos de estoque';
    end if;
  end if;
  return new;
end $$;

create or replace function trg_mov_after() returns trigger
language plpgsql security definer set search_path = public as $$
declare v_peca pecas%rowtype; v_base numeric;
begin
  select * into v_peca from pecas where id = new.peca_id for update;
  if new.quantidade < 0
     and v_peca.estoque_atual + new.quantidade < 0
     and not parametro_bool(new.oficina_id, 'estoque.permitir_saldo_negativo') then
    raise exception 'Estoque insuficiente para a peça "%"', v_peca.nome;
  end if;
  if new.tipo = 'entrada' and new.custo_unitario_centavos is not null then
    v_base := greatest(v_peca.estoque_atual, 0);
    insert into pecas_custo (id, oficina_id, custo_medio_centavos, ultimo_custo_centavos)
    values (v_peca.id, v_peca.oficina_id, new.custo_unitario_centavos, new.custo_unitario_centavos)
    on conflict (id) do update set
      custo_medio_centavos = round(
        (v_base * pecas_custo.custo_medio_centavos + new.quantidade * new.custo_unitario_centavos)
        / nullif(v_base + new.quantidade, 0)),
      ultimo_custo_centavos = new.custo_unitario_centavos;
  end if;
  update pecas set estoque_atual = estoque_atual + new.quantidade where id = new.peca_id;
  return new;
end $$;

create or replace function recalcular_totais_os(p_os uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  update ordens_servico o set
    total_servicos_centavos = coalesce((select sum(valor_total_centavos) from os_itens
      where os_id = o.id and tipo = 'servico' and deleted_at is null), 0),
    total_pecas_centavos = coalesce((select sum(valor_total_centavos) from os_itens
      where os_id = o.id and tipo = 'peca' and deleted_at is null), 0)
  where o.id = p_os;
end $$;

create or replace function trg_os_before() returns trigger
language plpgsql security definer set search_path = public as $$
declare
  v_funcao text := coalesce(funcao_atual()::text, '');
  v_user boolean := (pg_trigger_depth() = 1 and auth.uid() is not null);
  v_sub bigint;
begin
  if tg_op = 'INSERT' then
    if v_user then
      new.status := 'orcamento';
      new.total_servicos_centavos := 0;
      new.total_pecas_centavos := 0;
      if v_funcao <> 'admin' and new.desconto_centavos > 0 then
        raise exception 'Informe o desconto depois de lançar os itens';
      end if;
    end if;
    new.criado_por := coalesce(new.criado_por, auth.uid());
  else
    new.numero := old.numero;
    if v_user then
      new.total_servicos_centavos := old.total_servicos_centavos;
      new.total_pecas_centavos := old.total_pecas_centavos;
    end if;

    if new.status is distinct from old.status then
      if not ((old.status::text, new.status::text) in (
        ('orcamento', 'aprovada'), ('orcamento', 'cancelada'),
        ('aprovada', 'em_andamento'), ('aprovada', 'aguardando_peca'), ('aprovada', 'concluida'), ('aprovada', 'cancelada'),
        ('em_andamento', 'aguardando_peca'), ('em_andamento', 'concluida'), ('em_andamento', 'cancelada'),
        ('aguardando_peca', 'em_andamento'), ('aguardando_peca', 'concluida'), ('aguardando_peca', 'cancelada'),
        ('concluida', 'entregue'), ('concluida', 'cancelada'))) then
        raise exception 'Transição de status inválida: % -> %', old.status, new.status;
      end if;
      if v_user and v_funcao = 'mecanico' and new.status in ('aprovada', 'entregue', 'cancelada') then
        raise exception 'Mecânico não pode aprovar, entregar nem cancelar uma OS';
      end if;
      case new.status
        when 'aprovada'  then new.aprovada_em := now();
        when 'concluida' then new.concluida_em := now();
        when 'entregue'  then new.entregue_em := now();
        when 'cancelada' then new.cancelada_em := now();
        else null;
      end case;
    end if;

    if v_user and v_funcao in ('mecanico', 'atendente')
       and new.desconto_centavos is distinct from old.desconto_centavos then
      if v_funcao = 'mecanico' and not parametro_bool(new.oficina_id, 'os.mecanico_pode_dar_desconto') then
        raise exception 'Mecânico não pode alterar o desconto';
      end if;
      v_sub := new.total_servicos_centavos + new.total_pecas_centavos;
      if new.desconto_centavos > v_sub * parametro_num(new.oficina_id, 'os.desconto_maximo_percentual') / 100 then
        raise exception 'Desconto acima do máximo permitido';
      end if;
    end if;
  end if;

  new.total_centavos := greatest(new.total_servicos_centavos + new.total_pecas_centavos - new.desconto_centavos, 0);
  return new;
end $$;

create or replace function reservar_pecas_os(p_os uuid) returns void
language plpgsql security definer set search_path = public as $$
declare r record; v_diff numeric; v_disp numeric; v_oficina uuid;
begin
  select oficina_id into v_oficina from ordens_servico where id = p_os;
  if not parametro_bool(v_oficina, 'estoque.reservar_ao_aprovar') then return; end if;
  for r in
    select i.id, i.peca_id, i.quantidade, i.reservado_qtd, (i.deleted_at is not null) as excluido
    from os_itens i
    where i.os_id = p_os and i.tipo = 'peca' and i.peca_id is not null
  loop
    v_diff := (case when r.excluido then 0 else r.quantidade end) - r.reservado_qtd;
    if v_diff <> 0 then
      select estoque_atual - estoque_reservado into v_disp from pecas where id = r.peca_id for update;
      update pecas set estoque_reservado = estoque_reservado + v_diff where id = r.peca_id;
      update os_itens set reservado_qtd = reservado_qtd + v_diff,
                          aguardando_peca = (v_diff > 0 and v_disp < v_diff)
      where id = r.id;
    end if;
  end loop;
end $$;

create or replace function liberar_reservas_os(p_os uuid) returns void
language plpgsql security definer set search_path = public as $$
declare r record;
begin
  for r in select id, peca_id, reservado_qtd from os_itens where os_id = p_os and reservado_qtd > 0 loop
    update pecas set estoque_reservado = estoque_reservado - r.reservado_qtd where id = r.peca_id;
    update os_itens set reservado_qtd = 0, aguardando_peca = false where id = r.id;
  end loop;
end $$;

create or replace function baixar_pecas_os(p_os uuid) returns void
language plpgsql security definer set search_path = public as $$
declare r record;
begin
  perform liberar_reservas_os(p_os);
  for r in
    select i.oficina_id, i.peca_id, i.quantidade, coalesce(c.custo_medio_centavos, 0) as custo
    from os_itens i left join pecas_custo c on c.id = i.peca_id
    where i.os_id = p_os and i.tipo = 'peca' and i.peca_id is not null and i.deleted_at is null
  loop
    insert into movimentos_estoque (oficina_id, peca_id, tipo, quantidade, custo_unitario_centavos, os_id, observacao)
    values (r.oficina_id, r.peca_id, 'saida', -r.quantidade, r.custo, p_os, 'Baixa por conclusão da OS');
  end loop;
end $$;

create or replace function devolver_pecas_os(p_os uuid) returns void
language plpgsql security definer set search_path = public as $$
declare r record;
begin
  for r in
    select i.oficina_id, i.peca_id, i.quantidade, coalesce(c.custo_medio_centavos, 0) as custo
    from os_itens i left join pecas_custo c on c.id = i.peca_id
    where i.os_id = p_os and i.tipo = 'peca' and i.peca_id is not null and i.deleted_at is null
  loop
    insert into movimentos_estoque (oficina_id, peca_id, tipo, quantidade, custo_unitario_centavos, os_id, observacao)
    values (r.oficina_id, r.peca_id, 'devolucao', r.quantidade, r.custo, p_os, 'Devolução por cancelamento da OS');
  end loop;
end $$;

create or replace function trg_os_after() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.status is distinct from old.status then
    if new.status = 'aprovada' then
      perform reservar_pecas_os(new.id);
    elsif new.status = 'concluida' then
      perform baixar_pecas_os(new.id);
      if parametro_texto(new.oficina_id, 'comissao.gatilho') = 'ao_concluir' then
        perform gerar_comissoes_os(new.id, null, 1);
      end if;
    elsif new.status = 'cancelada' then
      if old.status = 'concluida' then
        perform devolver_pecas_os(new.id);
        insert into comissoes (oficina_id, beneficiario_mecanico_id, beneficiario_usuario_id, os_id, os_item_id,
                               venda_id, recebimento_id, tipo_registro, gatilho, base_centavos, percentual,
                               fixo_centavos, valor_centavos, regra, status, competencia)
        select c.oficina_id, c.beneficiario_mecanico_id, c.beneficiario_usuario_id, c.os_id, c.os_item_id,
               c.venda_id, null, 'estorno', c.gatilho, -c.base_centavos, c.percentual,
               -c.fixo_centavos, -c.valor_centavos, c.regra, 'pendente', current_date
        from comissoes c
        where c.os_id = new.id and c.recebimento_id is null and c.tipo_registro = 'geracao'
          and not exists (select 1 from comissoes e
                          where e.os_id = new.id and e.recebimento_id is null and e.tipo_registro = 'estorno');
      else
        perform liberar_reservas_os(new.id);
      end if;
    end if;
  end if;
  return new;
end $$;

create or replace function trg_os_itens_before() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if pg_trigger_depth() = 1 and auth.uid() is not null and funcao_atual() = 'mecanico' then
    if (tg_op = 'INSERT' and new.desconto_centavos > 0)
       or (tg_op = 'UPDATE' and new.desconto_centavos is distinct from old.desconto_centavos) then
      if not parametro_bool(new.oficina_id, 'os.mecanico_pode_dar_desconto') then
        raise exception 'Mecânico não pode alterar o desconto';
      end if;
    end if;
  end if;
  return new;
end $$;

create or replace function trg_os_itens_after() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if tg_op = 'INSERT' and new.tipo = 'peca' and new.peca_id is not null then
    insert into os_itens_custo (id, oficina_id, custo_unitario_centavos)
    select new.id, new.oficina_id, coalesce((select custo_medio_centavos from pecas_custo where id = new.peca_id), 0)
    on conflict (id) do nothing;
  end if;
  if tg_op = 'UPDATE' and row(new.tipo, new.peca_id, new.quantidade, new.valor_unitario_centavos, new.desconto_centavos, new.deleted_at)
                          is not distinct from row(old.tipo, old.peca_id, old.quantidade, old.valor_unitario_centavos, old.desconto_centavos, old.deleted_at) then
    return new;
  end if;
  perform recalcular_totais_os(new.os_id);
  if (select status from ordens_servico where id = new.os_id) in ('aprovada', 'em_andamento', 'aguardando_peca') then
    perform reservar_pecas_os(new.os_id);
  end if;
  return new;
end $$;

create or replace function recalcular_totais_venda(p_venda uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  update vendas v set subtotal_centavos = coalesce(
    (select sum(valor_total_centavos) from venda_itens where venda_id = v.id and deleted_at is null), 0)
  where v.id = p_venda;
end $$;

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
    raise exception 'A soma dos pagamentos (%) difere do total da venda (%)', v_pago, v_total;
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

create or replace function trg_vendas_before() returns trigger
language plpgsql security definer set search_path = public as $$
declare
  v_funcao text := coalesce(funcao_atual()::text, '');
  v_user boolean := (pg_trigger_depth() = 1 and auth.uid() is not null);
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
      if not ((old.status::text, new.status::text) in (
        ('aberta', 'concluida'), ('aberta', 'cancelada'), ('concluida', 'cancelada'))) then
        raise exception 'Transição de status inválida: % -> %', old.status, new.status;
      end if;
      if new.status = 'concluida' then
        perform validar_conclusao_venda(new);
        new.concluida_em := now();
      elsif new.status = 'cancelada' and old.status = 'concluida'
            and exists (select 1 from venda_devolucoes where venda_id = new.id and deleted_at is null) then
        raise exception 'Venda com devoluções não pode ser cancelada';
      end if;
    elsif v_user and old.status <> 'aberta'
          and (new.cliente_id, new.desconto_centavos) is distinct from (old.cliente_id, old.desconto_centavos) then
      raise exception 'Venda concluída não pode ser alterada';
    end if;
    if v_user and v_funcao in ('mecanico', 'atendente')
       and new.desconto_centavos is distinct from old.desconto_centavos
       and new.desconto_centavos > new.subtotal_centavos * parametro_num(new.oficina_id, 'venda.desconto_maximo_percentual') / 100 then
      raise exception 'Desconto acima do máximo permitido';
    end if;
  end if;
  new.total_centavos := greatest(new.subtotal_centavos - new.desconto_centavos, 0);
  return new;
end $$;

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
    elsif new.status = 'cancelada' and old.status = 'concluida' then
      insert into movimentos_estoque (oficina_id, peca_id, tipo, quantidade, custo_unitario_centavos, venda_id, observacao)
      select vi.oficina_id, vi.peca_id, 'devolucao', vi.quantidade, vic.custo_unitario_centavos, new.id, 'Cancelamento de venda'
      from venda_itens vi join venda_itens_custo vic on vic.id = vi.id
      where vi.venda_id = new.id and vi.deleted_at is null;
      update recebimentos set status = 'estornado'
       where venda_id = new.id and status in ('recebido', 'pendente') and deleted_at is null;
    end if;
  end if;
  return new;
end $$;

create or replace function trg_venda_itens_before() returns trigger
language plpgsql security definer set search_path = public as $$
declare v_status status_venda; v_preco bigint;
begin
  if pg_trigger_depth() = 1 and auth.uid() is not null then
    select status into v_status from vendas where id = new.venda_id;
    if v_status is distinct from 'aberta' then
      raise exception 'Só é possível alterar itens de venda aberta';
    end if;
    if funcao_atual() <> 'admin'
       and not parametro_bool(new.oficina_id, 'venda.vendedor_pode_alterar_preco') then
      select preco_venda_centavos into v_preco from pecas where id = new.peca_id;
      if new.preco_unitario_centavos is distinct from v_preco then
        raise exception 'Preço diferente do cadastro: só o admin pode alterar';
      end if;
    end if;
  end if;
  return new;
end $$;

create or replace function trg_venda_itens_after() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if tg_op = 'UPDATE' and row(new.quantidade, new.preco_unitario_centavos, new.desconto_centavos, new.deleted_at)
                          is not distinct from row(old.quantidade, old.preco_unitario_centavos, old.desconto_centavos, old.deleted_at) then
    return new;
  end if;
  perform recalcular_totais_venda(new.venda_id);
  return new;
end $$;

create or replace function trg_devolucao_itens_after() returns trigger
language plpgsql security definer set search_path = public as $$
declare
  v_item venda_itens%rowtype; v_venda vendas%rowtype; v_ja numeric;
  v_valor bigint; v_fracao numeric; v_conta uuid; v_custo bigint;
begin
  select * into v_item from venda_itens where id = new.venda_item_id;
  select * into v_venda from vendas where id = v_item.venda_id;
  if v_venda.status <> 'concluida' then
    raise exception 'Só é possível devolver itens de venda concluída';
  end if;
  select coalesce(sum(quantidade), 0) into v_ja from venda_devolucao_itens
   where venda_item_id = new.venda_item_id and deleted_at is null and id <> new.id;
  if v_ja + new.quantidade > v_item.quantidade then
    raise exception 'Quantidade devolvida excede a quantidade vendida';
  end if;

  select custo_unitario_centavos into v_custo from venda_itens_custo where id = v_item.id;
  insert into movimentos_estoque (oficina_id, peca_id, tipo, quantidade, custo_unitario_centavos, venda_id, observacao)
  values (new.oficina_id, v_item.peca_id, 'devolucao', new.quantidade, v_custo, v_venda.id, 'Devolução de venda');

  v_valor := round(v_item.valor_total_centavos * new.quantidade / v_item.quantidade
             * (case when v_venda.subtotal_centavos > 0 then v_venda.total_centavos::numeric / v_venda.subtotal_centavos else 1 end));
  if v_valor > 0 then
    v_conta := conta_caixa(new.oficina_id);
    if v_conta is null then raise exception 'Nenhuma conta de caixa ativa'; end if;
    insert into lancamentos (oficina_id, tipo, conta_id, categoria, descricao, valor_centavos,
                             data_prevista, data_realizada, origem, origem_id)
    values (new.oficina_id, 'saida', v_conta, 'devolucao_venda', 'Devolução da venda ' || coalesce(v_venda.numero::text, v_venda.codigo_curto),
            v_valor, current_date, current_date, 'devolucao_venda', new.id)
    on conflict (origem, origem_id) where origem_id is not null do nothing;
  end if;

  if v_venda.total_centavos > 0 and parametro_bool(new.oficina_id, 'comissao.estornar_ao_cancelar') then
    v_fracao := v_valor::numeric / v_venda.total_centavos;
    insert into comissoes (oficina_id, beneficiario_mecanico_id, beneficiario_usuario_id, os_id, os_item_id,
                           venda_id, recebimento_id, tipo_registro, gatilho, base_centavos, percentual,
                           fixo_centavos, valor_centavos, regra, status, competencia)
    select c.oficina_id, c.beneficiario_mecanico_id, c.beneficiario_usuario_id, c.os_id, c.os_item_id,
           c.venda_id, c.recebimento_id, 'estorno', 'devolucao', -round(c.base_centavos * v_fracao), c.percentual,
           0, -round(c.valor_centavos * v_fracao), c.regra, 'pendente', current_date
    from comissoes c
    where c.venda_id = v_venda.id and c.tipo_registro = 'geracao' and c.valor_centavos <> 0;
  end if;
  return new;
end $$;

create or replace function gerar_comissoes_os(p_os uuid, p_rec uuid, p_fracao numeric) returns void
language plpgsql security definer set search_path = public as $$
declare
  o ordens_servico%rowtype; r record;
  v_incluir boolean; v_base_desc text; v_gatilho text; v_fator numeric := 1;
  v_status status_comissao; v_perc numeric; v_base bigint; v_fixo bigint; v_valor bigint;
begin
  select * into o from ordens_servico where id = p_os;
  v_incluir   := parametro_bool(o.oficina_id, 'comissao.incluir_pecas');
  v_base_desc := parametro_texto(o.oficina_id, 'comissao.base_desconto');
  v_gatilho   := parametro_texto(o.oficina_id, 'comissao.gatilho');
  v_status    := (case when parametro_bool(o.oficina_id, 'comissao.aprovacao_obrigatoria')
                       then 'pendente' else 'aprovada' end)::status_comissao;
  if v_base_desc = 'apos' and (o.total_servicos_centavos + o.total_pecas_centavos) > 0 then
    v_fator := 1 - o.desconto_centavos::numeric / (o.total_servicos_centavos + o.total_pecas_centavos);
  end if;

  for r in
    select i.id as item_id, i.tipo, i.valor_total_centavos, i.comissao_percentual,
           cr.mecanico_id, cr.percentual_mao_obra, cr.percentual_pecas, cr.valor_fixo_servico_centavos
    from os_itens i
    join comissao_regras cr
      on cr.mecanico_id = coalesce(i.mecanico_id, o.mecanico_responsavel_id) and cr.deleted_at is null
    where i.os_id = p_os and i.deleted_at is null and (i.tipo = 'servico' or v_incluir)
  loop
    v_perc  := coalesce(r.comissao_percentual,
                        case when r.tipo = 'servico' then r.percentual_mao_obra else r.percentual_pecas end);
    v_base  := round(r.valor_total_centavos * v_fator);
    v_fixo  := case when r.tipo = 'servico' then round(r.valor_fixo_servico_centavos * p_fracao) else 0 end;
    v_valor := round(v_base * v_perc / 100 * p_fracao) + v_fixo;
    if v_valor <> 0 then
      insert into comissoes (oficina_id, beneficiario_mecanico_id, os_id, os_item_id, recebimento_id,
                             tipo_registro, gatilho, base_centavos, percentual, fixo_centavos, valor_centavos,
                             regra, status)
      values (o.oficina_id, r.mecanico_id, o.id, r.item_id, p_rec, 'geracao', v_gatilho, v_base, v_perc, v_fixo, v_valor,
              jsonb_build_object('gatilho', v_gatilho, 'base_desconto', v_base_desc, 'incluir_pecas', v_incluir,
                                 'fator_desconto', v_fator, 'fracao', p_fracao, 'tipo_item', r.tipo),
              v_status)
      on conflict (os_item_id, (coalesce(recebimento_id, '00000000-0000-0000-0000-000000000000'::uuid)))
        where tipo_registro = 'geracao' and os_item_id is not null
      do nothing;
    end if;
  end loop;
end $$;

create or replace function gerar_comissao_venda(p_venda uuid, p_rec uuid, p_fracao numeric) returns void
language plpgsql security definer set search_path = public as $$
declare
  v vendas%rowtype; v_perc numeric; v_tipo text; v_base bigint; v_valor bigint; v_status status_comissao;
begin
  select * into v from vendas where id = p_venda;
  v_perc := parametro_num(v.oficina_id, 'venda.comissao_vendedor_percentual');
  if v_perc <= 0 or v.vendedor_id is null then return; end if;
  v_tipo := parametro_texto(v.oficina_id, 'venda.comissao_vendedor_base');
  if v_tipo = 'margem' then
    select greatest(v.total_centavos - coalesce(sum(round(vi.quantidade * c.custo_unitario_centavos)), 0), 0)::bigint
      into v_base
      from venda_itens vi join venda_itens_custo c on c.id = vi.id
     where vi.venda_id = v.id and vi.deleted_at is null;
  else
    v_base := v.total_centavos;
  end if;
  v_valor := round(v_base * v_perc / 100 * p_fracao);
  v_status := (case when parametro_bool(v.oficina_id, 'comissao.aprovacao_obrigatoria')
                    then 'pendente' else 'aprovada' end)::status_comissao;
  if v_valor <> 0 then
    insert into comissoes (oficina_id, beneficiario_usuario_id, venda_id, recebimento_id, tipo_registro, gatilho,
                           base_centavos, percentual, valor_centavos, regra, status)
    values (v.oficina_id, v.vendedor_id, v.id, p_rec, 'geracao', 'ao_receber', v_base, v_perc, v_valor,
            jsonb_build_object('base', v_tipo, 'fracao', p_fracao), v_status)
    on conflict (venda_id, (coalesce(recebimento_id, '00000000-0000-0000-0000-000000000000'::uuid)))
      where tipo_registro = 'geracao' and os_item_id is null
    do nothing;
  end if;
end $$;

create or replace function estornar_comissoes_recebimento(p_rec uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  insert into comissoes (oficina_id, beneficiario_mecanico_id, beneficiario_usuario_id, os_id, os_item_id,
                         venda_id, recebimento_id, tipo_registro, gatilho, base_centavos, percentual,
                         fixo_centavos, valor_centavos, regra, status, competencia)
  select c.oficina_id, c.beneficiario_mecanico_id, c.beneficiario_usuario_id, c.os_id, c.os_item_id,
         c.venda_id, c.recebimento_id, 'estorno', c.gatilho, -c.base_centavos, c.percentual,
         -c.fixo_centavos, -c.valor_centavos, c.regra, 'pendente', current_date
  from comissoes c
  where c.recebimento_id = p_rec and c.tipo_registro = 'geracao'
    and not exists (select 1 from comissoes e
                    where e.recebimento_id = p_rec and e.tipo_registro = 'estorno'
                      and e.gatilho is distinct from 'devolucao');
end $$;

create or replace function trg_receb_before() returns trigger
language plpgsql security definer set search_path = public as $$
declare v_cliente uuid; v_limite numeric; v_aberto numeric;
begin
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
  if new.conta_id is null then new.conta_id := conta_caixa(new.oficina_id); end if;
  if new.status = 'recebido' then
    new.data_recebimento := coalesce(new.data_recebimento, current_date);
  end if;

  if new.forma = 'fiado' and new.status = 'pendente' then
    if not parametro_bool(new.oficina_id, 'financeiro.permitir_fiado') then
      raise exception 'Fiado não está habilitado nesta oficina';
    end if;
    select coalesce(o.cliente_id, v.cliente_id) into v_cliente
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
         and r.id <> new.id and coalesce(o.cliente_id, v.cliente_id) = v_cliente;
      if v_aberto + new.valor_centavos > v_limite then
        raise exception 'Limite de fiado do cliente excedido';
      end if;
    end if;
  end if;
  return new;
end $$;

create or replace function processar_recebimento(p_rec uuid) returns void
language plpgsql security definer set search_path = public as $$
declare r recebimentos%rowtype; v_status status_venda; v_total bigint; v_conta uuid;
begin
  select * into r from recebimentos where id = p_rec;
  if r.venda_id is not null then
    select status, total_centavos into v_status, v_total from vendas where id = r.venda_id;
    if v_status is distinct from 'concluida' then return; end if;
  else
    select total_centavos into v_total from ordens_servico where id = r.os_id;
  end if;
  v_conta := coalesce(r.conta_id, conta_caixa(r.oficina_id));
  if v_conta is null then raise exception 'Nenhuma conta de caixa ativa'; end if;

  insert into lancamentos (oficina_id, tipo, conta_id, categoria, descricao, valor_centavos,
                           data_prevista, data_realizada, origem, origem_id)
  values (r.oficina_id, 'entrada', v_conta,
          case when r.os_id is not null then 'servicos' else 'vendas_balcao' end,
          'Recebimento (' || r.forma::text || ')', r.valor_centavos - r.taxa_centavos,
          coalesce(r.data_prevista, r.data_recebimento, current_date), coalesce(r.data_recebimento, current_date),
          'recebimento', r.id)
  on conflict (origem, origem_id) where origem_id is not null do nothing;

  if coalesce(v_total, 0) > 0 then
    if r.os_id is not null then
      if parametro_texto(r.oficina_id, 'comissao.gatilho') = 'ao_receber' then
        perform gerar_comissoes_os(r.os_id, r.id, least(1, r.valor_centavos::numeric / v_total));
      end if;
    elsif parametro_bool(r.oficina_id, 'venda.comissao_vendedor') then
      perform gerar_comissao_venda(r.venda_id, r.id, least(1, r.valor_centavos::numeric / v_total));
    end if;
  end if;
end $$;

create or replace function estornar_recebimento(p_rec uuid) returns void
language plpgsql security definer set search_path = public as $$
declare r recebimentos%rowtype; v_lanc lancamentos%rowtype;
begin
  select * into r from recebimentos where id = p_rec;
  select * into v_lanc from lancamentos where origem = 'recebimento' and origem_id = p_rec;
  if found then
    insert into lancamentos (oficina_id, tipo, conta_id, categoria, descricao, valor_centavos,
                             data_prevista, data_realizada, origem, origem_id)
    values (r.oficina_id, 'saida', v_lanc.conta_id, 'estorno', 'Estorno de recebimento',
            v_lanc.valor_centavos, current_date, current_date, 'estorno_recebimento', p_rec)
    on conflict (origem, origem_id) where origem_id is not null do nothing;
  end if;
  if parametro_bool(r.oficina_id, 'comissao.estornar_ao_cancelar') then
    perform estornar_comissoes_recebimento(p_rec);
  end if;
end $$;

create or replace function trg_receb_after() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.status = 'recebido' and (tg_op = 'INSERT' or old.status <> 'recebido') then
    perform processar_recebimento(new.id);
  elsif tg_op = 'UPDATE' and new.status = 'estornado' and old.status = 'recebido' then
    perform estornar_recebimento(new.id);
  end if;
  return new;
end $$;

create or replace function trg_pag_before() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if tg_op = 'UPDATE' and old.status = 'pago' and new.status <> 'pago' then
    raise exception 'Pagamento já baixado não pode ser reaberto';
  end if;
  if new.status = 'pago' then
    new.data_pagamento := coalesce(new.data_pagamento, current_date);
    new.conta_id := coalesce(new.conta_id, conta_caixa(new.oficina_id));
  end if;
  return new;
end $$;

create or replace function trg_pag_after() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.status = 'pago' and (tg_op = 'INSERT' or old.status <> 'pago') then
    if new.conta_id is null then raise exception 'Nenhuma conta de caixa ativa'; end if;
    insert into lancamentos (oficina_id, tipo, conta_id, categoria, descricao, valor_centavos,
                             data_prevista, data_realizada, origem, origem_id)
    values (new.oficina_id, 'saida', new.conta_id, new.categoria, new.descricao, new.valor_centavos,
            coalesce(new.vencimento, new.data_pagamento), new.data_pagamento, 'pagamento', new.id)
    on conflict (origem, origem_id) where origem_id is not null do nothing;
  end if;
  return new;
end $$;

create trigger trg_atribuir_numero before insert on ordens_servico for each row execute function trg_atribuir_numero();
create trigger trg_atribuir_numero before insert on vendas         for each row execute function trg_atribuir_numero();

create trigger trg_usuarios_before before update on usuarios for each row execute function trg_usuarios_before();
create trigger trg_convites_before before insert on convites for each row execute function trg_convites_before();
create trigger trg_parametros_before before insert or update on parametros for each row execute function trg_parametros_before();
create trigger trg_parametros_after  after update on parametros for each row execute function trg_parametros_after();

create trigger trg_pecas_before before insert or update on pecas for each row execute function trg_pecas_before();
create trigger trg_pecas_after  after insert on pecas for each row execute function trg_pecas_after();
create trigger trg_mov_before before insert on movimentos_estoque for each row execute function trg_mov_before();
create trigger trg_mov_after  after insert on movimentos_estoque for each row execute function trg_mov_after();

create trigger trg_os_before before insert or update on ordens_servico for each row execute function trg_os_before();
create trigger trg_os_after  after update of status on ordens_servico for each row execute function trg_os_after();
create trigger trg_os_itens_before before insert or update on os_itens for each row execute function trg_os_itens_before();
create trigger trg_os_itens_after  after insert or update on os_itens for each row execute function trg_os_itens_after();

create trigger trg_vendas_before before insert or update on vendas for each row execute function trg_vendas_before();
create trigger trg_vendas_after  after update of status on vendas for each row execute function trg_vendas_after();
create trigger trg_venda_itens_before before insert or update on venda_itens for each row execute function trg_venda_itens_before();
create trigger trg_venda_itens_after  after insert or update on venda_itens for each row execute function trg_venda_itens_after();
create trigger trg_devolucao_itens_after after insert on venda_devolucao_itens for each row execute function trg_devolucao_itens_after();

create trigger trg_receb_before before insert or update on recebimentos for each row execute function trg_receb_before();
create trigger trg_receb_after  after insert or update of status on recebimentos for each row execute function trg_receb_after();
create trigger trg_pag_before before insert or update on pagamentos for each row execute function trg_pag_before();
create trigger trg_pag_after  after insert or update of status on pagamentos for each row execute function trg_pag_after();

do $$
declare t text;
begin
  for t in
    select c.table_name from information_schema.columns c
    join information_schema.tables tb on tb.table_schema = c.table_schema and tb.table_name = c.table_name
    where c.table_schema = 'public' and c.column_name = 'updated_at' and tb.table_type = 'BASE TABLE'
  loop
    execute format('create trigger trg_updated_at before insert or update on %I for each row execute function trg_set_updated_at()', t);
    if exists (select 1 from information_schema.columns
               where table_schema = 'public' and table_name = t and column_name = 'oficina_id') then
      execute format('create index %I on %I (oficina_id, updated_at)', t || '_sync_idx', t);
    end if;
  end loop;
end $$;

create index os_cliente_idx      on ordens_servico (cliente_id);
create index os_veiculo_idx      on ordens_servico (veiculo_id);
create index os_status_idx       on ordens_servico (oficina_id, status);
create index os_itens_os_idx     on os_itens (os_id);
create index venda_itens_venda_idx on venda_itens (venda_id);
create index receb_os_idx        on recebimentos (os_id);
create index receb_venda_idx     on recebimentos (venda_id);
create index mov_peca_idx        on movimentos_estoque (peca_id);
create index lanc_conta_data_idx on lancamentos (conta_id, data_realizada);
create index comissoes_mec_idx   on comissoes (beneficiario_mecanico_id, status);
create index comissoes_usu_idx   on comissoes (beneficiario_usuario_id, status);
create index veiculos_cliente_idx on veiculos (cliente_id);

