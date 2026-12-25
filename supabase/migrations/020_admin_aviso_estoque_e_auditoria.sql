-- 020_admin_aviso_estoque_e_auditoria
-- Base: migrações 001 a 019. O app não precisa mudar.
--
--  1. O único admin ativo da oficina não pode ser excluído (antes só era barrado desativar ou trocar a função).
--  2. O aviso "Sem estoque disponível" dos itens da OS acompanha o estoque: sai quando a peça chega
--     e volta se ela faltar de novo.
--  3. Desfazer um fechamento de caixa fica registrado na auditoria.

-- ---------------------------------------------------------------- 1
create or replace function trg_usuarios_before() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if old.ativo and not new.ativo then
    new.desativado_em := now();
  elsif new.ativo then
    new.desativado_em := null;
  end if;
  if old.funcao = 'admin' and old.ativo and old.deleted_at is null
     and (new.funcao <> 'admin' or not new.ativo or new.deleted_at is not null) then
    if not exists (
      select 1 from usuarios u
      where u.oficina_id = old.oficina_id and u.id <> old.id
        and u.funcao = 'admin' and u.ativo and u.deleted_at is null
    ) then
      raise exception 'A oficina precisa ter ao menos um admin ativo';
    end if;
  end if;
  return new;
end $$;

-- ---------------------------------------------------------------- 2
-- Divide o estoque da peça entre os itens que a reservaram. Quem já tinha a peça garantida continua na
-- frente; depois, o item mais antigo. Fica com o aviso quem não couber no estoque.
create or replace function _atualizar_aviso_estoque(p_peca uuid) returns void
language plpgsql security definer set search_path = public as $$
declare v_estoque numeric;
begin
  select estoque_atual into v_estoque from pecas where id = p_peca for update;
  update os_itens i set aguardando_peca = f.falta
  from (select id, reservado_qtd > 0
               and sum(reservado_qtd) over (order by aguardando_peca, created_at, id) > v_estoque as falta
        from os_itens
        where peca_id = p_peca and (reservado_qtd > 0 or aguardando_peca)) f
  where i.id = f.id and i.aguardando_peca <> f.falta;
end $$;
revoke all on function _atualizar_aviso_estoque(uuid) from public, anon, authenticated;

create or replace function trg_pecas_aviso_estoque() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  perform _atualizar_aviso_estoque(new.id);
  return new;
end $$;
revoke all on function trg_pecas_aviso_estoque() from public, anon, authenticated;

create trigger trg_pecas_aviso_estoque after update on pecas
  for each row when (old.estoque_atual <> new.estoque_atual)
  execute function trg_pecas_aviso_estoque();

create or replace function trg_os_itens_aviso_estoque() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if old.peca_id is not null then perform _atualizar_aviso_estoque(old.peca_id); end if;
  if new.peca_id is not null and new.peca_id is distinct from old.peca_id then
    perform _atualizar_aviso_estoque(new.peca_id);
  end if;
  return new;
end $$;
revoke all on function trg_os_itens_aviso_estoque() from public, anon, authenticated;

create trigger trg_os_itens_aviso_estoque after update on os_itens
  for each row
  when (old.reservado_qtd <> new.reservado_qtd or old.peca_id is distinct from new.peca_id)
  execute function trg_os_itens_aviso_estoque();

-- Igual à anterior, exceto que diminuir a quantidade não apaga mais o aviso por conta própria:
-- quem decide é a conta acima.
create or replace function reservar_pecas_os(p_os uuid) returns void
language plpgsql security definer set search_path = public as $$
declare r record; v_diff numeric; v_disp numeric; v_oficina uuid;
begin
  select oficina_id into v_oficina from ordens_servico where id = p_os;
  if not parametro_bool(v_oficina, 'estoque.reservar_ao_aprovar') then return; end if;
  for r in
    select i.id, i.peca_id, i.quantidade, i.reservado_qtd, (i.deleted_at is not null) as excluido
    from os_itens i
    where i.os_id = p_os and i.tipo = 'peca' and i.peca_id is not null
  loop
    v_diff := (case when r.excluido then 0 else r.quantidade end) - r.reservado_qtd;
    if v_diff <> 0 then
      select estoque_atual - estoque_reservado into v_disp from pecas where id = r.peca_id for update;
      update pecas set estoque_reservado = estoque_reservado + v_diff where id = r.peca_id;
      update os_itens set reservado_qtd = reservado_qtd + v_diff,
                          aguardando_peca = case when v_diff > 0 then v_disp < v_diff else aguardando_peca end
      where id = r.id;
    end if;
  end loop;
end $$;

-- Acerta os avisos que já estiverem errados.
do $$
declare r record;
begin
  for r in select distinct peca_id from os_itens
            where peca_id is not null and (reservado_qtd > 0 or aguardando_peca) order by peca_id loop
    perform _atualizar_aviso_estoque(r.peca_id);
  end loop;
end $$;

-- ---------------------------------------------------------------- 3
-- O app desfaz o fechamento marcando deleted_at. O usuário vem do padrão da coluna usuario_id.
create or replace function trg_fechamentos_caixa_auditar() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  insert into auditoria (oficina_id, acao, entidade, entidade_id)
  values (new.oficina_id, 'desfazer_fechamento_caixa', 'fechamentos_caixa', new.id);
  return new;
end $$;
revoke all on function trg_fechamentos_caixa_auditar() from public, anon, authenticated;

create trigger trg_fechamentos_caixa_auditar after update on fechamentos_caixa
  for each row when (old.deleted_at is null and new.deleted_at is not null)
  execute function trg_fechamentos_caixa_auditar();
