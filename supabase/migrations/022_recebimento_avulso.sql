-- 022: recebimento avulso (sem OS nem venda), único ou parcelado.
-- Cada parcela é um recebimento próprio, com a data prevista dela.

alter table recebimentos
  add column cliente_id uuid references clientes (id),
  add column descricao text,
  add column parcela_numero int,
  add column parcelas_total int;

alter table recebimentos drop constraint receb_uma_origem;
alter table recebimentos add constraint receb_uma_origem check (
  num_nonnulls(os_id, venda_id) = 1 and cliente_id is null
  or num_nonnulls(os_id, venda_id) = 0 and btrim(coalesce(descricao, '')) <> '');
alter table recebimentos add constraint receb_parcela check (
  parcela_numero is null and parcelas_total is null
  or coalesce(parcela_numero >= 1 and parcela_numero <= parcelas_total, false));

-- O cliente também precisa ser da mesma oficina.
drop trigger trg_00_mesma_oficina on recebimentos;
create trigger trg_00_mesma_oficina before insert or update on recebimentos
  for each row execute function trg_mesma_oficina(
    'cliente_id', 'clientes', 'conta_id', 'contas_financeiras', 'os_id', 'ordens_servico', 'venda_id', 'vendas');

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
  -- Um recebimento não troca de tipo: sair da OS ou da venda escaparia da conferência do saldo.
  if tg_op = 'UPDATE' and (new.os_id is null and new.venda_id is null) <> (old.os_id is null and old.venda_id is null) then
    raise exception 'O vínculo do recebimento com a OS ou a venda não pode ser alterado';
  end if;
  if new.conta_id is null then new.conta_id := conta_caixa(new.oficina_id); end if;
  if new.status = 'recebido' then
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
end $$;

create or replace function processar_recebimento(p_rec uuid) returns void
language plpgsql security definer set search_path = public as $$
declare r recebimentos%rowtype; v_status status_venda; v_total bigint; v_conta uuid;
begin
  select * into r from recebimentos where id = p_rec;
  if r.venda_id is not null then
    select status, total_centavos into v_status, v_total from vendas where id = r.venda_id;
    if v_status is distinct from 'concluida' then return; end if;
  elsif r.os_id is not null then
    select total_centavos into v_total from ordens_servico where id = r.os_id;
  end if;
  v_conta := coalesce(r.conta_id, conta_caixa(r.oficina_id));
  if v_conta is null then raise exception 'Nenhuma conta de caixa ativa'; end if;

  insert into lancamentos (oficina_id, tipo, conta_id, categoria, descricao, valor_centavos,
                           data_prevista, data_realizada, origem, origem_id)
  values (r.oficina_id, 'entrada', v_conta,
          case when r.os_id is not null then 'servicos'
               when r.venda_id is not null then 'vendas_balcao'
               else 'recebimento_avulso' end,
          case when r.os_id is null and r.venda_id is null
               then r.descricao || case when r.parcelas_total > 1
                                        then ' (' || r.parcela_numero || '/' || r.parcelas_total || ')' else '' end
               else 'Recebimento (' || r.forma::text || ')' end, r.valor_centavos - r.taxa_centavos,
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
