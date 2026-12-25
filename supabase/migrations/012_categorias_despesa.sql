create table categorias_despesa (
  id uuid primary key default gen_random_uuid(),
  oficina_id uuid not null references oficinas (id),
  nome text not null,
  created_at timestamptz not null default clock_timestamp(),
  updated_at timestamptz not null default clock_timestamp(),
  deleted_at timestamptz
);

create unique index categorias_despesa_nome_uq
  on categorias_despesa (oficina_id, lower(nome)) where deleted_at is null;
create index categorias_despesa_sync_idx on categorias_despesa (oficina_id, updated_at);

create trigger trg_updated_at before insert or update on categorias_despesa
  for each row execute function trg_set_updated_at();

alter table categorias_despesa enable row level security;
create policy categorias_despesa_admin on categorias_despesa for all
  using (oficina_id = oficina_atual() and funcao_atual() = 'admin')
  with check (oficina_id = oficina_atual() and funcao_atual() = 'admin');

create or replace function semear_categorias_despesa(p_oficina uuid) returns void
language sql security definer set search_path = public as $$
  insert into categorias_despesa (oficina_id, nome)
  select p_oficina, n from unnest(array[
    'Aluguel', 'Energia elétrica', 'Água', 'Internet e telefone', 'Salários',
    'Impostos e taxas', 'Ferramentas e equipamentos', 'Manutenção', 'Marketing', 'Outras'
  ]) as n
  on conflict do nothing;
$$;
revoke all on function semear_categorias_despesa(uuid) from public, anon, authenticated;

create or replace function trg_oficina_categorias() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  perform semear_categorias_despesa(new.id);
  return new;
end $$;
create trigger trg_oficina_categorias after insert on oficinas
  for each row execute function trg_oficina_categorias();

select semear_categorias_despesa(id) from oficinas;
