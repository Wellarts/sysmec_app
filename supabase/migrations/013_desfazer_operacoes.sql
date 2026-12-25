-- 013: o administrador pode desfazer as operações (estornos e reaberturas) e tudo fica registrado.

-- Registro de auditoria dos "desfazer"
create table auditoria (
  id uuid primary key default gen_random_uuid(),
  oficina_id uuid not null references oficinas (id),
  usuario_id uuid default auth.uid(),
  acao text not null,
  entidade text not null,
  entidade_id uuid,
  motivo text,
  created_at timestamptz not null default clock_timestamp()
);
create index auditoria_oficina_idx on auditoria (oficina_id, created_at desc);
alter table auditoria enable row level security;
create policy auditoria_admin_leitura on auditoria for select
  using (oficina_id = oficina_atual() and funcao_atual() = 'admin');

create or replace function _exigir_admin() returns void
language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null or funcao_atual() is distinct from 'admin' then
    raise exception 'Somente o administrador pode desfazer operações.';
  end if;
end $$;

create or replace function _auditar(p_acao text, p_entidade text, p_id uuid, p_motivo text) returns void
language sql security definer set search_path = public as $$
  insert into auditoria (oficina_id, acao, entidade, entidade_id, motivo)
  values (oficina_atual(), p_acao, p_entidade, p_id, nullif(trim(p_motivo), ''));
$$;
revoke all on function _exigir_admin() from public, anon;
revoke all on function _auditar(text, text, uuid, text) from public, anon, authenticated;

alter table movimentos_estoque add column if not exists desfeito_em timestamptz;

-- Gatilhos: aceitam as mudanças feitas pelas funções de desfazer
-- (app.desfazer = '1' só existe dentro dessas funções).
create or replace function trg_pag_before() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if tg_op = 'UPDATE' and old.status = 'pago' and new.status <> 'pago'
     and coalesce(current_setting('app.desfazer', true), '') <> '1' then
    raise exception 'Pagamento já baixado não pode ser reaberto';
  end if;
  if new.status = 'pago' then
    new.data_pagamento := coalesce(new.data_pagamento, current_date);
    new.conta_id := coalesce(new.conta_id, conta_caixa(new.oficina_id));
  end if;
  return new;
end $$;

create or replace function trg_os_before() returns trigger
language plpgsql security definer set search_path = public as $$
declare
  v_funcao text := coalesce(funcao_atual()::text, '');
  v_user boolean := (pg_trigger_depth() = 1 and auth.uid() is not null);
  v_sub bigint;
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
      v_sub := new.total_servicos_centavos + new.total_pecas_centavos;
      if new.desconto_centavos > v_sub * parametro_num(new.oficina_id, 'os.desconto_maximo_percentual') / 100 then
        raise exception 'Desconto acima do máximo permitido';
      end if;
    end if;
  end if;

  new.total_centavos := greatest(new.total_servicos_centavos + new.total_pecas_centavos - new.desconto_centavos, 0);
  return new;
end $$;

create or replace function trg_os_after() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  -- desfazer: os efeitos são aplicados pela própria função de desfazer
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
        -- comissões geradas ao concluir (sem recebimento) são estornadas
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

-- Despesa paga -> volta a pendente (e sai do caixa)
create or replace function _desfazer_baixa_pagamento(p_pag uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  perform set_config('app.desfazer', '1', true);
  update pagamentos set status = 'pendente', data_pagamento = null, conta_id = null where id = p_pag;
  update lancamentos set deleted_at = now(), origem_id = null
   where origem = 'pagamento' and origem_id = p_pag and deleted_at is null;
end $$;
revoke all on function _desfazer_baixa_pagamento(uuid) from public, anon, authenticated;

create or replace function estornar_pagamento(p_id uuid, p_motivo text default null) returns void
language plpgsql security definer set search_path = public as $$
declare p pagamentos%rowtype;
begin
  perform _exigir_admin();
  select * into p from pagamentos where id = p_id and oficina_id = oficina_atual() and deleted_at is null for update;
  if not found then raise exception 'Despesa não encontrada.'; end if;
  if p.status <> 'pago' then raise exception 'Só uma despesa já paga pode ser estornada.'; end if;
  if p.origem = 'comissao' then
    raise exception 'Este pagamento é de comissões: reabra o fechamento em Comissões.';
  end if;
  perform _desfazer_baixa_pagamento(p_id);
  perform _auditar('estornar_pagamento', 'pagamentos', p_id, p_motivo);
  perform set_config('app.desfazer', '0', true);
end $$;

-- Compra de peças: tira as peças do estoque e cancela a despesa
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
  perform set_config('app.desfazer', '1', true);
  update pagamentos set status = 'cancelado', deleted_at = now() where id = p_pagamento;
  perform _auditar('desfazer_compra', 'pagamentos', p_pagamento, p_motivo);
  perform set_config('app.desfazer', '0', true);
end $$;

-- Ajuste de estoque lançado à mão: lança o movimento contrário
create or replace function desfazer_movimento(p_mov uuid, p_motivo text default null) returns void
language plpgsql security definer set search_path = public as $$
declare m movimentos_estoque%rowtype;
begin
  perform _exigir_admin();
  select * into m from movimentos_estoque where id = p_mov and oficina_id = oficina_atual() and deleted_at is null for update;
  if not found then raise exception 'Movimento não encontrado.'; end if;
  if m.desfeito_em is not null then raise exception 'Este movimento já foi desfeito.'; end if;
  if m.os_id is not null or m.venda_id is not null or m.pagamento_id is not null then
    raise exception 'Este movimento pertence a uma OS, venda ou compra: desfaça a operação de origem.';
  end if;
  if m.observacao like 'Desfazer%' then raise exception 'Este movimento já é um desfazer.'; end if;
  insert into movimentos_estoque (oficina_id, peca_id, tipo, quantidade, observacao)
  values (m.oficina_id, m.peca_id, 'ajuste', -m.quantidade, 'Desfazer movimento de estoque');
  update movimentos_estoque set desfeito_em = now() where id = p_mov;
  perform _auditar('desfazer_movimento', 'movimentos_estoque', p_mov, p_motivo);
end $$;

-- Ordem de serviço: desfazer entrega, conclusão ou cancelamento
create or replace function reabrir_os(p_os uuid, p_motivo text default null) returns text
language plpgsql security definer set search_path = public as $$
declare o ordens_servico%rowtype; v_novo text;
begin
  perform _exigir_admin();
  select * into o from ordens_servico where id = p_os and oficina_id = oficina_atual() and deleted_at is null for update;
  if not found then raise exception 'OS não encontrada.'; end if;
  perform set_config('app.desfazer', '1', true);

  if o.status = 'entregue' then
    v_novo := 'concluida';
    update ordens_servico set status = 'concluida', entregue_em = null where id = p_os;

  elsif o.status = 'concluida' then
    v_novo := 'em_andamento';
    perform devolver_pecas_os(p_os);
    update comissoes set deleted_at = now(), os_item_id = null
     where os_id = p_os and recebimento_id is null and tipo_registro = 'geracao'
       and fechamento_id is null and deleted_at is null;
    insert into comissoes (oficina_id, beneficiario_mecanico_id, beneficiario_usuario_id, os_id, os_item_id,
                           venda_id, recebimento_id, tipo_registro, gatilho, base_centavos, percentual,
                           fixo_centavos, valor_centavos, regra, status, competencia)
    select c.oficina_id, c.beneficiario_mecanico_id, c.beneficiario_usuario_id, c.os_id, c.os_item_id,
           c.venda_id, null, 'estorno', c.gatilho, -c.base_centavos, c.percentual,
           -c.fixo_centavos, -c.valor_centavos, c.regra, 'pendente', current_date
    from comissoes c
    where c.os_id = p_os and c.recebimento_id is null and c.tipo_registro = 'geracao'
      and c.fechamento_id is not null and c.deleted_at is null
      and not exists (select 1 from comissoes e where e.os_id = p_os and e.recebimento_id is null
                      and e.tipo_registro = 'estorno' and e.deleted_at is null);
    update ordens_servico set status = 'em_andamento', concluida_em = null where id = p_os;
    perform reservar_pecas_os(p_os);

  elsif o.status = 'cancelada' then
    if o.concluida_em is not null then
      v_novo := 'concluida';
      perform baixar_pecas_os(p_os);
      update comissoes set deleted_at = now()
       where os_id = p_os and recebimento_id is null and tipo_registro = 'estorno'
         and fechamento_id is null and deleted_at is null;
      update ordens_servico set status = 'concluida', cancelada_em = null where id = p_os;
    else
      v_novo := 'orcamento';
      update ordens_servico set status = 'orcamento', cancelada_em = null, aprovada_em = null where id = p_os;
    end if;

  else
    raise exception 'Esta OS (%) não tem o que desfazer.', o.status;
  end if;

  perform _auditar('reabrir_os:' || o.status::text || '->' || v_novo, 'ordens_servico', p_os, p_motivo);
  perform set_config('app.desfazer', '0', true);
  return v_novo;
end $$;

-- Comissões: desaprovar e reabrir fechamento
create or replace function desaprovar_comissoes(p_ids uuid[], p_motivo text default null) returns int
language plpgsql security definer set search_path = public as $$
declare v_qtd int;
begin
  perform _exigir_admin();
  update comissoes set status = 'pendente', aprovado_por = null, aprovado_em = null
   where id = any (p_ids) and oficina_id = oficina_atual() and status = 'aprovada' and fechamento_id is null;
  get diagnostics v_qtd = row_count;
  perform _auditar('desaprovar_comissoes', 'comissoes', null, p_motivo);
  return v_qtd;
end $$;

create or replace function reabrir_fechamento_comissao(p_fech uuid, p_motivo text default null) returns void
language plpgsql security definer set search_path = public as $$
declare f fechamentos_comissao%rowtype;
begin
  perform _exigir_admin();
  select * into f from fechamentos_comissao
   where id = p_fech and oficina_id = oficina_atual() and deleted_at is null for update;
  if not found then raise exception 'Fechamento não encontrado.'; end if;
  perform set_config('app.desfazer', '1', true);
  update comissoes set status = 'aprovada', fechamento_id = null, pago_em = null where fechamento_id = p_fech;
  if f.pagamento_id is not null then
    update lancamentos set deleted_at = now(), origem_id = null
     where origem = 'pagamento' and origem_id = f.pagamento_id and deleted_at is null;
    update pagamentos set status = 'cancelado', deleted_at = now() where id = f.pagamento_id;
  end if;
  update fechamentos_comissao set deleted_at = now() where id = p_fech;
  perform _auditar('reabrir_fechamento_comissao', 'fechamentos_comissao', p_fech, p_motivo);
  perform set_config('app.desfazer', '0', true);
end $$;

do $$
declare f text;
begin
  foreach f in array array[
    'estornar_pagamento(uuid, text)', 'desfazer_compra(uuid, text)', 'desfazer_movimento(uuid, text)',
    'reabrir_os(uuid, text)', 'desaprovar_comissoes(uuid[], text)', 'reabrir_fechamento_comissao(uuid, text)'
  ] loop
    execute format('revoke all on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
end $$;
