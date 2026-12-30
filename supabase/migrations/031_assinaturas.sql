-- 031_assinaturas
-- Base: migrações 001 a 030. Planos, situação da assinatura de cada oficina e registro dos pagamentos.
--
--  1. Três planos com todos os recursos; muda só o número de usuários ativos.
--  2. Oficina nova ganha 14 dias de teste no Profissional. As que já existem ganham 60.
--  3. Pagamento vencido: 7 dias de tolerância. Depois disso (ou no fim do teste) a oficina só consulta:
--     as gravações são recusadas com P0402 e o app guarda a fila até a assinatura voltar.
--  4. Passar do limite de usuários é recusado com P0403.
--  5. O painel registra os pagamentos à mão. Nenhum dinheiro passa por aqui.
--
-- Para mudar um preço, altere `planos`: vale para os próximos pagamentos.

-- ---------------------------------------------------------------- 1
create table planos (
  id text primary key,
  nome text not null,
  ordem int not null,
  max_usuarios int not null check (max_usuarios > 0),
  mensal_centavos bigint not null check (mensal_centavos > 0),
  anual_centavos bigint not null check (anual_centavos > 0),
  created_at timestamptz not null default clock_timestamp(),
  updated_at timestamptz not null default clock_timestamp(),
  deleted_at timestamptz
);

insert into planos (id, nome, ordem, max_usuarios, mensal_centavos, anual_centavos) values
  ('essencial',    'Essencial',    1,  2,  6990,  69900),
  ('profissional', 'Profissional', 2,  5, 11990, 119900),
  ('equipe',       'Equipe',       3, 15, 18990, 189900);

create table assinaturas (
  id uuid primary key default gen_random_uuid(),
  oficina_id uuid not null unique references oficinas (id) on delete cascade,
  plano_id text not null references planos (id),
  ciclo text not null default 'mensal' check (ciclo in ('mensal', 'anual')),
  teste boolean not null default true,
  -- Último dia pago (ou do teste), inclusive.
  valida_ate date not null,
  -- Primeiro dia em que a oficina só consulta. O teste não tem tolerância.
  suspensa_em date generated always as (valida_ate + case when teste then 1 else 8 end) stored,
  created_at timestamptz not null default clock_timestamp(),
  updated_at timestamptz not null default clock_timestamp(),
  deleted_at timestamptz
);

create trigger trg_updated_at before insert or update on planos
  for each row execute function trg_set_updated_at();
create trigger trg_updated_at before insert or update on assinaturas
  for each row execute function trg_set_updated_at();

-- O app só lê. Quem grava é o painel, pelas funções do item 5.
alter table planos enable row level security;
alter table assinaturas enable row level security;
revoke all on planos, assinaturas from public, anon, authenticated;
grant select on planos, assinaturas to authenticated;
create policy planos_select on planos for select to authenticated using (true);
create policy assinaturas_select on assinaturas for select to authenticated
  using (oficina_id = oficina_atual());

create function _hoje_brasil() returns date
language sql stable set search_path = public as $$
  select (now() at time zone 'America/Sao_Paulo')::date
$$;

-- ---------------------------------------------------------------- 2
create function trg_oficina_assinatura() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  insert into assinaturas (oficina_id, plano_id, valida_ate)
  values (new.id, 'profissional', _hoje_brasil() + 14);
  return new;
end $$;
create trigger trg_oficina_assinatura after insert on oficinas
  for each row execute function trg_oficina_assinatura();

insert into assinaturas (oficina_id, plano_id, valida_ate)
select id, 'profissional', _hoje_brasil() + 60 from oficinas;

-- ---------------------------------------------------------------- 3
create function assinatura_suspensa(p_oficina uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from assinaturas where oficina_id = p_oficina and suspensa_em <= _hoje_brasil())
$$;

-- Vale para o que o usuário grava, direto ou por função. O que os gatilhos fazem em seguida e o que o
-- painel faz (sem usuário logado) não passa por aqui.
create function trg_exigir_assinatura() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is not null and pg_trigger_depth() = 1 and assinatura_suspensa(oficina_atual()) then
    raise exception 'A assinatura da oficina está suspensa. Por enquanto, só é possível consultar'
      using errcode = 'P0402';
  end if;
  return null;
end $$;

-- `usuarios` fica de fora: o admin precisa poder desativar alguém para caber em um plano menor. Ativar é
-- conferido no item 4. As fotos também: elas só servem com o registro, que espera na fila.
do $$
declare t text;
begin
  for t in select c.table_name from information_schema.columns c
             join information_schema.tables b using (table_schema, table_name)
            where c.table_schema = 'public' and c.column_name = 'oficina_id' and b.table_type = 'BASE TABLE'
              and c.table_name not in ('usuarios', 'assinaturas')
           union all select 'oficinas' loop
    execute format('create trigger trg_exigir_assinatura before insert or update on public.%I
                      for each statement execute function trg_exigir_assinatura()', t);
  end loop;
end $$;

-- ---------------------------------------------------------------- 4
-- Trava a assinatura enquanto confere, para dois convites aceitos juntos não passarem do limite.
create function _exigir_vaga(p_oficina uuid, p_usuario uuid) returns void
language plpgsql security definer set search_path = public as $$
declare v_plano text; v_max int;
begin
  select plano_id into v_plano from assinaturas where oficina_id = p_oficina for update;
  if not found then return; end if;
  if assinatura_suspensa(p_oficina) then
    raise exception 'A assinatura da oficina está suspensa. Não é possível incluir nem reativar usuários'
      using errcode = 'P0402';
  end if;
  select max_usuarios into v_max from planos where id = v_plano;
  if (select count(*) from usuarios where oficina_id = p_oficina and ativo and deleted_at is null
                                      and id is distinct from p_usuario) >= v_max then
    raise exception 'O plano da oficina permite até % usuários ativos. Desative um usuário ou mude de plano', v_max
      using errcode = 'P0403';
  end if;
end $$;

create function trg_usuarios_limite() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.ativo and new.deleted_at is null
     and (tg_op = 'INSERT' or not old.ativo or old.deleted_at is not null) then
    perform _exigir_vaga(new.oficina_id, new.id);
  end if;
  return new;
end $$;
create trigger trg_usuarios_limite before insert or update on usuarios
  for each row execute function trg_usuarios_limite();

-- Avisa ao criar o convite, e não só quando o convidado tenta entrar.
create function trg_convites_limite() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  perform _exigir_vaga(new.oficina_id, null);
  return new;
end $$;
create trigger trg_convites_limite before insert on convites
  for each row execute function trg_convites_limite();

revoke all on function _hoje_brasil(), trg_oficina_assinatura(), assinatura_suspensa(uuid),
  trg_exigir_assinatura(), _exigir_vaga(uuid, uuid), trg_usuarios_limite(), trg_convites_limite()
  from public, anon, authenticated;

-- ---------------------------------------------------------------- 5
-- Sem chave estrangeira para a oficina: o registro sobrevive a ela.
create table painel.pagamentos_assinatura (
  id bigint generated always as identity primary key,
  oficina_id uuid not null,
  administrador_id bigint not null references painel.administradores (id),
  plano_id text not null references public.planos (id),
  ciclo text not null check (ciclo in ('mensal', 'anual')),
  valor_centavos bigint not null check (valor_centavos >= 0),
  pago_em date not null,
  inicio date not null,
  fim date not null,
  observacao text,
  created_at timestamptz not null default now()
);
create index pagamentos_assinatura_oficina_idx on painel.pagamentos_assinatura (oficina_id, created_at desc);

create view painel.v_planos as
select id, nome, ordem, max_usuarios, mensal_centavos, anual_centavos
from public.planos where deleted_at is null;

create view painel.v_assinaturas as
select a.oficina_id, o.nome as oficina_nome, a.plano_id, p.nome as plano_nome, p.max_usuarios,
       (select count(*) from public.usuarios u
         where u.oficina_id = a.oficina_id and u.ativo and u.deleted_at is null) as usuarios_ativos,
       a.ciclo, a.teste, a.valida_ate, a.suspensa_em,
       case when a.suspensa_em <= public._hoje_brasil() then 'suspensa'
            when a.valida_ate < public._hoje_brasil() then 'atrasada'
            when a.teste then 'teste'
            else 'em_dia' end as situacao
from public.assinaturas a
join public.oficinas o on o.id = a.oficina_id and o.deleted_at is null
join public.planos p on p.id = a.plano_id;

-- Trava a assinatura e confere se os usuários ativos cabem no plano. Quem escolhe quem sai é o admin da oficina.
create function painel._conferir_plano(p_oficina uuid, p_plano text) returns public.assinaturas
language plpgsql security definer set search_path = '' as $$
declare a public.assinaturas%rowtype; v_max int; v_ativos int;
begin
  select * into a from public.assinaturas where oficina_id = p_oficina for update;
  if not found then raise exception 'Oficina não encontrada'; end if;
  select max_usuarios into v_max from public.planos where id = p_plano and deleted_at is null;
  if not found then raise exception 'Plano não encontrado'; end if;
  select count(*) into v_ativos from public.usuarios
   where oficina_id = p_oficina and ativo and deleted_at is null;
  if v_ativos > v_max and p_plano <> a.plano_id then
    raise exception 'A oficina tem % usuários ativos e o plano permite %. Peça ao administrador dela para desativar %',
      v_ativos, v_max, v_ativos - v_max;
  end if;
  return a;
end $$;

-- Registra um pagamento já recebido e devolve até quando a assinatura vale. O período novo começa no fim do
-- atual, mesmo na tolerância ou no teste; se a oficina estava suspensa, começa hoje.
-- Sem valor informado, usa o preço do plano.
create function painel.registrar_pagamento_assinatura(
  p_admin bigint, p_oficina uuid, p_plano text, p_ciclo text, p_pago_em date,
  p_valor_centavos bigint default null, p_observacao text default null) returns date
language plpgsql security definer set search_path = '' as $$
declare
  a public.assinaturas%rowtype; p public.planos%rowtype; v_hoje date := public._hoje_brasil();
  v_inicio date; v_fim date; v_valor bigint;
begin
  perform painel._exigir_administrador(p_admin);
  if p_ciclo is null or p_ciclo not in ('mensal', 'anual') then raise exception 'Escolha mensal ou anual'; end if;
  if p_pago_em is null or p_pago_em > v_hoje then raise exception 'Data do pagamento inválida'; end if;
  a := painel._conferir_plano(p_oficina, p_plano);
  select * into p from public.planos where id = p_plano;
  v_valor := coalesce(p_valor_centavos, case p_ciclo when 'anual' then p.anual_centavos else p.mensal_centavos end);
  if v_valor < 0 then raise exception 'Valor inválido'; end if;
  v_inicio := case when a.suspensa_em <= v_hoje then v_hoje else a.valida_ate + 1 end;
  v_fim := (v_inicio + case p_ciclo when 'anual' then interval '1 year' else interval '1 month' end)::date - 1;

  update public.assinaturas set plano_id = p_plano, ciclo = p_ciclo, teste = false, valida_ate = v_fim
   where id = a.id;
  insert into painel.pagamentos_assinatura (oficina_id, administrador_id, plano_id, ciclo, valor_centavos,
                                            pago_em, inicio, fim, observacao)
  values (p_oficina, p_admin, p_plano, p_ciclo, v_valor, p_pago_em, v_inicio, v_fim,
          nullif(trim(p_observacao), ''));
  insert into painel.registros (administrador_id, acao, oficina_id, descricao)
  values (p_admin, 'registrar_pagamento', p_oficina,
          'Registrou pagamento do plano ' || p.nome || ' (' || p_ciclo || '), válido até ' || to_char(v_fim, 'DD/MM/YYYY'));
  return v_fim;
end $$;

-- Correção ou cortesia, sem pagamento.
create function painel.ajustar_assinatura(p_admin bigint, p_oficina uuid, p_plano text, p_valida_ate date,
                                          p_motivo text) returns void
language plpgsql security definer set search_path = '' as $$
declare a public.assinaturas%rowtype;
begin
  perform painel._exigir_administrador(p_admin);
  if nullif(trim(p_motivo), '') is null then raise exception 'Informe o motivo do ajuste'; end if;
  if p_valida_ate is null then raise exception 'Informe até quando a assinatura vale'; end if;
  a := painel._conferir_plano(p_oficina, p_plano);
  update public.assinaturas set plano_id = p_plano, valida_ate = p_valida_ate where id = a.id;
  insert into painel.registros (administrador_id, acao, oficina_id, descricao)
  values (p_admin, 'ajustar_assinatura', p_oficina,
          'Ajustou a assinatura para ' || p_plano || ', válida até ' || to_char(p_valida_ate, 'DD/MM/YYYY')
          || ': ' || trim(p_motivo));
end $$;

revoke all on function painel._conferir_plano(uuid, text),
  painel.registrar_pagamento_assinatura(bigint, uuid, text, text, date, bigint, text),
  painel.ajustar_assinatura(bigint, uuid, text, date, text) from public, anon, authenticated;
grant execute on function
  painel.registrar_pagamento_assinatura(bigint, uuid, text, text, date, bigint, text),
  painel.ajustar_assinatura(bigint, uuid, text, date, text) to painel_app;
-- A visão chama esta função com o papel de quem consulta.
grant execute on function public._hoje_brasil() to painel_app;

grant select on painel.v_planos, painel.v_assinaturas, painel.pagamentos_assinatura to painel_app;
alter table painel.pagamentos_assinatura enable row level security;
create policy pagamentos_assinatura_painel on painel.pagamentos_assinatura for select to painel_app using (true);
