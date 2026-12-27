-- 025: transferência entre contas (depositar o dinheiro do Caixa, repasse da Maquininha).
--  Cada transferência gera dois lançamentos: a saída de uma conta e a entrada na outra.
--  Não é receita nem despesa. Para corrigir, desfaz (deleted_at) e registra de novo.
create table transferencias (
  id uuid primary key default gen_random_uuid(),
  oficina_id uuid not null references oficinas (id),
  conta_origem_id uuid not null references contas_financeiras (id),
  conta_destino_id uuid not null references contas_financeiras (id),
  valor_centavos bigint not null check (valor_centavos > 0),
  data date not null default (now() at time zone 'America/Sao_Paulo')::date,
  observacao text,
  usuario_id uuid references usuarios (id) default auth.uid(),
  created_at timestamptz not null default clock_timestamp(),
  updated_at timestamptz not null default clock_timestamp(),
  deleted_at timestamptz,
  constraint transferencias_contas_check check (conta_origem_id <> conta_destino_id)
);
create index transferencias_sync_idx on transferencias (oficina_id, updated_at);

alter table transferencias enable row level security;
revoke all on transferencias from anon;
grant select, insert, update on transferencias to authenticated;
create policy transferencias_admin on transferencias for all to authenticated
  using (oficina_id = oficina_atual() and funcao_atual() = 'admin')
  with check (oficina_id = oficina_atual() and funcao_atual() = 'admin');

alter table lancamentos drop constraint lancamentos_origem_check;
alter table lancamentos add constraint lancamentos_origem_check
  check (origem = any (array['recebimento', 'estorno_recebimento', 'pagamento', 'devolucao_venda', 'manual',
                             'saldo_inicial', 'transferencia_saida', 'transferencia_entrada']));

create function trg_transferencias_before() returns trigger
language plpgsql security definer set search_path = public set timezone = 'America/Sao_Paulo' as $$
begin
  if tg_op = 'UPDATE' then
    if row(new.oficina_id, new.conta_origem_id, new.conta_destino_id, new.valor_centavos, new.data)
       is distinct from row(old.oficina_id, old.conta_origem_id, old.conta_destino_id, old.valor_centavos, old.data) then
      raise exception 'Uma transferência não pode ser alterada. Desfaça e registre de novo';
    end if;
    if old.deleted_at is not null and new.deleted_at is null then
      raise exception 'Transferência desfeita não pode voltar. Registre de novo';
    end if;
    return new;
  end if;
  -- Reenvio da sincronização (upsert): a transferência já existe, então quem decide é o UPDATE.
  if exists (select 1 from transferencias where id = new.id) then return new; end if;
  if new.conta_origem_id = new.conta_destino_id then
    raise exception 'Escolha duas contas diferentes';
  end if;
  if new.data > current_date then
    raise exception 'A data da transferência não pode ser no futuro';
  end if;
  if exists (select 1 from contas_financeiras where id in (new.conta_origem_id, new.conta_destino_id)
               and (not ativa or deleted_at is not null)) then
    raise exception 'As duas contas da transferência precisam estar ativas';
  end if;
  return new;
end $$;

create function trg_transferencias_after() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if tg_op = 'INSERT' then
    insert into lancamentos (oficina_id, tipo, conta_id, categoria, descricao, valor_centavos,
                             data_prevista, data_realizada, origem, origem_id)
    select new.oficina_id, 'saida'::tipo_lancamento, new.conta_origem_id, 'transferencia', 'Transferência para ' || c.nome,
           new.valor_centavos, new.data, new.data, 'transferencia_saida', new.id
      from contas_financeiras c where c.id = new.conta_destino_id
    union all
    select new.oficina_id, 'entrada'::tipo_lancamento, new.conta_destino_id, 'transferencia', 'Transferência de ' || c.nome,
           new.valor_centavos, new.data, new.data, 'transferencia_entrada', new.id
      from contas_financeiras c where c.id = new.conta_origem_id;
  elsif old.deleted_at is null and new.deleted_at is not null then
    update lancamentos set deleted_at = now()
     where origem in ('transferencia_saida', 'transferencia_entrada') and origem_id = new.id and deleted_at is null;
    insert into auditoria (oficina_id, acao, entidade, entidade_id)
    values (new.oficina_id, 'desfazer_transferencia', 'transferencias', new.id);
  end if;
  return new;
end $$;
revoke all on function trg_transferencias_before(), trg_transferencias_after() from public, anon, authenticated;

create trigger trg_00_mesma_oficina before insert or update on transferencias
  for each row execute function trg_mesma_oficina('conta_origem_id', 'contas_financeiras',
                                                  'conta_destino_id', 'contas_financeiras');
create trigger trg_transferencias_before before insert or update on transferencias
  for each row execute function trg_transferencias_before();
create trigger trg_transferencias_after after insert or update on transferencias
  for each row execute function trg_transferencias_after();
create trigger trg_updated_at before insert or update on transferencias
  for each row execute function trg_set_updated_at();
