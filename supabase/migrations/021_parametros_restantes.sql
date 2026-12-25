-- 021_parametros_restantes
-- Base: migrações 001 a 020. Faz valer os parâmetros que ainda não tinham efeito:
--
--  1. os.exigir_aprovacao_orcamento: desligado, a OS pode ir de orçamento direto para em andamento.
--  2. venda.mecanico_pode_vender: ligado, o mecânico também grava os recebimentos da própria venda.
--     Cancelar e devolver vendas continuam só com o admin e o atendente.
--  3. lembrete.revisao_*: guarda quando o cliente foi avisado da revisão.
--  4. usuario.prazo_envio_pendentes_dias: o app descobre que o usuário foi desativado, entrega o que
--     faltava enviar, e o admin aprova (agora gravando de verdade) ou descarta.

-- ---------------------------------------------------------------- 1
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

create or replace function trg_os_after() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if coalesce(current_setting('app.desfazer', true), '') = '1' then return new; end if;
  if new.status is distinct from old.status then
    if new.status = 'aprovada' or (old.status = 'orcamento' and new.status = 'em_andamento') then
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

-- ---------------------------------------------------------------- 2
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

  insert into recebimentos (id, oficina_id, venda_id, forma, valor_centavos, parcelas, status)
  select r.id, v_oficina, v_id, r.forma, r.valor_centavos, coalesce(r.parcelas, 1), r.status
  from jsonb_to_recordset(coalesce(p_venda -> 'recebimentos', '[]')) as r(
    id uuid, forma forma_pagamento, valor_centavos bigint, parcelas int, status status_recebimento);

  update vendas set status = 'concluida' where id = v_id;
  return v_id;
end $$;

-- As regras de admin e atendente (recebimentos_balcao) continuam como estão.
create policy recebimentos_venda_select on recebimentos for select
  using (oficina_id = oficina_atual() and venda_id is not null and pode_vender());
create policy recebimentos_venda_insert on recebimentos for insert
  with check (oficina_id = oficina_atual() and os_id is null and pode_vender()
              and exists (select 1 from vendas v
                          where v.id = venda_id and v.status = 'aberta' and v.vendedor_id = auth.uid()));

do $$
declare t text;
begin
  foreach t in array array['venda_devolucoes', 'venda_devolucao_itens'] loop
    execute format('drop policy %1$s_insert on %1$I', t);
    execute format('drop policy %1$s_update on %1$I', t);
    execute format($f$create policy %1$s_insert on %1$I for insert
      with check (oficina_id = oficina_atual() and funcao_atual() in ('admin', 'atendente'))$f$, t);
    execute format($f$create policy %1$s_update on %1$I for update
      using (oficina_id = oficina_atual() and funcao_atual() in ('admin', 'atendente'))
      with check (oficina_id = oficina_atual())$f$, t);
  end loop;
end $$;

-- ---------------------------------------------------------------- 3
alter table veiculos add column lembrete_revisao_em timestamptz;
comment on column veiculos.lembrete_revisao_em is 'Quando o cliente foi avisado da revisão pela última vez';

-- ---------------------------------------------------------------- 4
alter table alteracoes_em_revisao drop constraint alteracoes_em_revisao_operacao_check;
alter table alteracoes_em_revisao add constraint alteracoes_em_revisao_operacao_check
  check (operacao in ('insert', 'update', 'delete', 'rpc'));
-- Identifica a alteração no aparelho: reenviar depois de uma queda de internet não duplica.
alter table alteracoes_em_revisao add column chave_envio text;
create unique index alteracoes_envio_uq on alteracoes_em_revisao (usuario_id, chave_envio);

-- Quem foi desativado não enxerga mais nada pela RLS; esta função diz ao app o que aconteceu.
create or replace function minha_situacao() returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object(
    'ativo', u.ativo and u.deleted_at is null,
    'nome', u.nome,
    'oficina', o.nome,
    'prazo_ate', u.desativado_em
      + make_interval(secs => 86400 * parametro_num(u.oficina_id, 'usuario.prazo_envio_pendentes_dias')::float8))
  from usuarios u join oficinas o on o.id = u.oficina_id
  where u.id = auth.uid()
$$;
revoke all on function minha_situacao() from public, anon;
grant execute on function minha_situacao() to authenticated;

-- O que um usuário desativado pode deixar para revisão. Usuários, parâmetros e convites ficam de fora.
create or replace function _pode_revisar(p_funcao funcao_usuario, p_tabela text, p_operacao text, p_dados jsonb)
returns boolean language sql immutable set search_path = public as $$
  select case
    when p_operacao = 'rpc' then coalesce(p_dados ->> 'funcao' = 'registrar_venda', false)
    when p_operacao not in ('insert', 'update') then false
    when p_tabela in ('clientes', 'veiculos', 'veiculo_atributos', 'ordens_servico', 'os_itens', 'pecas',
                      'movimentos_estoque', 'fornecedores', 'vendas', 'venda_itens', 'venda_devolucoes',
                      'venda_devolucao_itens', 'recebimentos') then true
    else p_funcao = 'admin' and p_tabela in ('pagamentos', 'categorias_despesa', 'fechamentos_caixa',
                                             'mecanicos', 'comissao_regras')
  end
$$;
revoke all on function _pode_revisar(funcao_usuario, text, text, jsonb) from public, anon, authenticated;

create or replace function enviar_alteracoes_pendentes(p_alteracoes jsonb) returns int
language plpgsql security definer set search_path = public as $$
declare u usuarios%rowtype; v_dias numeric; v_qtd int := 0; a jsonb; v_ok boolean;
begin
  select * into u from usuarios where id = auth.uid();
  if not found then raise exception 'Usuário desconhecido'; end if;
  if u.ativo then raise exception 'Usuário ativo: sincronize normalmente'; end if;
  v_dias := parametro_num(u.oficina_id, 'usuario.prazo_envio_pendentes_dias');
  if u.desativado_em is null or u.desativado_em + make_interval(secs => 86400 * v_dias::float8) < now() then
    raise exception 'O prazo para enviar alterações pendentes terminou';
  end if;
  for a in select * from jsonb_array_elements(p_alteracoes) loop
    v_ok := _pode_revisar(u.funcao, a ->> 'tabela', coalesce(a ->> 'operacao', 'update'), a -> 'dados');
    insert into alteracoes_em_revisao (oficina_id, usuario_id, tabela, registro_id, operacao, dados, chave_envio,
                                       status, motivo)
    values (u.oficina_id, u.id, a ->> 'tabela', nullif(a ->> 'registro_id', '')::uuid,
            coalesce(a ->> 'operacao', 'update'), coalesce(a -> 'dados', '{}'::jsonb), a ->> 'chave',
            case when v_ok then 'pendente' else 'descartada' end,
            case when not v_ok then 'Este tipo de alteração não pode ser aproveitado' end)
    on conflict (usuario_id, chave_envio) do nothing;
    if v_ok then v_qtd := v_qtd + 1; end if;
  end loop;
  return v_qtd;
end $$;

-- Aprovar grava a alteração com as mesmas travas de uma gravação feita pelo admin. Se alguma recusar,
-- a alteração continua pendente.
create or replace function resolver_alteracao(p_id uuid, p_status text, p_motivo text default null) returns void
language plpgsql security definer set search_path = public as $$
declare
  r alteracoes_em_revisao%rowtype; v_oficina uuid := oficina_atual();
  v_dados jsonb; v_cols text; v_autor text; v_qtd int;
begin
  if funcao_atual() is distinct from 'admin' then raise exception 'Somente o admin revisa alterações'; end if;
  if p_status not in ('aprovada', 'descartada') then raise exception 'Status inválido'; end if;
  select * into r from alteracoes_em_revisao
   where id = p_id and oficina_id = v_oficina and status = 'pendente' and deleted_at is null for update;
  if not found then raise exception 'Alteração não encontrada ou já resolvida'; end if;

  if p_status = 'aprovada' then
    if not _pode_revisar((select funcao from usuarios where id = r.usuario_id), r.tabela, r.operacao, r.dados) then
      raise exception 'Este tipo de alteração não pode ser aproveitado';
    end if;
    if r.operacao = 'rpc' then
      perform registrar_venda((r.dados -> 'params' -> 'p_venda') || jsonb_build_object('vendedor_id', r.usuario_id));
    else
      v_dados := r.dados - array['id', 'oficina_id', 'created_at', 'updated_at', 'numero'];
      if r.operacao = 'insert' then
        v_dados := v_dados || jsonb_build_object('id', r.registro_id, 'oficina_id', v_oficina);
        -- Quem fez continua sendo o autor, e não o admin que aprovou.
        foreach v_autor in array array['criado_por', 'vendedor_id'] loop
          if exists (select 1 from information_schema.columns
                     where table_schema = 'public' and table_name = r.tabela and column_name = v_autor) then
            v_dados := v_dados || jsonb_build_object(v_autor, r.usuario_id);
          end if;
        end loop;
      end if;
      select string_agg(quote_ident(c.column_name), ', ') into v_cols
        from information_schema.columns c
       where c.table_schema = 'public' and c.table_name = r.tabela and c.is_generated = 'NEVER'
         and v_dados ? c.column_name;
      if v_cols is null then raise exception 'Alteração sem dados'; end if;
      if r.operacao = 'insert' then
        execute format('insert into public.%1$I (%2$s) select %2$s from jsonb_populate_record(null::public.%1$I, $1)
                        on conflict (id) do nothing', r.tabela, v_cols) using v_dados;
      else
        execute format('update public.%1$I set (%2$s) = (select %2$s from jsonb_populate_record(null::public.%1$I, $1))
                        where id = $2 and oficina_id = $3', r.tabela, v_cols)
          using v_dados, r.registro_id, v_oficina;
        get diagnostics v_qtd = row_count;
        if v_qtd = 0 then raise exception 'O registro desta alteração não existe mais'; end if;
      end if;
    end if;
  end if;

  update alteracoes_em_revisao
     set status = p_status, motivo = p_motivo, revisado_por = auth.uid(), revisado_em = now()
   where id = p_id;
end $$;
