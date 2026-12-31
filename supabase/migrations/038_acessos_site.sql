-- SysMec: acessos do site de divulgação.
--  Só totais por dia: nada de IP, aparelho ou identificador de quem visitou.
--  Quem grava é o painel (rota /acesso), que também hospeda o site.
create table painel.acessos_site (
  dia date not null default public._hoje_brasil(),
  -- visitante: primeira abertura do dia no navegador; abertura: as seguintes; os outros são cliques em baixar.
  evento text not null check (evento in ('visitante', 'abertura', 'android', 'windows')),
  total int not null default 1,
  primary key (dia, evento)
);

create function painel.contar_acesso(p_evento text) returns void
language sql security definer set search_path = '' as $$
  insert into painel.acessos_site as a (evento) values (p_evento)
  on conflict (dia, evento) do update set total = a.total + 1
$$;

alter table painel.acessos_site enable row level security;
create policy painel_le on painel.acessos_site for select to painel_app using (true);
revoke all on painel.acessos_site from public, anon, authenticated;
revoke all on function painel.contar_acesso(text) from public, anon, authenticated;
grant select on painel.acessos_site to painel_app;
grant execute on function painel.contar_acesso(text) to painel_app;
