-- 028: checklist de entrada e saída da OS, fotos dos problemas e do comprovante de pagamento.
--  1. Lista de itens por tipo de veículo (igual à do app, em lib/core/util/checklist.dart).
--  2. Uma linha por item do checklist. Na entrada, item com problema exige a foto dele.
--     Como cada item tem no máximo uma foto, o limite por OS é o número de itens.
--  3. Parâmetros que tornam cada checklist obrigatório. Começam desligados.
--  4. Fotos em um espaço fechado, separadas por oficina: quem vê a OS vê as fotos dela,
--     e os comprovantes são só do administrador.
--  5. Foto do comprovante no pagamento.
-- Não altera dados existentes.

-- ---------------------------------------------------------------- 1
create function itens_checklist(p_tipo text, p_etapa text) returns text[]
language sql immutable set search_path = public as $$
  select case
    when p_etapa = 'saida' then
      array['servico_testado', 'pecas_conferidas', 'veiculo_limpo', 'objetos_devolvidos']
    when p_etapa <> 'entrada' then array[]::text[]
    when p_tipo = 'carro' then
      array['pintura', 'vidros_retrovisores', 'luzes', 'pneus', 'freios', 'fluidos', 'bateria', 'painel',
            'combustivel', 'objetos']
    when p_tipo = 'moto' then
      array['pintura', 'retrovisores', 'luzes', 'pneus', 'freios', 'fluidos', 'transmissao', 'bateria',
            'combustivel', 'objetos']
    when p_tipo = 'bicicleta' then
      array['pintura', 'guidao', 'luzes', 'pneus', 'freios', 'transmissao', 'pedais', 'selim', 'suspensao',
            'objetos']
    when p_tipo = 'eletrico' then
      array['pintura', 'guidao', 'luzes', 'pneus', 'freios', 'bateria', 'motor', 'fiacao', 'carga', 'objetos']
    else array[]::text[]
  end
$$;
revoke all on function itens_checklist(text, text) from public, anon, authenticated;

-- ---------------------------------------------------------------- 2
create table os_checklist (
  id uuid primary key default gen_random_uuid(),
  oficina_id uuid not null references oficinas (id),
  os_id uuid not null references ordens_servico (id),
  etapa text not null check (etapa in ('entrada', 'saida')),
  item text not null,
  situacao text not null check (situacao in ('ok', 'problema', 'nao_se_aplica')),
  observacao text check (length(observacao) <= 500),
  foto text,
  preenchido_por uuid references usuarios (id),
  preenchido_em timestamptz not null default clock_timestamp(),
  created_at timestamptz not null default clock_timestamp(),
  updated_at timestamptz not null default clock_timestamp(),
  deleted_at timestamptz,
  constraint os_checklist_item_uq unique (os_id, etapa, item)
);
create index os_checklist_sync_idx on os_checklist (oficina_id, updated_at);

alter table os_checklist enable row level security;
revoke all on os_checklist from anon, authenticated;
grant select, insert, update on os_checklist to authenticated;
create policy os_checklist_select on os_checklist for select to authenticated
  using (oficina_id = oficina_atual()
         and (funcao_atual() in ('admin', 'atendente') or os_do_mecanico(os_id)));
create policy os_checklist_insert on os_checklist for insert to authenticated
  with check (oficina_id = oficina_atual()
              and (funcao_atual() in ('admin', 'atendente') or os_do_mecanico(os_id)));
create policy os_checklist_update on os_checklist for update to authenticated
  using (oficina_id = oficina_atual()
         and (funcao_atual() in ('admin', 'atendente') or os_do_mecanico(os_id)))
  with check (oficina_id = oficina_atual());

-- A foto precisa já ter chegado e ser da própria OS ou do próprio pagamento.
create function _foto_existe(p_foto text, p_pasta text) returns boolean
language sql stable security definer set search_path = public as $$
  select starts_with(p_foto, p_pasta)
     and exists (select 1 from storage.objects where bucket_id = 'fotos' and name = p_foto)
$$;
revoke all on function _foto_existe(text, text) from public, anon, authenticated;

create function trg_os_checklist_before() returns trigger
language plpgsql security definer set search_path = public as $$
declare v_status status_os; v_tipo text;
begin
  if tg_op = 'UPDATE' then
    if row(new.oficina_id, new.os_id, new.etapa, new.item, new.deleted_at)
       is distinct from row(old.oficina_id, old.os_id, old.etapa, old.item, old.deleted_at) then
      raise exception 'Este item do checklist não pode ser trocado nem apagado';
    end if;
    new.created_at := old.created_at;
  else
    new.deleted_at := null;
  end if;

  select o.status, v.tipo::text into v_status, v_tipo
    from ordens_servico o left join veiculos v on v.id = o.veiculo_id
   where o.id = new.os_id;
  if v_status in ('entregue', 'cancelada') or (new.etapa = 'entrada' and v_status = 'concluida') then
    raise exception 'O checklist desta OS já foi encerrado';
  end if;
  if tg_op = 'INSERT' and not new.item = any (itens_checklist(v_tipo, new.etapa)) then
    raise exception 'Este item não faz parte do checklist deste veículo';
  end if;

  new.observacao := nullif(trim(new.observacao), '');
  if new.etapa = 'saida' then new.foto := null; end if;
  if new.etapa = 'entrada' and new.situacao = 'problema' and new.foto is null then
    raise exception 'Tire uma foto do problema para marcar este item';
  end if;
  if new.foto is not null and (tg_op = 'INSERT' or new.foto is distinct from old.foto)
     and not _foto_existe(new.foto, new.oficina_id || '/os/' || new.os_id || '/') then
    raise exception 'A foto do problema não chegou ao servidor. Tire outra foto';
  end if;

  if auth.uid() is not null then
    new.preenchido_por := auth.uid();
    new.preenchido_em := data_do_aparelho(new.preenchido_em);
  end if;
  return new;
end $$;
revoke all on function trg_os_checklist_before() from public, anon, authenticated;

create trigger trg_00_mesma_oficina before insert or update on os_checklist
  for each row execute function trg_mesma_oficina('os_id', 'ordens_servico');
create trigger trg_os_checklist_before before insert or update on os_checklist
  for each row execute function trg_os_checklist_before();
create trigger trg_updated_at before insert or update on os_checklist
  for each row execute function trg_set_updated_at();

-- ---------------------------------------------------------------- 3
insert into parametros_padrao (chave, grupo, tipo, valor, opcoes, descricao) values
  ('os.exigir_checklist_entrada', 'os', 'booleano', 'false', null, 'Só inicia o serviço com o checklist de entrada completo'),
  ('os.exigir_checklist_saida', 'os', 'booleano', 'false', null, 'Só conclui a OS com o checklist de saída completo');
select semear_parametros(id) from oficinas;

create function _faltam_no_checklist(p_os uuid, p_etapa text) returns int
language sql stable security definer set search_path = public as $$
  select count(*)::int
    from ordens_servico o
    join veiculos v on v.id = o.veiculo_id
    cross join lateral unnest(itens_checklist(v.tipo::text, p_etapa)) i
   where o.id = p_os
     and not exists (select 1 from os_checklist c
                      where c.os_id = o.id and c.etapa = p_etapa and c.item = i and c.deleted_at is null)
$$;
revoke all on function _faltam_no_checklist(uuid, text) from public, anon, authenticated;

-- Em gatilho próprio, para não repetir aqui a função trg_os_before inteira.
create function trg_os_exige_checklist() returns trigger
language plpgsql security definer set search_path = public as $$
declare v_faltam int;
begin
  if pg_trigger_depth() > 1 or auth.uid() is null
     or coalesce(current_setting('app.desfazer', true), '') = '1' then
    return new;
  end if;
  -- Só na saída do orçamento ou da aprovação: ligar o parâmetro não trava o serviço já começado.
  if old.status in ('orcamento', 'aprovada') and new.status in ('em_andamento', 'aguardando_peca', 'concluida')
     and parametro_bool(new.oficina_id, 'os.exigir_checklist_entrada') then
    v_faltam := _faltam_no_checklist(new.id, 'entrada');
    if v_faltam > 0 then
      raise exception 'Preencha o checklist de entrada antes de iniciar o serviço. Itens sem resposta: %', v_faltam;
    end if;
  end if;
  if new.status = 'concluida' and parametro_bool(new.oficina_id, 'os.exigir_checklist_saida') then
    v_faltam := _faltam_no_checklist(new.id, 'saida');
    if v_faltam > 0 then
      raise exception 'Preencha o checklist de saída antes de concluir a OS. Itens sem resposta: %', v_faltam;
    end if;
  end if;
  return new;
end $$;
revoke all on function trg_os_exige_checklist() from public, anon, authenticated;
create trigger trg_os_exige_checklist before update of status on ordens_servico
  for each row when (old.status is distinct from new.status) execute function trg_os_exige_checklist();

-- ---------------------------------------------------------------- 4
-- O app envia fotos de até 60 KB (OS) ou 120 KB (comprovante). O limite daqui é uma folga.
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('fotos', 'fotos', false, 204800, array['image/jpeg']);

-- Caminho: <oficina>/os/<os>/<foto>.jpg ou <oficina>/pagamentos/<pagamento>/<foto>.jpg
create function pode_usar_foto(p_nome text) returns boolean
language plpgsql stable security definer set search_path = public as $$
declare v_id uuid; v_oficina uuid := oficina_atual();
begin
  if v_oficina is null
     or p_nome !~ '^[0-9a-f-]{36}/(os|pagamentos)/[0-9a-f-]{36}/[0-9a-f-]{36}\.jpg$'
     or split_part(p_nome, '/', 1) <> v_oficina::text then
    return false;
  end if;
  v_id := split_part(p_nome, '/', 3)::uuid;
  if split_part(p_nome, '/', 2) = 'pagamentos' then
    return funcao_atual() = 'admin'
       and exists (select 1 from pagamentos where id = v_id and oficina_id = v_oficina);
  end if;
  return exists (select 1 from ordens_servico where id = v_id and oficina_id = v_oficina)
     and (funcao_atual() in ('admin', 'atendente') or os_do_mecanico(v_id));
exception when invalid_text_representation then
  return false;
end $$;
revoke all on function pode_usar_foto(text) from public, anon;
grant execute on function pode_usar_foto(text) to authenticated;

-- Sem alterar nem apagar: a foto da entrada é a prova de como o veículo chegou.
create policy fotos_select on storage.objects for select to authenticated
  using (bucket_id = 'fotos' and public.pode_usar_foto(name));
create policy fotos_insert on storage.objects for insert to authenticated
  with check (bucket_id = 'fotos' and public.pode_usar_foto(name));

-- ---------------------------------------------------------------- 5
alter table pagamentos add column foto text;

create function trg_pag_foto() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.foto is not null and (tg_op = 'INSERT' or new.foto is distinct from old.foto)
     and not _foto_existe(new.foto, new.oficina_id || '/pagamentos/' || new.id || '/') then
    raise exception 'A foto do comprovante não chegou ao servidor. Tire outra foto';
  end if;
  return new;
end $$;
revoke all on function trg_pag_foto() from public, anon, authenticated;
create trigger trg_pag_foto before insert or update on pagamentos
  for each row execute function trg_pag_foto();
