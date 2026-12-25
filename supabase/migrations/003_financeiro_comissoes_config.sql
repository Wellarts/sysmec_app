create table contas_financeiras (
  id uuid primary key default gen_random_uuid(),
  oficina_id uuid not null references oficinas (id),
  nome text not null,
  tipo tipo_conta not null,
  ativa boolean not null default true,
  created_at timestamptz not null default clock_timestamp(),
  updated_at timestamptz not null default clock_timestamp(),
  deleted_at timestamptz
);

create table recebimentos (
  id uuid primary key default gen_random_uuid(),
  oficina_id uuid not null references oficinas (id),
  os_id uuid references ordens_servico (id),
  venda_id uuid references vendas (id),
  forma forma_pagamento not null,
  valor_centavos bigint not null check (valor_centavos > 0),
  parcelas int not null default 1 check (parcelas >= 1),
  taxa_centavos bigint not null default 0 check (taxa_centavos >= 0),
  conta_id uuid references contas_financeiras (id),
  data_prevista date,
  data_recebimento date,
  status status_recebimento not null default 'pendente',
  observacao text,
  criado_por uuid default auth.uid(),
  constraint receb_uma_origem check ((os_id is not null)::int + (venda_id is not null)::int = 1),
  constraint receb_taxa check (taxa_centavos < valor_centavos),
  created_at timestamptz not null default clock_timestamp(),
  updated_at timestamptz not null default clock_timestamp(),
  deleted_at timestamptz
);

create table pagamentos (
  id uuid primary key default gen_random_uuid(),
  oficina_id uuid not null references oficinas (id),
  fornecedor_id uuid references fornecedores (id),
  categoria text,
  descricao text not null,
  valor_centavos bigint not null check (valor_centavos > 0),
  vencimento date,
  status status_pagamento not null default 'pendente',
  data_pagamento date,
  conta_id uuid references contas_financeiras (id),
  origem text not null default 'manual' check (origem in ('manual', 'compra', 'comissao')),
  origem_id uuid,
  recorrente boolean not null default false,
  parcela_numero int,
  parcelas_total int,
  comprovante_url text,
  created_at timestamptz not null default clock_timestamp(),
  updated_at timestamptz not null default clock_timestamp(),
  deleted_at timestamptz
);

alter table movimentos_estoque
  add constraint mov_pagamento_fk foreign key (pagamento_id) references pagamentos (id);

create table lancamentos (
  id uuid primary key default gen_random_uuid(),
  oficina_id uuid not null references oficinas (id),
  tipo tipo_lancamento not null,
  conta_id uuid not null references contas_financeiras (id),
  categoria text,
  descricao text,
  valor_centavos bigint not null check (valor_centavos > 0),
  data_prevista date,
  data_realizada date,
  origem text not null check (origem in ('recebimento', 'estorno_recebimento', 'pagamento', 'devolucao_venda', 'manual')),
  origem_id uuid,
  created_at timestamptz not null default clock_timestamp(),
  updated_at timestamptz not null default clock_timestamp(),
  deleted_at timestamptz
);
create unique index lancamentos_origem_uq on lancamentos (origem, origem_id) where origem_id is not null;

create table fechamentos_caixa (
  id uuid primary key default gen_random_uuid(),
  oficina_id uuid not null references oficinas (id),
  data date not null,
  conta_id uuid not null references contas_financeiras (id),
  saldo_contado_centavos bigint not null,
  saldo_sistema_centavos bigint not null,
  diferenca_centavos bigint generated always as (saldo_contado_centavos - saldo_sistema_centavos) stored,
  criado_por uuid default auth.uid(),
  unique (conta_id, data),
  created_at timestamptz not null default clock_timestamp(),
  updated_at timestamptz not null default clock_timestamp(),
  deleted_at timestamptz
);

create table fechamentos_comissao (
  id uuid primary key default gen_random_uuid(),
  oficina_id uuid not null references oficinas (id),
  beneficiario_mecanico_id uuid references mecanicos (id),
  beneficiario_usuario_id uuid references usuarios (id),
  periodo_inicio date not null,
  periodo_fim date not null,
  total_centavos bigint not null,
  status text not null default 'aberto' check (status in ('aberto', 'pago')),
  pagamento_id uuid references pagamentos (id),
  pago_em timestamptz,
  constraint fechcom_um_beneficiario check ((beneficiario_mecanico_id is not null)::int + (beneficiario_usuario_id is not null)::int = 1),
  created_at timestamptz not null default clock_timestamp(),
  updated_at timestamptz not null default clock_timestamp(),
  deleted_at timestamptz
);

create table comissoes (
  id uuid primary key default gen_random_uuid(),
  oficina_id uuid not null references oficinas (id),
  beneficiario_mecanico_id uuid references mecanicos (id),
  beneficiario_usuario_id uuid references usuarios (id),
  os_id uuid references ordens_servico (id),
  os_item_id uuid references os_itens (id),
  venda_id uuid references vendas (id),
  recebimento_id uuid references recebimentos (id),
  tipo_registro text not null default 'geracao' check (tipo_registro in ('geracao', 'estorno')),
  base_centavos bigint not null default 0,
  percentual numeric(5,2) not null default 0,
  fixo_centavos bigint not null default 0,
  valor_centavos bigint not null,
  gatilho text,
  regra jsonb,
  status status_comissao not null default 'pendente',
  competencia date not null default current_date,
  aprovado_por uuid references usuarios (id),
  aprovado_em timestamptz,
  fechamento_id uuid references fechamentos_comissao (id),
  pago_em timestamptz,
  constraint com_um_beneficiario check ((beneficiario_mecanico_id is not null)::int + (beneficiario_usuario_id is not null)::int = 1),
  constraint com_uma_origem check ((os_id is not null)::int + (venda_id is not null)::int = 1),
  created_at timestamptz not null default clock_timestamp(),
  updated_at timestamptz not null default clock_timestamp(),
  deleted_at timestamptz
);
create unique index comissoes_os_uq on comissoes (os_item_id, (coalesce(recebimento_id, '00000000-0000-0000-0000-000000000000'::uuid)))
  where tipo_registro = 'geracao' and os_item_id is not null;
create unique index comissoes_venda_uq on comissoes (venda_id, (coalesce(recebimento_id, '00000000-0000-0000-0000-000000000000'::uuid)))
  where tipo_registro = 'geracao' and os_item_id is null;

create table parametros_padrao (
  chave text primary key,
  grupo text not null,
  tipo text not null check (tipo in ('texto', 'numero', 'booleano', 'opcao', 'moeda')),
  valor text not null,
  opcoes jsonb,
  descricao text
);

create table parametros (
  id uuid primary key default gen_random_uuid(),
  oficina_id uuid not null references oficinas (id),
  grupo text not null,
  chave text not null,
  tipo text not null check (tipo in ('texto', 'numero', 'booleano', 'opcao', 'moeda')),
  valor text not null,
  opcoes jsonb,
  descricao text,
  updated_by uuid references usuarios (id),
  unique (oficina_id, chave),
  created_at timestamptz not null default clock_timestamp(),
  updated_at timestamptz not null default clock_timestamp(),
  deleted_at timestamptz
);

create table parametros_historico (
  id uuid primary key default gen_random_uuid(),
  oficina_id uuid not null references oficinas (id),
  parametro_id uuid not null references parametros (id),
  chave text not null,
  valor_anterior text,
  valor_novo text,
  alterado_por uuid default auth.uid(),
  created_at timestamptz not null default clock_timestamp(),
  updated_at timestamptz not null default clock_timestamp(),
  deleted_at timestamptz
);

create table alteracoes_em_revisao (
  id uuid primary key default gen_random_uuid(),
  oficina_id uuid not null references oficinas (id),
  usuario_id uuid not null references usuarios (id),
  tabela text not null,
  registro_id uuid,
  operacao text not null check (operacao in ('insert', 'update', 'delete')),
  dados jsonb not null,
  status text not null default 'pendente' check (status in ('pendente', 'aprovada', 'descartada')),
  motivo text,
  revisado_por uuid references usuarios (id),
  revisado_em timestamptz,
  created_at timestamptz not null default clock_timestamp(),
  updated_at timestamptz not null default clock_timestamp(),
  deleted_at timestamptz
);

