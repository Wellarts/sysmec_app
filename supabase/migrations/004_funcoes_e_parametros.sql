create or replace function oficina_atual() returns uuid
language sql stable security definer set search_path = public as $$
  select oficina_id from usuarios where id = auth.uid() and ativo and deleted_at is null
$$;

create or replace function funcao_atual() returns funcao_usuario
language sql stable security definer set search_path = public as $$
  select funcao from usuarios where id = auth.uid() and ativo and deleted_at is null
$$;

create or replace function mecanico_atual() returns uuid
language sql stable security definer set search_path = public as $$
  select id from mecanicos where usuario_id = auth.uid() and deleted_at is null limit 1
$$;

create or replace function parametro_texto(p_oficina uuid, p_chave text) returns text
language sql stable security definer set search_path = public as $$
  select coalesce(
    (select valor from parametros where oficina_id = p_oficina and chave = p_chave and deleted_at is null),
    (select valor from parametros_padrao where chave = p_chave)
  )
$$;

create or replace function parametro_bool(p_oficina uuid, p_chave text) returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce(parametro_texto(p_oficina, p_chave) in ('true', 'sim', '1'), false)
$$;

create or replace function parametro_num(p_oficina uuid, p_chave text) returns numeric
language sql stable security definer set search_path = public as $$
  select coalesce(parametro_texto(p_oficina, p_chave)::numeric, 0)
$$;

create or replace function os_do_mecanico(p_os uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from ordens_servico o
    where o.id = p_os
      and o.oficina_id = oficina_atual()
      and (
        o.criado_por = auth.uid()
        or o.mecanico_responsavel_id = mecanico_atual()
        or exists (select 1 from os_itens i where i.os_id = o.id and i.mecanico_id = mecanico_atual())
      )
  )
$$;

create or replace function pode_vender() returns boolean
language sql stable security definer set search_path = public as $$
  select case funcao_atual()
    when 'admin' then true
    when 'atendente' then true
    when 'mecanico' then parametro_bool(oficina_atual(), 'venda.mecanico_pode_vender')
    else false
  end
$$;

create or replace function conta_caixa(p_oficina uuid) returns uuid
language sql stable security definer set search_path = public as $$
  select id from contas_financeiras
  where oficina_id = p_oficina and tipo = 'caixa' and ativa and deleted_at is null
  order by created_at limit 1
$$;

insert into parametros_padrao (chave, grupo, tipo, valor, opcoes, descricao) values
  ('comissao.gatilho',                  'comissoes', 'opcao',    'ao_receber', '["ao_receber","ao_concluir"]', 'Quando a comissão de OS é gerada'),
  ('comissao.incluir_pecas',            'comissoes', 'booleano', 'false',      null, 'Calcular comissão também sobre peças'),
  ('comissao.base_desconto',            'comissoes', 'opcao',    'apos',       '["apos","antes"]', 'Base de cálculo: após ou antes do desconto da OS'),
  ('comissao.aprovacao_obrigatoria',    'comissoes', 'booleano', 'true',       null, 'Comissão nasce pendente e exige aprovação do admin'),
  ('comissao.periodo_fechamento',       'comissoes', 'opcao',    'mensal',     '["semanal","quinzenal","mensal"]', 'Período padrão de fechamento'),
  ('comissao.estornar_ao_cancelar',     'comissoes', 'booleano', 'true',       null, 'Gerar comissão negativa quando o recebimento for estornado'),
  ('os.exigir_aprovacao_orcamento',     'os',        'booleano', 'true',       null, 'Informativo para o app: orçamento precisa ser aprovado'),
  ('os.validade_orcamento_dias',        'os',        'numero',   '7',          null, 'Informativo para o app: validade do orçamento'),
  ('os.desconto_maximo_percentual',     'os',        'numero',   '10',         null, 'Desconto máximo na OS para atendente e mecânico'),
  ('os.mecanico_pode_dar_desconto',     'os',        'booleano', 'false',      null, 'Mecânico pode alterar descontos'),
  ('os.exigir_medidor_entrada',         'os',        'booleano', 'true',       null, 'Informativo para o app: exigir km ou horas na entrada'),
  ('estoque.permitir_saldo_negativo',   'estoque',   'booleano', 'false',      null, 'Permitir saída com saldo insuficiente'),
  ('estoque.reservar_ao_aprovar',       'estoque',   'booleano', 'true',       null, 'Reservar as peças ao aprovar o orçamento'),
  ('financeiro.permitir_fiado',         'financeiro','booleano', 'false',      null, 'Permitir pagamento fiado'),
  ('financeiro.limite_fiado_centavos',  'financeiro','moeda',    '0',          null, 'Limite de fiado em aberto por cliente (0 = sem limite)'),
  ('financeiro.formas_pagamento_ativas','financeiro','texto',    'dinheiro,pix,debito,credito', null, 'Informativo para o app: formas de pagamento ativas'),
  ('lembrete.revisao_dias',             'lembretes', 'numero',   '180',        null, 'Informativo para o app: lembrete de revisão por tempo'),
  ('lembrete.revisao_medidor',          'lembretes', 'numero',   '5000',       null, 'Informativo para o app: lembrete de revisão por km ou horas'),
  ('venda.desconto_maximo_percentual',  'vendas',    'numero',   '10',         null, 'Desconto máximo na venda para atendente e mecânico'),
  ('venda.exigir_cliente',              'vendas',    'booleano', 'false',      null, 'Exigir cliente cadastrado em toda venda'),
  ('venda.vendedor_pode_alterar_preco', 'vendas',    'booleano', 'false',      null, 'Atendente pode vender por preço diferente do cadastro'),
  ('venda.mecanico_pode_vender',        'vendas',    'booleano', 'false',      null, 'Mecânico pode registrar vendas de balcão'),
  ('venda.comissao_vendedor',           'vendas',    'booleano', 'false',      null, 'Gerar comissão para o vendedor do balcão'),
  ('venda.comissao_vendedor_percentual','vendas',    'numero',   '0',          null, 'Percentual de comissão do vendedor'),
  ('venda.comissao_vendedor_base',      'vendas',    'opcao',    'valor_venda','["valor_venda","margem"]', 'Base de cálculo da comissão do vendedor'),
  ('usuario.prazo_envio_pendentes_dias','usuarios',  'numero',   '8',          null, 'Dias em que usuário desativado ainda pode enviar alterações pendentes');

create or replace function semear_parametros(p_oficina uuid) returns void
language sql security definer set search_path = public as $$
  insert into parametros (oficina_id, grupo, chave, tipo, valor, opcoes, descricao)
  select p_oficina, grupo, chave, tipo, valor, opcoes, descricao from parametros_padrao
  on conflict (oficina_id, chave) do nothing
$$;

