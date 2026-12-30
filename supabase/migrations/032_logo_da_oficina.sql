-- 032: logo da oficina, que sai no cabeçalho dos PDFs.
-- Usa a coluna oficinas.logo_url, que já existia sem uso: guarda o caminho no espaço `fotos`.
--  1. Caminho novo: <oficina>/logo/<oficina>/<foto>.jpg. Todos da oficina leem; só o admin envia.
--  2. A logo precisa já ter chegado ao servidor e ser da própria oficina.
-- Não altera dados existentes.

-- ---------------------------------------------------------------- 1
create or replace function pode_usar_foto(p_nome text) returns boolean
language plpgsql stable security definer set search_path = public as $$
declare v_id uuid; v_oficina uuid := oficina_atual();
begin
  if v_oficina is null
     or p_nome !~ '^[0-9a-f-]{36}/(os|pagamentos|logo)/[0-9a-f-]{36}/[0-9a-f-]{36}\.jpg$'
     or split_part(p_nome, '/', 1) <> v_oficina::text then
    return false;
  end if;
  v_id := split_part(p_nome, '/', 3)::uuid;
  if split_part(p_nome, '/', 2) = 'logo' then
    return v_id = v_oficina;
  end if;
  if split_part(p_nome, '/', 2) = 'pagamentos' then
    return funcao_atual() = 'admin'
       and exists (select 1 from pagamentos where id = v_id and oficina_id = v_oficina);
  end if;
  return exists (select 1 from ordens_servico where id = v_id and oficina_id = v_oficina)
     and (funcao_atual() in ('admin', 'atendente') or os_do_mecanico(v_id));
exception when invalid_text_representation then
  return false;
end $$;

alter policy fotos_insert on storage.objects
  with check (bucket_id = 'fotos' and public.pode_usar_foto(name)
              and (split_part(name, '/', 2) <> 'logo' or public.funcao_atual() = 'admin'));

-- ---------------------------------------------------------------- 2
create function trg_oficina_logo() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.logo_url is not null and new.logo_url is distinct from old.logo_url
     and not _foto_existe(new.logo_url, new.id || '/logo/' || new.id || '/') then
    raise exception 'A logo não chegou ao servidor. Escolha a imagem de novo';
  end if;
  return new;
end $$;
revoke all on function trg_oficina_logo() from public, anon, authenticated;
create trigger trg_oficina_logo before update on oficinas
  for each row execute function trg_oficina_logo();
