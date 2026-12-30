-- 033: agendamento de serviços. A oficina marca dia e hora para atender o veículo de um cliente.
--  1. Tabela `agendamentos`. Admin e atendente gravam; o mecânico só lê os que são dele.
--  2. Regras: nasce agendado, termina concluído ou cancelado, e o encerrado não muda mais.
--     Dois serviços no mesmo horário são permitidos: o app avisa, mas não impede.
--  3. O que um admin ou atendente desativado não tinha enviado pode ser conferido pelo admin.
-- Não altera dados existentes. Aplique antes de distribuir a versão do app que tem a Agenda.

-- ---------------------------------------------------------------- 1
create table agendamentos (
  id uuid primary key default gen_random_uuid(),
  oficina_id uuid not null references oficinas (id),
  cliente_id uuid not null references clientes (id),
  veiculo_id uuid not null references veiculos (id),
  mecanico_id uuid references mecanicos (id),
  -- Quem já foi o mecânico deste agendamento. Continua recebendo o registro: é assim que o aparelho dele
  -- fica sabendo que o serviço passou para outra pessoa e deixa de mostrá-lo.
  mecanicos_anteriores uuid[] not null default '{}',
  inicio timestamptz not null,
  duracao_minutos int not null default 60 check (duracao_minutos between 5 and 1440),
  servico text not null,
  observacao text,
  status text not null default 'agendado' check (status in ('agendado', 'concluido', 'cancelado')),
  motivo_cancelamento text,
  -- A OS aberta a partir deste agendamento.
  os_id uuid references ordens_servico (id),
  -- Quando o cliente foi lembrado do horário atual. Remarcar limpa.
  lembrete_em timestamptz,
  concluido_em timestamptz,
  cancelado_em timestamptz,
  criado_por uuid default auth.uid() references usuarios (id),
  created_at timestamptz not null default clock_timestamp(),
  updated_at timestamptz not null default clock_timestamp(),
  deleted_at timestamptz
);
create index agendamentos_sync_idx on agendamentos (oficina_id, updated_at);
create index agendamentos_inicio_idx on agendamentos (oficina_id, inicio);

alter table agendamentos enable row level security;
revoke all on agendamentos from public, anon, authenticated;
grant select, insert, update on agendamentos to authenticated;
create policy agendamentos_select on agendamentos for select to authenticated
  using (oficina_id = oficina_atual()
         and (funcao_atual() in ('admin', 'atendente')
              or mecanico_id = mecanico_atual()
              or mecanico_atual() = any (mecanicos_anteriores)));
create policy agendamentos_insert on agendamentos for insert to authenticated
  with check (oficina_id = oficina_atual() and funcao_atual() in ('admin', 'atendente'));
create policy agendamentos_update on agendamentos for update to authenticated
  using (oficina_id = oficina_atual() and funcao_atual() in ('admin', 'atendente'))
  with check (oficina_id = oficina_atual());

-- ---------------------------------------------------------------- 2
create function trg_agendamentos_before() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  new.servico := trim(new.servico);
  new.observacao := nullif(trim(new.observacao), '');
  new.motivo_cancelamento := nullif(trim(new.motivo_cancelamento), '');
  if coalesce(new.servico, '') = '' then raise exception 'Informe o serviço do agendamento'; end if;
  if length(new.servico) > 500 or length(new.observacao) > 1000 or length(new.motivo_cancelamento) > 500 then
    raise exception 'Texto longo demais no agendamento';
  end if;
  new.deleted_at := null;

  if tg_op = 'INSERT' then
    new.status := 'agendado';
    new.os_id := null;
    new.motivo_cancelamento := null;
    new.lembrete_em := null;
    new.concluido_em := null;
    new.cancelado_em := null;
    new.mecanicos_anteriores := '{}';
    return new;
  end if;

  new.criado_por := old.criado_por;
  new.mecanicos_anteriores := old.mecanicos_anteriores;

  if old.status <> 'agendado' then
    -- Reenvio da mesma alteração (a internet caiu antes da resposta) não é erro.
    if row(new.cliente_id, new.veiculo_id, new.mecanico_id, new.inicio, new.duracao_minutos, new.servico,
           new.observacao, new.status, new.motivo_cancelamento, new.os_id)
       is distinct from
       row(old.cliente_id, old.veiculo_id, old.mecanico_id, old.inicio, old.duracao_minutos, old.servico,
           old.observacao, old.status, old.motivo_cancelamento, old.os_id) then
      raise exception 'Este agendamento já foi %', case old.status when 'concluido' then 'concluído' else 'cancelado' end;
    end if;
    new.lembrete_em := old.lembrete_em;
    new.concluido_em := old.concluido_em;
    new.cancelado_em := old.cancelado_em;
    return new;
  end if;

  if new.mecanico_id is distinct from old.mecanico_id and old.mecanico_id is not null
     and not old.mecanico_id = any (old.mecanicos_anteriores) then
    new.mecanicos_anteriores := old.mecanicos_anteriores || old.mecanico_id;
  end if;

  -- O lembrete enviado falava do horário antigo.
  if new.inicio is distinct from old.inicio then
    new.lembrete_em := null;
  elsif new.lembrete_em is distinct from old.lembrete_em and new.lembrete_em is not null then
    new.lembrete_em := data_do_aparelho(new.lembrete_em);
  end if;

  new.concluido_em := case when new.status = 'concluido' then data_do_aparelho(new.concluido_em) end;
  new.cancelado_em := case when new.status = 'cancelado' then data_do_aparelho(new.cancelado_em) end;
  if new.status <> 'cancelado' then new.motivo_cancelamento := null; end if;
  if new.status <> 'concluido' then new.os_id := null; end if;
  return new;
end $$;
revoke all on function trg_agendamentos_before() from public, anon, authenticated;

create trigger trg_00_mesma_oficina before insert or update on agendamentos
  for each row execute function trg_mesma_oficina('cliente_id', 'clientes', 'veiculo_id', 'veiculos',
    'mecanico_id', 'mecanicos', 'os_id', 'ordens_servico', 'criado_por', 'usuarios');
create trigger trg_agendamentos_before before insert or update on agendamentos
  for each row execute function trg_agendamentos_before();
create trigger trg_updated_at before insert or update on agendamentos
  for each row execute function trg_set_updated_at();
create trigger trg_exigir_assinatura before insert or update on agendamentos
  for each statement execute function trg_exigir_assinatura();

-- ---------------------------------------------------------------- 3
-- Igual à da 021, com os agendamentos.
create or replace function _pode_revisar(p_funcao funcao_usuario, p_tabela text, p_operacao text, p_dados jsonb)
returns boolean language sql immutable set search_path = public as $$
  select case
    when p_operacao = 'rpc' then coalesce(p_dados ->> 'funcao' = 'registrar_venda', false)
    when p_operacao not in ('insert', 'update') then false
    when p_tabela in ('clientes', 'veiculos', 'veiculo_atributos', 'ordens_servico', 'os_itens', 'pecas',
                      'movimentos_estoque', 'fornecedores', 'vendas', 'venda_itens', 'venda_devolucoes',
                      'venda_devolucao_itens', 'recebimentos') then true
    when p_tabela = 'agendamentos' then p_funcao in ('admin', 'atendente')
    else p_funcao = 'admin' and p_tabela in ('pagamentos', 'categorias_despesa', 'fechamentos_caixa',
                                             'mecanicos', 'comissao_regras')
  end
$$;
