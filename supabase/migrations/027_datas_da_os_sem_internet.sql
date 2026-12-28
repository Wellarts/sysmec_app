-- 027: a OS feita sem internet fica com as datas do aparelho, e não com as do envio.
--  1. Vale para abrir, aprovar, concluir, entregar e cancelar.
--  2. Sem a data (versão antiga do app), vale a hora do servidor.
--  3. Data no futuro ou com mais de 30 dias é ignorada: o relógio do aparelho está errado.
--  4. Fora da mudança de situação, o app não altera essas datas.
-- Estoque e comissão continuam no dia do envio, porque o período pode já ter sido pago.

-- ---------------------------------------------------------------- 1
create function data_do_aparelho(p_quando timestamptz) returns timestamptz
language sql stable set search_path = public as $$
  select case when p_quando between now() - interval '30 days' and now() then p_quando else now() end
$$;
revoke execute on function data_do_aparelho(timestamptz) from public, anon, authenticated;

-- ---------------------------------------------------------------- 2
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
      new.created_at := data_do_aparelho(new.created_at);
      new.aprovada_em := null; new.concluida_em := null; new.entregue_em := null; new.cancelada_em := null;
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
      -- Cada data só entra junto com a mudança de situação dela.
      if not v_desfazer then
        if new.status = old.status or new.status <> 'aprovada'  then new.aprovada_em := old.aprovada_em; end if;
        if new.status = old.status or new.status <> 'concluida' then new.concluida_em := old.concluida_em; end if;
        if new.status = old.status or new.status <> 'entregue'  then new.entregue_em := old.entregue_em; end if;
        if new.status = old.status or new.status <> 'cancelada' then new.cancelada_em := old.cancelada_em; end if;
      end if;
    end if;

    if new.status is distinct from old.status then
      if not v_desfazer
         and not (old.status = 'orcamento' and new.status = 'em_andamento'
                  and not parametro_bool(new.oficina_id, 'os.exigir_aprovacao_orcamento'))
         and not ((old.status::text, new.status::text) in (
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
        when 'aprovada'  then new.aprovada_em := data_do_aparelho(nullif(new.aprovada_em, old.aprovada_em));
        when 'concluida' then new.concluida_em := data_do_aparelho(nullif(new.concluida_em, old.concluida_em));
        when 'entregue'  then new.entregue_em := data_do_aparelho(nullif(new.entregue_em, old.entregue_em));
        when 'cancelada' then new.cancelada_em := data_do_aparelho(nullif(new.cancelada_em, old.cancelada_em));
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
