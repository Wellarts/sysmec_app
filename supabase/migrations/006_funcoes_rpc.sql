create or replace function criar_oficina(p_nome text, p_nome_usuario text) returns uuid
language plpgsql security definer set search_path = public as $$
declare v_oficina uuid;
begin
  if auth.uid() is null then raise exception 'Não autenticado'; end if;
  if exists (select 1 from usuarios where id = auth.uid()) then
    raise exception 'Este usuário já pertence a uma oficina';
  end if;
  insert into oficinas (nome) values (p_nome) returning id into v_oficina;
  insert into usuarios (id, oficina_id, nome, email, funcao)
  select auth.uid(), v_oficina, p_nome_usuario, u.email, 'admin' from auth.users u where u.id = auth.uid();
  perform semear_parametros(v_oficina);
  insert into contas_financeiras (oficina_id, nome, tipo) values (v_oficina, 'Caixa', 'caixa');
  return v_oficina;
end $$;

create or replace function aceitar_convite(p_codigo text, p_nome text) returns uuid
language plpgsql security definer set search_path = public as $$
declare c convites%rowtype;
begin
  if auth.uid() is null then raise exception 'Não autenticado'; end if;
  if exists (select 1 from usuarios where id = auth.uid()) then
    raise exception 'Este usuário já pertence a uma oficina';
  end if;
  select * into c from convites
   where codigo = upper(trim(p_codigo)) or codigo = lower(trim(p_codigo))
   for update;
  if not found or c.usado_em is not null or c.deleted_at is not null or c.validade_em < now() then
    raise exception 'Convite inválido ou expirado';
  end if;
  insert into usuarios (id, oficina_id, nome, email, funcao)
  select auth.uid(), c.oficina_id, p_nome, u.email, c.funcao from auth.users u where u.id = auth.uid();
  if c.mecanico_id is not null then
    update mecanicos set usuario_id = auth.uid() where id = c.mecanico_id and usuario_id is null;
  end if;
  update convites set usado_em = now(), usado_por = auth.uid() where id = c.id;
  return c.oficina_id;
end $$;

create or replace function enviar_alteracoes_pendentes(p_alteracoes jsonb) returns int
language plpgsql security definer set search_path = public as $$
declare u usuarios%rowtype; v_dias numeric; v_qtd int := 0; a jsonb;
begin
  select * into u from usuarios where id = auth.uid();
  if not found then raise exception 'Usuário desconhecido'; end if;
  if u.ativo then raise exception 'Usuário ativo: sincronize normalmente'; end if;
  v_dias := parametro_num(u.oficina_id, 'usuario.prazo_envio_pendentes_dias');
  if u.desativado_em is null or u.desativado_em + (v_dias || ' days')::interval < now() then
    raise exception 'Prazo para enviar alterações pendentes encerrado';
  end if;
  for a in select * from jsonb_array_elements(p_alteracoes) loop
    insert into alteracoes_em_revisao (oficina_id, usuario_id, tabela, registro_id, operacao, dados)
    values (u.oficina_id, u.id, a ->> 'tabela', nullif(a ->> 'registro_id', '')::uuid,
            coalesce(a ->> 'operacao', 'update'), coalesce(a -> 'dados', '{}'::jsonb));
    v_qtd := v_qtd + 1;
  end loop;
  return v_qtd;
end $$;

create or replace function resolver_alteracao(p_id uuid, p_status text, p_motivo text default null) returns void
language plpgsql security definer set search_path = public as $$
begin
  if funcao_atual() is distinct from 'admin' then raise exception 'Somente o admin revisa alterações'; end if;
  if p_status not in ('aprovada', 'descartada') then raise exception 'Status inválido'; end if;
  update alteracoes_em_revisao
     set status = p_status, motivo = p_motivo, revisado_por = auth.uid(), revisado_em = now()
   where id = p_id and oficina_id = oficina_atual() and status = 'pendente';
  if not found then raise exception 'Alteração não encontrada ou já resolvida'; end if;
end $$;

create or replace function registrar_compra(p_fornecedor uuid, p_itens jsonb, p_vencimento date,
                                            p_descricao text default null) returns uuid
language plpgsql security definer set search_path = public as $$
declare v_oficina uuid := oficina_atual(); v_pag uuid := gen_random_uuid(); v_total bigint := 0; i jsonb;
begin
  if funcao_atual() is distinct from 'admin' then raise exception 'Somente o admin registra compras'; end if;
  for i in select * from jsonb_array_elements(p_itens) loop
    v_total := v_total + round((i ->> 'quantidade')::numeric * (i ->> 'custo_unitario_centavos')::numeric);
  end loop;
  if v_total <= 0 then raise exception 'Total da compra inválido'; end if;
  insert into pagamentos (id, oficina_id, fornecedor_id, categoria, descricao, valor_centavos, vencimento, origem)
  values (v_pag, v_oficina, p_fornecedor, 'compra_pecas', coalesce(p_descricao, 'Compra de peças'),
          v_total, p_vencimento, 'compra');
  for i in select * from jsonb_array_elements(p_itens) loop
    insert into movimentos_estoque (oficina_id, peca_id, tipo, quantidade, custo_unitario_centavos, pagamento_id, observacao)
    values (v_oficina, (i ->> 'peca_id')::uuid, 'entrada', (i ->> 'quantidade')::numeric,
            (i ->> 'custo_unitario_centavos')::bigint, v_pag, 'Compra de peças');
  end loop;
  return v_pag;
end $$;

create or replace function aprovar_comissoes(p_ids uuid[]) returns int
language plpgsql security definer set search_path = public as $$
declare v_qtd int;
begin
  if funcao_atual() is distinct from 'admin' then raise exception 'Somente o admin aprova comissões'; end if;
  update comissoes set status = 'aprovada', aprovado_por = auth.uid(), aprovado_em = now()
   where id = any (p_ids) and oficina_id = oficina_atual() and status = 'pendente';
  get diagnostics v_qtd = row_count;
  return v_qtd;
end $$;

create or replace function fechar_comissoes(p_mecanico uuid, p_usuario uuid, p_inicio date, p_fim date,
                                            p_conta uuid default null) returns uuid
language plpgsql security definer set search_path = public as $$
declare v_oficina uuid := oficina_atual(); v_total bigint; v_pag uuid := gen_random_uuid(); v_fech uuid := gen_random_uuid();
begin
  if funcao_atual() is distinct from 'admin' then raise exception 'Somente o admin fecha comissões'; end if;
  if (p_mecanico is not null)::int + (p_usuario is not null)::int <> 1 then
    raise exception 'Informe um mecânico ou um usuário como beneficiário';
  end if;
  select coalesce(sum(valor_centavos), 0) into v_total from comissoes
   where oficina_id = v_oficina and status = 'aprovada' and fechamento_id is null
     and competencia between p_inicio and p_fim
     and beneficiario_mecanico_id is not distinct from p_mecanico
     and beneficiario_usuario_id is not distinct from p_usuario;
  if v_total <= 0 then raise exception 'Não há comissões aprovadas a pagar neste período'; end if;

  insert into pagamentos (id, oficina_id, categoria, descricao, valor_centavos, vencimento, status, data_pagamento,
                          conta_id, origem, origem_id)
  values (v_pag, v_oficina, 'comissoes', 'Comissões de ' || p_inicio || ' a ' || p_fim, v_total, p_fim,
          'pago', current_date, p_conta, 'comissao', v_fech);
  insert into fechamentos_comissao (id, oficina_id, beneficiario_mecanico_id, beneficiario_usuario_id,
                                    periodo_inicio, periodo_fim, total_centavos, status, pagamento_id, pago_em)
  values (v_fech, v_oficina, p_mecanico, p_usuario, p_inicio, p_fim, v_total, 'pago', v_pag, now());
  update comissoes set status = 'paga', fechamento_id = v_fech, pago_em = now()
   where oficina_id = v_oficina and status = 'aprovada' and fechamento_id is null
     and competencia between p_inicio and p_fim
     and beneficiario_mecanico_id is not distinct from p_mecanico
     and beneficiario_usuario_id is not distinct from p_usuario;
  return v_fech;
end $$;

