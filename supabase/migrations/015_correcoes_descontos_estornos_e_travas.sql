-- 015_correcoes_descontos_estornos_e_travas
-- Base: funções do SysMec SP com as migrações 001 a 014 aplicadas.
-- Não altera tabelas nem dados existentes. Só substitui 9 funções e cria 2 auxiliares.
--
--  1. Desconto: o limite passa a somar desconto de item + desconto geral (OS e venda).
--  2. Devolução: abate primeiro o que está pendente (fiado); só sai do caixa o que já entrou.
--  3. Cancelar OS estorna os recebimentos (e, por consequência, as comissões deles).
--  4. Recebimento não pode passar do saldo em aberto da OS ou da venda concluída.
--  5. Itens de OS concluída, entregue ou cancelada ficam travados.

-- ---------------------------------------------------------------- auxiliares

-- Confere o desconto de UM item. O admin não tem limite.
create or replace function _validar_desconto_item(
  p_oficina uuid, p_chave text, p_quantidade numeric, p_unitario bigint, p_desconto bigint) returns void
language plpgsql stable security definer set search_path = public as $$
declare v_limite numeric := parametro_num(p_oficina, p_chave);
begin
  if p_desconto > round(p_quantidade * p_unitario) * v_limite / 100 then
    raise exception 'Desconto do item acima do máximo permitido (% %%)', v_limite;
  end if;
end $$;

-- Confere a soma dos descontos (itens + geral) sobre o valor bruto.
create or replace function _validar_desconto_total(
  p_oficina uuid, p_chave text, p_bruto numeric, p_descontos numeric) returns void
language plpgsql stable security definer set search_path = public as $$
declare v_limite numeric := parametro_num(p_oficina, p_chave);
begin
  if p_descontos > p_bruto * v_limite / 100 then
    raise exception 'Desconto acima do máximo permitido (% %%), somando itens e desconto geral', v_limite;
  end if;
end $$;

revoke all on function _validar_desconto_item(uuid, text, numeric, bigint, bigint) from public, anon, authenticated;
revoke all on function _validar_desconto_total(uuid, text, numeric, numeric) from public, anon, authenticated;

-- ---------------------------------------------------------------- 1 e 5: OS

create or replace function trg_os_before() returns trigger
language plpgsql security definer set search_path = public as $$
declare
  v_funcao text := coalesce(funcao_atual()::text, '');
  v_user boolean := (pg_trigger_depth() = 1 and auth.uid() is not null);
  v_bruto numeric; v_desc_itens numeric;
  v_desfazer boolean := coalesce(current_setting('app.desfazer', true), '') = '1';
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
      if not v_desfazer and not ((old.status::text, new.status::text) in (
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
      if not v_desfazer then
      case new.status
        when 'aprovada'  then new.aprovada_em := now();
        when 'concluida' then new.concluida_em := now();
        when 'entregue'  then new.entregue_em := now();
        when 'cancelada' then new.cancelada_em := now();
        else null;
      end case;
      end if;
    end if;

    if v_user and v_funcao in ('mecanico', 'atendente')
       and new.desconto_centavos is distinct from old.desconto_centavos then
      if v_funcao = 'mecanico' and not parametro_bool(new.oficina_id, 'os.mecanico_pode_dar_desconto') then
        raise exception 'Mecânico não pode alterar o desconto';
      end if;
      select coalesce(sum(round(quantidade * valor_unitario_centavos)), 0), coalesce(sum(desconto_centavos), 0)
        into v_bruto, v_desc_itens
        from os_itens where os_id = new.id and deleted_at is null;
      perform _validar_desconto_total(new.oficina_id, 'os.desconto_maximo_percentual',
                                      v_bruto, v_desc_itens + new.desconto_centavos);
    end if;
  end if;

  new.total_centavos := greatest(new.total_servicos_centavos + new.total_pecas_centavos - new.desconto_centavos, 0);
  return new;
end $$;

create or replace function trg_os_itens_before() returns trigger
language plpgsql security definer set search_path = public as $$
declare v_status status_os;
begin
  if pg_trigger_depth() = 1 and auth.uid() is not null then
    -- Reenvio da sincronização (upsert): o item já existe, então quem decide é o UPDATE.
    if tg_op = 'INSERT' and exists (select 1 from os_itens where id = new.id) then
      return new;
    end if;

    if tg_op = 'INSERT'
       or row(new.os_id, new.tipo, new.peca_id, new.mecanico_id, new.quantidade, new.valor_unitario_centavos,
              new.desconto_centavos, new.comissao_percentual, new.deleted_at)
          is distinct from
          row(old.os_id, old.tipo, old.peca_id, old.mecanico_id, old.quantidade, old.valor_unitario_centavos,
              old.desconto_centavos, old.comissao_percentual, old.deleted_at) then
      -- for update: espera uma conclusão em andamento terminar antes de decidir
      select status into v_status from ordens_servico where id = new.os_id for update;
      if tg_op = 'UPDATE' and new.os_id is distinct from old.os_id then
        raise exception 'Um item não pode mudar de OS';
      end if;
      if v_status in ('concluida', 'entregue', 'cancelada') then
        raise exception 'A OS está % e os itens não podem mudar. Peça ao admin para reabri-la.',
          case v_status when 'concluida' then 'concluída' else v_status::text end;
      end if;
    end if;

    if funcao_atual() = 'mecanico' then
      if (tg_op = 'INSERT' and new.desconto_centavos > 0)
         or (tg_op = 'UPDATE' and new.desconto_centavos is distinct from old.desconto_centavos) then
        if not parametro_bool(new.oficina_id, 'os.mecanico_pode_dar_desconto') then
          raise exception 'Mecânico não pode alterar o desconto';
        end if;
      end if;
    end if;
    if funcao_atual() is distinct from 'admin' and new.deleted_at is null and new.desconto_centavos > 0
       and (tg_op = 'INSERT'
            or row(new.quantidade, new.valor_unitario_centavos, new.desconto_centavos)
               is distinct from row(old.quantidade, old.valor_unitario_centavos, old.desconto_centavos)) then
      perform _validar_desconto_item(new.oficina_id, 'os.desconto_maximo_percentual',
                                     new.quantidade, new.valor_unitario_centavos, new.desconto_centavos);
    end if;
  end if;
  return new;
end $$;

create or replace function trg_os_itens_after() returns trigger
language plpgsql security definer set search_path = public as $$
declare
  v_bruto numeric; v_descontos numeric;
  v_bruto_novo numeric; v_desc_novo numeric; v_bruto_ant numeric := 0; v_desc_ant numeric := 0;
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
  -- Só barra se esta mudança piorou a situação: um desconto que o admin já deu não trava o resto.
  if pg_trigger_depth() = 1 and auth.uid() is not null and funcao_atual() is distinct from 'admin' then
    v_bruto_novo := case when new.deleted_at is null then round(new.quantidade * new.valor_unitario_centavos) else 0 end;
    v_desc_novo  := case when new.deleted_at is null then new.desconto_centavos else 0 end;
    if tg_op = 'UPDATE' and old.deleted_at is null then
      v_bruto_ant := round(old.quantidade * old.valor_unitario_centavos);
      v_desc_ant  := old.desconto_centavos;
    end if;
    if v_desc_novo > v_desc_ant or v_bruto_novo < v_bruto_ant then
      select coalesce(sum(round(quantidade * valor_unitario_centavos)), 0), coalesce(sum(desconto_centavos), 0)
        into v_bruto, v_descontos
        from os_itens where os_id = new.os_id and deleted_at is null;
      select v_descontos + desconto_centavos into v_descontos from ordens_servico where id = new.os_id;
      perform _validar_desconto_total(new.oficina_id, 'os.desconto_maximo_percentual', v_bruto, v_descontos);
    end if;
  end if;
  if (select status from ordens_servico where id = new.os_id) in ('aprovada', 'em_andamento', 'aguardando_peca') then
    perform reservar_pecas_os(new.os_id);
  end if;
  return new;
end $$;

-- ---------------------------------------------------------------- 1: vendas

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
    if funcao_atual() is distinct from 'admin' and new.deleted_at is null and new.desconto_centavos > 0
       and (tg_op = 'INSERT'
            or row(new.quantidade, new.preco_unitario_centavos, new.desconto_centavos)
               is distinct from row(old.quantidade, old.preco_unitario_centavos, old.desconto_centavos)) then
      perform _validar_desconto_item(new.oficina_id, 'venda.desconto_maximo_percentual',
                                     new.quantidade, new.preco_unitario_centavos, new.desconto_centavos);
    end if;
  end if;
  return new;
end $$;

create or replace function trg_venda_itens_after() returns trigger
language plpgsql security definer set search_path = public as $$
declare
  v_bruto numeric; v_descontos numeric;
  v_bruto_novo numeric; v_desc_novo numeric; v_bruto_ant numeric := 0; v_desc_ant numeric := 0;
begin
  if tg_op = 'UPDATE' and row(new.quantidade, new.preco_unitario_centavos, new.desconto_centavos, new.deleted_at)
                          is not distinct from row(old.quantidade, old.preco_unitario_centavos, old.desconto_centavos, old.deleted_at) then
    return new;
  end if;
  perform recalcular_totais_venda(new.venda_id);
  -- Só barra se esta mudança piorou a situação: um desconto que o admin já deu não trava o resto.
  if pg_trigger_depth() = 1 and auth.uid() is not null and funcao_atual() is distinct from 'admin' then
    v_bruto_novo := case when new.deleted_at is null then round(new.quantidade * new.preco_unitario_centavos) else 0 end;
    v_desc_novo  := case when new.deleted_at is null then new.desconto_centavos else 0 end;
    if tg_op = 'UPDATE' and old.deleted_at is null then
      v_bruto_ant := round(old.quantidade * old.preco_unitario_centavos);
      v_desc_ant  := old.desconto_centavos;
    end if;
    if v_desc_novo > v_desc_ant or v_bruto_novo < v_bruto_ant then
      select coalesce(sum(round(quantidade * preco_unitario_centavos)), 0), coalesce(sum(desconto_centavos), 0)
        into v_bruto, v_descontos
        from venda_itens where venda_id = new.venda_id and deleted_at is null;
      select v_descontos + desconto_centavos into v_descontos from vendas where id = new.venda_id;
      perform _validar_desconto_total(new.oficina_id, 'venda.desconto_maximo_percentual', v_bruto, v_descontos);
    end if;
  end if;
  return new;
end $$;

-- ---------------------------------------------------------------- 2: devolução

create or replace function trg_devolucao_itens_after() returns trigger
language plpgsql security definer set search_path = public as $$
declare
  v_item venda_itens%rowtype; v_venda vendas%rowtype; v_ja numeric;
  v_valor bigint; v_fracao numeric; v_conta uuid; v_custo bigint;
  v_saida bigint; v_abate bigint; v_recebido bigint; r record;
begin
  select * into v_item from venda_itens where id = new.venda_item_id;
  select * into v_venda from vendas where id = v_item.venda_id for update;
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

  -- Abate primeiro o que o cliente ainda deve (fiado ou outro pendente).
  v_saida := v_valor;
  for r in select * from recebimentos
            where venda_id = v_venda.id and status = 'pendente' and deleted_at is null
            order by created_at desc, id for update loop
    exit when v_saida <= 0;
    v_abate := least(v_saida, r.valor_centavos);
    if v_abate = r.valor_centavos then
      update recebimentos
         set status = 'estornado', observacao = concat_ws(' | ', observacao, 'Quitado por devolução')
       where id = r.id;
    else
      update recebimentos
         set valor_centavos = r.valor_centavos - v_abate,
             taxa_centavos = floor(r.taxa_centavos::numeric * (r.valor_centavos - v_abate) / r.valor_centavos),
             observacao = concat_ws(' | ', observacao,
               'Abatido R$ ' || replace(to_char(v_abate / 100.0, 'FM999999990.00'), '.', ',') || ' por devolução')
       where id = r.id;
    end if;
    v_saida := v_saida - v_abate;
  end loop;

  -- Só o restante, que já tinha sido recebido, sai do caixa.
  if v_saida > 0 then
    v_conta := conta_caixa(new.oficina_id);
    if v_conta is null then raise exception 'Nenhuma conta de caixa ativa'; end if;
    insert into lancamentos (oficina_id, tipo, conta_id, categoria, descricao, valor_centavos,
                             data_prevista, data_realizada, origem, origem_id)
    values (new.oficina_id, 'saida', v_conta, 'devolucao_venda', 'Devolução da venda ' || coalesce(v_venda.numero::text, v_venda.codigo_curto),
            v_saida, current_date, current_date, 'devolucao_venda', new.id)
    on conflict (origem, origem_id) where origem_id is not null do nothing;
  end if;

  -- A comissão nasce do valor recebido, então o estorno é proporcional ao que saiu do caixa.
  select coalesce(sum(valor_centavos), 0) into v_recebido
    from recebimentos where venda_id = v_venda.id and status = 'recebido' and deleted_at is null;
  if v_saida > 0 and v_recebido > 0 and parametro_bool(new.oficina_id, 'comissao.estornar_ao_cancelar') then
    v_fracao := least(1, v_saida::numeric / v_recebido);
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

-- ---------------------------------------------------------------- 3: cancelar OS

create or replace function trg_os_after() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if coalesce(current_setting('app.desfazer', true), '') = '1' then return new; end if;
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
      -- Dispara o estorno no caixa e as comissões negativas (trg_receb_after).
      update recebimentos set status = 'estornado'
       where os_id = new.id and status in ('recebido', 'pendente') and deleted_at is null;
    end if;
  end if;
  return new;
end $$;

-- ---------------------------------------------------------------- 4: recebimentos

create or replace function trg_receb_before() returns trigger
language plpgsql security definer set search_path = public as $$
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
  if new.conta_id is null then new.conta_id := conta_caixa(new.oficina_id); end if;
  if new.status = 'recebido' then
    new.data_recebimento := coalesce(new.data_recebimento, current_date);
  end if;

  -- Confere o saldo em aberto quando o recebimento é novo ou quando algo relevante muda.
  v_conferir := new.status <> 'estornado' and new.deleted_at is null;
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
