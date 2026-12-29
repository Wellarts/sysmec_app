-- 029: o orçamento só é aprovado com o laudo escrito e pelo menos uma peça ou serviço incluído.
-- Vale só no momento de aprovar: as OS já aprovadas não mudam.
-- Não altera dados existentes.

-- Em gatilho próprio, para não repetir aqui a função trg_os_before inteira.
create function trg_os_exige_laudo_e_item() returns trigger
language plpgsql security definer set search_path = public as $$
declare v_sem_laudo boolean; v_sem_item boolean;
begin
  if pg_trigger_depth() > 1 or auth.uid() is null
     or coalesce(current_setting('app.desfazer', true), '') = '1' then
    return new;
  end if;
  v_sem_laudo := coalesce(new.laudo, '') !~ '\S';
  v_sem_item := not exists (select 1 from os_itens
                             where os_id = new.id and deleted_at is null);
  if v_sem_laudo and v_sem_item then
    raise exception 'Preencha o laudo e inclua pelo menos uma peça ou serviço antes de aprovar o orçamento';
  elsif v_sem_laudo then
    raise exception 'Preencha o laudo antes de aprovar o orçamento';
  elsif v_sem_item then
    raise exception 'Inclua pelo menos uma peça ou serviço antes de aprovar o orçamento';
  end if;
  return new;
end $$;
revoke all on function trg_os_exige_laudo_e_item() from public, anon, authenticated;
create trigger trg_os_exige_laudo_e_item before update of status on ordens_servico
  for each row when (old.status is distinct from new.status and new.status = 'aprovada')
  execute function trg_os_exige_laudo_e_item();
