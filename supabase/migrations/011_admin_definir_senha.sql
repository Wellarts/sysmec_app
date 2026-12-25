create or replace function admin_definir_senha(p_usuario uuid, p_nova text)
returns void
language plpgsql
security definer
set search_path = public, extensions, auth
as $$
begin
  if auth.uid() is null or funcao_atual() is distinct from 'admin' then
    raise exception 'Somente o administrador pode alterar a senha de outro usuário.';
  end if;
  if p_nova is null or length(p_nova) < 8 then
    raise exception 'A senha deve ter pelo menos 8 caracteres.';
  end if;
  if not exists (
    select 1 from usuarios u
    where u.id = p_usuario and u.oficina_id = oficina_atual()
  ) then
    raise exception 'Usuário não encontrado nesta oficina.';
  end if;

  update auth.users
     set encrypted_password = crypt(p_nova, gen_salt('bf')),
         updated_at = now()
   where id = p_usuario;

  if p_usuario <> auth.uid() then
    delete from auth.sessions where user_id = p_usuario;
  end if;
end;
$$;

revoke all on function admin_definir_senha(uuid, text) from public, anon;
grant execute on function admin_definir_senha(uuid, text) to authenticated;
