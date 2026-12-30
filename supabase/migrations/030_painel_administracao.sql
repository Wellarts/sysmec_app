-- 030_painel_administracao
-- Base: migrações 001 a 029. Banco do painel web (pasta painel/) que administra as oficinas.
--
--  1. Esquema `painel`, fora da API pública: administradores, bloqueios e registro do que foi feito.
--  2. Oficina bloqueada perde o acesso no servidor. O app mostra "Seu acesso foi desativado" e guarda
--     no aparelho o que faltava enviar; ao desbloquear, tudo volta a sincronizar.
--  3. O painel entra com o papel `painel_app`, que NÃO lê nem grava as tabelas das oficinas: só enxerga
--     as visões e executa as funções daqui. Valores em dinheiro e dados dos clientes finais ficam de fora.
--
-- O papel nasce sem login. Para ligar, rode uma vez no SQL Editor (não guarde a senha no Git):
--   alter role painel_app login password 'UMA-SENHA-FORTE';

-- ---------------------------------------------------------------- 1
create schema painel;
revoke all on schema painel from public;

create role painel_app nologin noinherit;
alter role painel_app set statement_timeout = '30s';
grant usage on schema painel to painel_app;

create table painel.administradores (
  id bigint generated always as identity primary key,
  nome text not null,
  email text not null check (email = lower(email)),
  password text not null,
  ativo boolean not null default true,
  remember_token varchar(100),
  segredo_2fa text,
  codigos_2fa text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint administradores_email_uq unique (email)
);

create table painel.bloqueios (
  oficina_id uuid primary key references public.oficinas (id) on delete cascade,
  motivo text not null,
  bloqueada_em timestamptz not null default now(),
  administrador_id bigint not null references painel.administradores (id)
);

-- Sem chave estrangeira para a oficina: o registro sobrevive a ela.
create table painel.registros (
  id bigint generated always as identity primary key,
  administrador_id bigint not null references painel.administradores (id),
  acao text not null,
  oficina_id uuid,
  usuario_id uuid,
  descricao text not null,
  created_at timestamptz not null default now()
);
create index registros_oficina_idx on painel.registros (oficina_id, created_at desc);

-- ---------------------------------------------------------------- 2
create or replace function public.oficina_atual() returns uuid
language sql stable security definer set search_path = public as $$
  select u.oficina_id from usuarios u
  where u.id = auth.uid() and u.ativo and u.deleted_at is null
    and not exists (select 1 from painel.bloqueios b where b.oficina_id = u.oficina_id)
$$;

create or replace function public.funcao_atual() returns funcao_usuario
language sql stable security definer set search_path = public as $$
  select u.funcao from usuarios u
  where u.id = auth.uid() and u.ativo and u.deleted_at is null
    and not exists (select 1 from painel.bloqueios b where b.oficina_id = u.oficina_id)
$$;

-- Igual à anterior, mas a oficina bloqueada também conta como acesso desativado.
create or replace function public.minha_situacao() returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object(
    'ativo', u.ativo and u.deleted_at is null
             and not exists (select 1 from painel.bloqueios b where b.oficina_id = u.oficina_id),
    'nome', u.nome,
    'oficina', o.nome,
    'prazo_ate', u.desativado_em
      + make_interval(secs => 86400 * parametro_num(u.oficina_id, 'usuario.prazo_envio_pendentes_dias')::float8))
  from usuarios u join oficinas o on o.id = u.oficina_id
  where u.id = auth.uid()
$$;

-- Igual à anterior, com a recusa explicada quando é a oficina que está bloqueada. A recusa mantém os
-- registros no aparelho.
create or replace function public.enviar_alteracoes_pendentes(p_alteracoes jsonb) returns int
language plpgsql security definer set search_path = public as $$
declare u usuarios%rowtype; v_dias numeric; v_qtd int := 0; a jsonb; v_ok boolean;
begin
  select * into u from usuarios where id = auth.uid();
  if not found then raise exception 'Usuário desconhecido'; end if;
  if exists (select 1 from painel.bloqueios b where b.oficina_id = u.oficina_id) then
    raise exception 'O acesso da oficina está bloqueado. Os registros continuam guardados neste aparelho';
  end if;
  if u.ativo then raise exception 'Usuário ativo: sincronize normalmente'; end if;
  v_dias := parametro_num(u.oficina_id, 'usuario.prazo_envio_pendentes_dias');
  if u.desativado_em is null or u.desativado_em + make_interval(secs => 86400 * v_dias::float8) < now() then
    raise exception 'O prazo para enviar alterações pendentes terminou';
  end if;
  for a in select * from jsonb_array_elements(p_alteracoes) loop
    v_ok := _pode_revisar(u.funcao, a ->> 'tabela', coalesce(a ->> 'operacao', 'update'), a -> 'dados');
    insert into alteracoes_em_revisao (oficina_id, usuario_id, tabela, registro_id, operacao, dados, chave_envio,
                                       status, motivo)
    values (u.oficina_id, u.id, a ->> 'tabela', nullif(a ->> 'registro_id', '')::uuid,
            coalesce(a ->> 'operacao', 'update'), coalesce(a -> 'dados', '{}'::jsonb), a ->> 'chave',
            case when v_ok then 'pendente' else 'descartada' end,
            case when not v_ok then 'Este tipo de alteração não pode ser aproveitado' end)
    on conflict (usuario_id, chave_envio) do nothing;
    if v_ok then v_qtd := v_qtd + 1; end if;
  end loop;
  return v_qtd;
end $$;

-- ---------------------------------------------------------------- 3
create view painel.v_oficinas as
select o.id, o.nome, o.documento, o.telefone, o.endereco, o.created_at,
       b.oficina_id is not null as bloqueada, b.bloqueada_em, b.motivo as bloqueio_motivo,
       u.usuarios_ativos, u.ultimo_acesso,
       (select count(*) from public.clientes c where c.oficina_id = o.id and c.deleted_at is null) as clientes,
       (select count(*) from public.veiculos v where v.oficina_id = o.id and v.deleted_at is null) as veiculos,
       s.os_total, s.os_30_dias, n.vendas_total, n.vendas_30_dias,
       greatest(s.ultima, n.ultima) as ultimo_movimento
from public.oficinas o
left join painel.bloqueios b on b.oficina_id = o.id
cross join lateral (
  select count(*) filter (where x.ativo) as usuarios_ativos, max(a.last_sign_in_at) as ultimo_acesso
  from public.usuarios x left join auth.users a on a.id = x.id
  where x.oficina_id = o.id and x.deleted_at is null) u
cross join lateral (
  select count(*) as os_total, max(x.created_at) as ultima,
         count(*) filter (where x.created_at >= now() - interval '30 days') as os_30_dias
  from public.ordens_servico x where x.oficina_id = o.id and x.deleted_at is null) s
cross join lateral (
  select count(*) as vendas_total, max(x.created_at) as ultima,
         count(*) filter (where x.created_at >= now() - interval '30 days') as vendas_30_dias
  from public.vendas x where x.oficina_id = o.id and x.deleted_at is null) n
where o.deleted_at is null;

create view painel.v_usuarios as
select u.id, u.oficina_id, o.nome as oficina_nome, u.nome, u.email, u.funcao::text as funcao, u.ativo,
       u.desativado_em, u.created_at, a.last_sign_in_at as ultimo_acesso
from public.usuarios u
join public.oficinas o on o.id = u.oficina_id and o.deleted_at is null
left join auth.users a on a.id = u.id
where u.deleted_at is null;

-- Toda gravação passa por aqui: confere quem pediu e devolve o id, para o registro.
create function painel._exigir_administrador(p_admin bigint) returns bigint
language plpgsql stable security definer set search_path = '' as $$
begin
  if not exists (select 1 from painel.administradores where id = p_admin and ativo) then
    raise exception 'Administrador do painel inválido ou desativado';
  end if;
  return p_admin;
end $$;

create function painel.salvar_oficina(p_admin bigint, p_oficina uuid, p_nome text, p_documento text,
                                      p_telefone text, p_endereco text) returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform painel._exigir_administrador(p_admin);
  if nullif(trim(p_nome), '') is null then raise exception 'Informe o nome da oficina'; end if;
  update public.oficinas
     set nome = trim(p_nome), documento = nullif(trim(p_documento), ''),
         telefone = nullif(trim(p_telefone), ''), endereco = nullif(trim(p_endereco), '')
   where id = p_oficina and deleted_at is null;
  if not found then raise exception 'Oficina não encontrada'; end if;
  insert into painel.registros (administrador_id, acao, oficina_id, descricao)
  values (p_admin, 'editar_oficina', p_oficina, 'Alterou os dados da oficina ' || trim(p_nome));
end $$;

create function painel.bloquear_oficina(p_admin bigint, p_oficina uuid, p_motivo text) returns void
language plpgsql security definer set search_path = '' as $$
declare v_nome text;
begin
  perform painel._exigir_administrador(p_admin);
  if nullif(trim(p_motivo), '') is null then raise exception 'Informe o motivo do bloqueio'; end if;
  select nome into v_nome from public.oficinas where id = p_oficina and deleted_at is null;
  if not found then raise exception 'Oficina não encontrada'; end if;
  insert into painel.bloqueios (oficina_id, motivo, administrador_id)
  values (p_oficina, trim(p_motivo), p_admin) on conflict (oficina_id) do nothing;
  if not found then raise exception 'A oficina já está bloqueada'; end if;
  insert into painel.registros (administrador_id, acao, oficina_id, descricao)
  values (p_admin, 'bloquear_oficina', p_oficina, 'Bloqueou ' || v_nome || ': ' || trim(p_motivo));
end $$;

create function painel.desbloquear_oficina(p_admin bigint, p_oficina uuid) returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform painel._exigir_administrador(p_admin);
  delete from painel.bloqueios where oficina_id = p_oficina;
  if not found then raise exception 'A oficina não está bloqueada'; end if;
  insert into painel.registros (administrador_id, acao, oficina_id, descricao)
  select p_admin, 'desbloquear_oficina', id, 'Desbloqueou ' || nome from public.oficinas where id = p_oficina;
end $$;

-- O gatilho de `usuarios` continua valendo: o único admin ativo da oficina não pode ser desativado.
create function painel.definir_usuario_ativo(p_admin bigint, p_usuario uuid, p_ativo boolean) returns void
language plpgsql security definer set search_path = '' as $$
declare u public.usuarios%rowtype;
begin
  perform painel._exigir_administrador(p_admin);
  update public.usuarios set ativo = p_ativo where id = p_usuario and deleted_at is null returning * into u;
  if not found then raise exception 'Usuário não encontrado'; end if;
  insert into painel.registros (administrador_id, acao, oficina_id, usuario_id, descricao)
  values (p_admin, case when p_ativo then 'ativar_usuario' else 'desativar_usuario' end, u.oficina_id, u.id,
          case when p_ativo then 'Ativou ' else 'Desativou ' end || u.nome);
end $$;

create function painel.definir_senha_usuario(p_admin bigint, p_usuario uuid, p_nova text) returns void
language plpgsql security definer set search_path = '' as $$
declare u public.usuarios%rowtype;
begin
  perform painel._exigir_administrador(p_admin);
  if p_nova is null or length(p_nova) < 8 then
    raise exception 'A senha deve ter pelo menos 8 caracteres';
  end if;
  select * into u from public.usuarios where id = p_usuario and deleted_at is null;
  if not found then raise exception 'Usuário não encontrado'; end if;
  update auth.users
     set encrypted_password = extensions.crypt(p_nova, extensions.gen_salt('bf')), updated_at = now()
   where id = p_usuario;
  delete from auth.sessions where user_id = p_usuario;
  insert into painel.registros (administrador_id, acao, oficina_id, usuario_id, descricao)
  values (p_admin, 'trocar_senha', u.oficina_id, u.id, 'Definiu uma nova senha para ' || u.nome);
end $$;

revoke all on all functions in schema painel from public, anon, authenticated;
grant execute on all functions in schema painel to painel_app;
revoke execute on function painel._exigir_administrador(bigint) from painel_app;

grant select on painel.v_oficinas, painel.v_usuarios, painel.bloqueios, painel.registros to painel_app;
grant select, insert, update on painel.administradores to painel_app;

-- O painel usa as políticas abaixo; anon e authenticated não têm nem acesso ao esquema.
alter table painel.administradores enable row level security;
alter table painel.bloqueios enable row level security;
alter table painel.registros enable row level security;
create policy administradores_painel on painel.administradores for all to painel_app using (true) with check (true);
create policy bloqueios_painel on painel.bloqueios for select to painel_app using (true);
create policy registros_painel on painel.registros for select to painel_app using (true);
