-- 034: exclusão de conta e de dados, pedida pelo próprio usuário no app.
--  1. O admin pede a exclusão da oficina. Ela é apagada 7 dias depois; até lá, tudo funciona e qualquer
--     admin pode cancelar. Vale também para a oficina com a assinatura suspensa.
--  2. Qualquer pessoa exclui só o próprio acesso, na hora. O que ela fez na oficina fica, sem o nome dela.
--     O único admin ativo não pode: ele exclui a oficina ou passa a função a outra pessoa.
--  3. No fim do prazo, a função `excluir-oficinas` (supabase/functions) apaga as fotos pelo Storage e chama
--     concluir_exclusao_oficina, que apaga o resto. A migração 035 liga a rotina.
--  4. Do lado do SysMec sobram só os pagamentos da assinatura e, se houve algum, o nome e o documento de
--     quem pagou.
-- Não apaga nada ao ser aplicada. Aplique antes de distribuir a versão do app com "Excluir conta".

-- ---------------------------------------------------------------- 1
create table exclusoes_oficina (
  id uuid primary key default gen_random_uuid(),
  oficina_id uuid not null unique references oficinas (id) on delete cascade,
  solicitada_por uuid references usuarios (id) on delete set null,
  solicitada_em timestamptz not null default now(),
  -- A partir daqui a oficina é apagada e não dá mais para cancelar.
  excluir_em timestamptz not null,
  created_at timestamptz not null default clock_timestamp(),
  updated_at timestamptz not null default clock_timestamp(),
  -- Preenchido = pedido cancelado.
  deleted_at timestamptz
);
create trigger trg_updated_at before insert or update on exclusoes_oficina
  for each row execute function trg_set_updated_at();

-- O app só lê (todos da oficina veem o aviso). Quem grava são as funções abaixo.
alter table exclusoes_oficina enable row level security;
revoke all on exclusoes_oficina from public, anon, authenticated;
grant select on exclusoes_oficina to authenticated;
create policy exclusoes_oficina_select on exclusoes_oficina for select to authenticated
  using (oficina_id = oficina_atual());

create function _exigir_senha(p_senha text) returns void
language plpgsql stable security definer set search_path = '' as $$
begin
  if not exists (select 1 from auth.users u
                  where u.id = auth.uid() and coalesce(u.encrypted_password, '') <> ''
                    and u.encrypted_password = extensions.crypt(coalesce(p_senha, ''), u.encrypted_password)) then
    raise exception 'Senha incorreta';
  end if;
end $$;

create function solicitar_exclusao_oficina(p_senha text, p_nome_oficina text) returns timestamptz
language plpgsql security definer set search_path = public as $$
declare v_oficina uuid := oficina_atual(); v_em timestamptz;
begin
  if v_oficina is null or funcao_atual() is distinct from 'admin' then
    raise exception 'Somente o administrador pode excluir a oficina';
  end if;
  perform _exigir_senha(p_senha);
  if not exists (select 1 from oficinas where id = v_oficina
                    and lower(trim(nome)) = lower(trim(coalesce(p_nome_oficina, '')))) then
    raise exception 'O nome da oficina não confere';
  end if;
  -- Pedir de novo não adia nem antecipa um pedido que já está valendo.
  insert into exclusoes_oficina as e (oficina_id, solicitada_por, excluir_em)
  values (v_oficina, auth.uid(), now() + interval '7 days')
  on conflict (oficina_id) do update
     set solicitada_por = excluded.solicitada_por, solicitada_em = now(),
         excluir_em = excluded.excluir_em, deleted_at = null
   where e.deleted_at is not null;
  select excluir_em into v_em from exclusoes_oficina where oficina_id = v_oficina;
  return v_em;
end $$;

create function cancelar_exclusao_oficina() returns void
language plpgsql security definer set search_path = public as $$
declare v_oficina uuid := oficina_atual();
begin
  if v_oficina is null or funcao_atual() is distinct from 'admin' then
    raise exception 'Somente o administrador pode cancelar a exclusão';
  end if;
  update exclusoes_oficina set deleted_at = now()
   where oficina_id = v_oficina and deleted_at is null and excluir_em > now();
  if not found and exists (select 1 from exclusoes_oficina where oficina_id = v_oficina and deleted_at is null) then
    raise exception 'O prazo para cancelar terminou';
  end if;
end $$;

-- ---------------------------------------------------------------- 2
-- O cadastro da pessoa precisa sobreviver ao login dela: as OS e as vendas apontam para ele.
alter table usuarios drop constraint usuarios_id_fkey;

-- Igual à da 031, menos na exclusão de conta: a assinatura vencida não pode impedir ninguém de sair.
-- O app não consegue ligar este aviso: ele só existe dentro de excluir_minha_conta.
create or replace function trg_exigir_assinatura() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is not null and pg_trigger_depth() = 1
     and coalesce(current_setting('sysmec.excluindo_conta', true), '') <> 'sim'
     and assinatura_suspensa(oficina_atual()) then
    raise exception 'A assinatura da oficina está suspensa. Por enquanto, só é possível consultar'
      using errcode = 'P0402';
  end if;
  return null;
end $$;

create function excluir_minha_conta(p_senha text) returns void
language plpgsql security definer set search_path = public as $$
declare v_id uuid := auth.uid(); u usuarios%rowtype; v_email text;
begin
  if v_id is null then raise exception 'Entre na sua conta de novo'; end if;
  perform _exigir_senha(p_senha);
  select email into v_email from auth.users where id = v_id;
  select * into u from usuarios where id = v_id;
  if found then
    -- Trava a oficina: dois administradores saindo juntos não podem deixá-la sem nenhum.
    perform 1 from oficinas where id = u.oficina_id for update;
    if u.funcao = 'admin' and u.ativo and u.deleted_at is null and not exists (
         select 1 from usuarios x where x.oficina_id = u.oficina_id and x.id <> v_id
            and x.funcao = 'admin' and x.ativo and x.deleted_at is null) then
      raise exception 'Você é o único administrador. Exclua a oficina ou torne outra pessoa administradora antes';
    end if;
    perform set_config('sysmec.excluindo_conta', 'sim', true);
    update mecanicos set usuario_id = null where usuario_id = v_id;
    update convites set email = null
     where oficina_id = u.oficina_id and (usado_por = v_id or lower(email) = lower(v_email));
    update usuarios set nome = 'Usuário excluído', email = null, ativo = false, deleted_at = now()
     where id = v_id;
    perform set_config('sysmec.excluindo_conta', '', true);
    update painel.registros set descricao = 'Registro de usuário que excluiu a conta' where usuario_id = v_id;
  end if;
  delete from auth.users where id = v_id;
end $$;

revoke all on function _exigir_senha(text), solicitar_exclusao_oficina(text, text), cancelar_exclusao_oficina(),
  excluir_minha_conta(text) from public, anon, authenticated;
grant execute on function solicitar_exclusao_oficina(text, text), cancelar_exclusao_oficina(),
  excluir_minha_conta(text) to authenticated;

-- ---------------------------------------------------------------- 3
create table painel.oficinas_excluidas (
  oficina_id uuid primary key,
  solicitada_em timestamptz not null,
  excluida_em timestamptz not null default now(),
  -- Só de quem pagou alguma assinatura, para identificar os pagamentos guardados.
  nome text,
  documento text
);
alter table painel.oficinas_excluidas enable row level security;
revoke all on painel.oficinas_excluidas from public, anon, authenticated;
grant select on painel.oficinas_excluidas to painel_app;
create policy oficinas_excluidas_painel on painel.oficinas_excluidas for select to painel_app using (true);

create function oficinas_para_excluir() returns setof uuid
language sql stable security definer set search_path = '' as $$
  select oficina_id from public.exclusoes_oficina
   where deleted_at is null and excluir_em <= now() order by excluir_em
$$;

-- Até mil por vez: a rotina apaga e pergunta de novo.
create function fotos_para_excluir(p_oficina uuid) returns setof text
language sql stable security definer set search_path = '' as $$
  select o.name from storage.objects o
   where o.bucket_id = 'fotos' and o.name like p_oficina::text || '/%'
     and p_oficina in (select public.oficinas_para_excluir())
   order by o.name limit 1000
$$;

-- Apaga a oficina inteira, ou nada. Percorre as tabelas que têm `oficina_id`, inclusive as que forem criadas
-- depois desta migração, e repete enquanto uma depender da outra.
create function concluir_exclusao_oficina(p_oficina uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare v_pedido timestamptz; v_usuarios uuid[]; v_faltam text[]; v_restam text[]; t text;
begin
  perform 1 from public.oficinas where id = p_oficina for update;
  select solicitada_em into v_pedido from public.exclusoes_oficina
   where oficina_id = p_oficina and deleted_at is null and excluir_em <= now() for update;
  if not found then raise exception 'Esta oficina não está para ser excluída'; end if;
  if exists (select 1 from storage.objects
              where bucket_id = 'fotos' and name like p_oficina::text || '/%') then
    raise exception 'Ainda há fotos da oficina no Storage';
  end if;

  insert into painel.oficinas_excluidas (oficina_id, solicitada_em, nome, documento)
  select o.id, v_pedido, case when p.pagou then o.nome end, case when p.pagou then o.documento end
    from public.oficinas o
    cross join lateral (select exists (
      select 1 from painel.pagamentos_assinatura where oficina_id = o.id) as pagou) p
   where o.id = p_oficina;
  update painel.registros set descricao = 'Registro de oficina excluída' where oficina_id = p_oficina;

  select array_agg(id) into v_usuarios from public.usuarios where oficina_id = p_oficina;
  select array_agg(c.table_name::text) into v_faltam
    from information_schema.columns c join information_schema.tables b using (table_schema, table_name)
   where c.table_schema = 'public' and c.column_name = 'oficina_id' and b.table_type = 'BASE TABLE';
  while v_faltam is not null loop
    v_restam := null;
    foreach t in array v_faltam loop
      begin
        execute format('delete from public.%I where oficina_id = $1', t) using p_oficina;
      exception when foreign_key_violation then
        v_restam := array_append(v_restam, t);
      end;
    end loop;
    if array_length(v_restam, 1) = array_length(v_faltam, 1) then
      raise exception 'Não foi possível apagar: %', array_to_string(v_restam, ', ');
    end if;
    v_faltam := v_restam;
  end loop;
  delete from public.oficinas where id = p_oficina;
  delete from auth.users where id = any (v_usuarios);
end $$;

revoke all on function oficinas_para_excluir(), fotos_para_excluir(uuid), concluir_exclusao_oficina(uuid)
  from public, anon, authenticated;
grant execute on function oficinas_para_excluir(), fotos_para_excluir(uuid), concluir_exclusao_oficina(uuid)
  to service_role;
