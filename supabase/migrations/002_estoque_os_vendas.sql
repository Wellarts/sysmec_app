create table pecas (
  id uuid primary key default gen_random_uuid(),
  oficina_id uuid not null references oficinas (id),
  sku text,
  nome text not null,
  codigo_barras text,
  fornecedor_id uuid references fornecedores (id),
  unidade text not null default 'un',
  preco_venda_centavos bigint not null default 0 check (preco_venda_centavos >= 0),
  estoque_minimo numeric(12,3) not null default 0,
  estoque_atual numeric(12,3) not null default 0,
  estoque_reservado numeric(12,3) not null default 0,
  localizacao text,
  ativo boolean not null default true,
  created_at timestamptz not null default clock_timestamp(),
  updated_at timestamptz not null default clock_timestamp(),
  deleted_at timestamptz
);
create unique index pecas_sku_uq    on pecas (oficina_id, sku)           where sku is not null and deleted_at is null;
create unique index pecas_barras_uq on pecas (oficina_id, codigo_barras) where codigo_barras is not null and deleted_at is null;

create table pecas_custo (
  id uuid primary key references pecas (id) on delete cascade,
  oficina_id uuid not null references oficinas (id),
  custo_medio_centavos bigint not null default 0,
  ultimo_custo_centavos bigint not null default 0,
  created_at timestamptz not null default clock_timestamp(),
  updated_at timestamptz not null default clock_timestamp(),
  deleted_at timestamptz
);

create table movimentos_estoque (
  id uuid primary key default gen_random_uuid(),
  oficina_id uuid not null references oficinas (id),
  peca_id uuid not null references pecas (id),
  tipo tipo_mov_estoque not null,
  quantidade numeric(12,3) not null,
  custo_unitario_centavos bigint,
  os_id uuid,
  venda_id uuid,
  pagamento_id uuid,
  observacao text,
  criado_por uuid default auth.uid(),
  constraint mov_sinal check (
    quantidade <> 0
    and (tipo <> 'entrada'   or quantidade > 0)
    and (tipo <> 'saida'     or quantidade < 0)
    and (tipo <> 'devolucao' or quantidade > 0)
  ),
  created_at timestamptz not null default clock_timestamp(),
  updated_at timestamptz not null default clock_timestamp(),
  deleted_at timestamptz
);

create table ordens_servico (
  id uuid primary key default gen_random_uuid(),
  oficina_id uuid not null references oficinas (id),
  numero bigint,
  cliente_id uuid not null references clientes (id),
  veiculo_id uuid not null references veiculos (id),
  mecanico_responsavel_id uuid references mecanicos (id),
  criado_por uuid default auth.uid(),
  status status_os not null default 'orcamento',
  defeito_relatado text,
  laudo text,
  medidor_entrada numeric(12,1),
  total_servicos_centavos bigint not null default 0,
  total_pecas_centavos bigint not null default 0,
  desconto_centavos bigint not null default 0 check (desconto_centavos >= 0),
  total_centavos bigint not null default 0,
  aprovada_em timestamptz,
  concluida_em timestamptz,
  entregue_em timestamptz,
  cancelada_em timestamptz,
  motivo_cancelamento text,
  created_at timestamptz not null default clock_timestamp(),
  updated_at timestamptz not null default clock_timestamp(),
  deleted_at timestamptz
);
create unique index os_numero_uq on ordens_servico (oficina_id, numero) where numero is not null;

create table os_itens (
  id uuid primary key default gen_random_uuid(),
  oficina_id uuid not null references oficinas (id),
  os_id uuid not null references ordens_servico (id),
  tipo tipo_item_os not null,
  descricao text not null,
  peca_id uuid references pecas (id),
  mecanico_id uuid references mecanicos (id),
  quantidade numeric(12,3) not null default 1 check (quantidade > 0),
  valor_unitario_centavos bigint not null default 0 check (valor_unitario_centavos >= 0),
  desconto_centavos bigint not null default 0 check (desconto_centavos >= 0),
  valor_total_centavos bigint generated always as (round(quantidade * valor_unitario_centavos)::bigint - desconto_centavos) stored,
  comissao_percentual numeric(5,2) check (comissao_percentual between 0 and 100),
  reservado_qtd numeric(12,3) not null default 0,
  aguardando_peca boolean not null default false,
  created_at timestamptz not null default clock_timestamp(),
  updated_at timestamptz not null default clock_timestamp(),
  deleted_at timestamptz
);

create table os_itens_custo (
  id uuid primary key references os_itens (id) on delete cascade,
  oficina_id uuid not null references oficinas (id),
  custo_unitario_centavos bigint not null default 0,
  created_at timestamptz not null default clock_timestamp(),
  updated_at timestamptz not null default clock_timestamp(),
  deleted_at timestamptz
);

create table vendas (
  id uuid primary key default gen_random_uuid(),
  oficina_id uuid not null references oficinas (id),
  numero bigint,
  codigo_curto text generated always as (upper(left(replace(id::text, '-', ''), 6))) stored,
  cliente_id uuid references clientes (id),
  vendedor_id uuid references usuarios (id) default auth.uid(),
  status status_venda not null default 'aberta',
  subtotal_centavos bigint not null default 0,
  desconto_centavos bigint not null default 0 check (desconto_centavos >= 0),
  total_centavos bigint not null default 0,
  observacao text,
  concluida_em timestamptz,
  created_at timestamptz not null default clock_timestamp(),
  updated_at timestamptz not null default clock_timestamp(),
  deleted_at timestamptz
);
create unique index vendas_numero_uq on vendas (oficina_id, numero) where numero is not null;

create table venda_itens (
  id uuid primary key default gen_random_uuid(),
  oficina_id uuid not null references oficinas (id),
  venda_id uuid not null references vendas (id),
  peca_id uuid not null references pecas (id),
  quantidade numeric(12,3) not null check (quantidade > 0),
  preco_unitario_centavos bigint not null check (preco_unitario_centavos >= 0),
  desconto_centavos bigint not null default 0 check (desconto_centavos >= 0),
  valor_total_centavos bigint generated always as (round(quantidade * preco_unitario_centavos)::bigint - desconto_centavos) stored,
  created_at timestamptz not null default clock_timestamp(),
  updated_at timestamptz not null default clock_timestamp(),
  deleted_at timestamptz
);

create table venda_itens_custo (
  id uuid primary key references venda_itens (id) on delete cascade,
  oficina_id uuid not null references oficinas (id),
  custo_unitario_centavos bigint not null default 0,
  created_at timestamptz not null default clock_timestamp(),
  updated_at timestamptz not null default clock_timestamp(),
  deleted_at timestamptz
);

create table venda_devolucoes (
  id uuid primary key default gen_random_uuid(),
  oficina_id uuid not null references oficinas (id),
  venda_id uuid not null references vendas (id),
  motivo text,
  data date not null default current_date,
  criado_por uuid default auth.uid(),
  created_at timestamptz not null default clock_timestamp(),
  updated_at timestamptz not null default clock_timestamp(),
  deleted_at timestamptz
);

create table venda_devolucao_itens (
  id uuid primary key default gen_random_uuid(),
  oficina_id uuid not null references oficinas (id),
  devolucao_id uuid not null references venda_devolucoes (id),
  venda_item_id uuid not null references venda_itens (id),
  quantidade numeric(12,3) not null check (quantidade > 0),
  created_at timestamptz not null default clock_timestamp(),
  updated_at timestamptz not null default clock_timestamp(),
  deleted_at timestamptz
);

alter table movimentos_estoque
  add constraint mov_os_fk    foreign key (os_id)    references ordens_servico (id),
  add constraint mov_venda_fk foreign key (venda_id) references vendas (id);

