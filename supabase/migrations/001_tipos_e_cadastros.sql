create type funcao_usuario     as enum ('admin', 'atendente', 'mecanico');
create type tipo_veiculo       as enum ('carro', 'moto', 'bicicleta', 'eletrico');
create type status_os          as enum ('orcamento', 'aprovada', 'em_andamento', 'aguardando_peca', 'concluida', 'entregue', 'cancelada');
create type tipo_item_os       as enum ('servico', 'peca');
create type tipo_mov_estoque   as enum ('entrada', 'saida', 'ajuste', 'devolucao');
create type status_venda       as enum ('aberta', 'concluida', 'cancelada');
create type forma_pagamento    as enum ('dinheiro', 'pix', 'debito', 'credito', 'boleto', 'fiado');
create type status_recebimento as enum ('pendente', 'recebido', 'estornado');
create type status_pagamento   as enum ('pendente', 'pago', 'cancelado');
create type tipo_conta         as enum ('caixa', 'banco', 'maquininha');
create type tipo_lancamento    as enum ('entrada', 'saida');
create type status_comissao    as enum ('pendente', 'aprovada', 'paga');

create table oficinas (
  id uuid primary key default gen_random_uuid(),
  nome text not null,
  documento text,
  telefone text,
  endereco text,
  logo_url text,
  created_at timestamptz not null default clock_timestamp(),
  updated_at timestamptz not null default clock_timestamp(),
  deleted_at timestamptz
);

create table usuarios (
  id uuid primary key references auth.users (id) on delete cascade,
  oficina_id uuid not null references oficinas (id),
  nome text not null,
  email text,
  funcao funcao_usuario not null default 'mecanico',
  ativo boolean not null default true,
  desativado_em timestamptz,
  created_at timestamptz not null default clock_timestamp(),
  updated_at timestamptz not null default clock_timestamp(),
  deleted_at timestamptz
);

create table mecanicos (
  id uuid primary key default gen_random_uuid(),
  oficina_id uuid not null references oficinas (id),
  usuario_id uuid unique references usuarios (id),
  nome text not null,
  telefone text,
  especialidade text,
  ativo boolean not null default true,
  created_at timestamptz not null default clock_timestamp(),
  updated_at timestamptz not null default clock_timestamp(),
  deleted_at timestamptz
);

create table comissao_regras (
  id uuid primary key default gen_random_uuid(),
  oficina_id uuid not null references oficinas (id),
  mecanico_id uuid not null unique references mecanicos (id),
  percentual_mao_obra numeric(5,2) not null default 0 check (percentual_mao_obra between 0 and 100),
  percentual_pecas numeric(5,2) not null default 0 check (percentual_pecas between 0 and 100),
  valor_fixo_servico_centavos bigint not null default 0 check (valor_fixo_servico_centavos >= 0),
  created_at timestamptz not null default clock_timestamp(),
  updated_at timestamptz not null default clock_timestamp(),
  deleted_at timestamptz
);

create table convites (
  id uuid primary key default gen_random_uuid(),
  oficina_id uuid not null references oficinas (id),
  criado_por uuid references usuarios (id) default auth.uid(),
  email text,
  funcao funcao_usuario not null,
  mecanico_id uuid references mecanicos (id),
  modo text not null check (modo in ('link', 'codigo')),
  codigo text unique,
  validade_em timestamptz,
  usado_em timestamptz,
  usado_por uuid references usuarios (id),
  created_at timestamptz not null default clock_timestamp(),
  updated_at timestamptz not null default clock_timestamp(),
  deleted_at timestamptz
);

create table clientes (
  id uuid primary key default gen_random_uuid(),
  oficina_id uuid not null references oficinas (id),
  nome text not null,
  telefone text,
  whatsapp text,
  documento text,
  email text,
  endereco text,
  observacoes text,
  created_at timestamptz not null default clock_timestamp(),
  updated_at timestamptz not null default clock_timestamp(),
  deleted_at timestamptz
);

create table veiculos (
  id uuid primary key default gen_random_uuid(),
  oficina_id uuid not null references oficinas (id),
  cliente_id uuid not null references clientes (id),
  tipo tipo_veiculo not null,
  marca text,
  modelo text,
  ano int,
  identificador text,
  cor text,
  medidor_atual numeric(12,1),
  unidade_medidor text not null default 'km' check (unidade_medidor in ('km', 'horas')),
  observacoes text,
  created_at timestamptz not null default clock_timestamp(),
  updated_at timestamptz not null default clock_timestamp(),
  deleted_at timestamptz
);

create table veiculo_atributos (
  id uuid primary key default gen_random_uuid(),
  oficina_id uuid not null references oficinas (id),
  veiculo_id uuid not null references veiculos (id),
  chave text not null,
  valor text,
  unique (veiculo_id, chave),
  created_at timestamptz not null default clock_timestamp(),
  updated_at timestamptz not null default clock_timestamp(),
  deleted_at timestamptz
);

create table fornecedores (
  id uuid primary key default gen_random_uuid(),
  oficina_id uuid not null references oficinas (id),
  nome text not null,
  telefone text,
  documento text,
  created_at timestamptz not null default clock_timestamp(),
  updated_at timestamptz not null default clock_timestamp(),
  deleted_at timestamptz
);

