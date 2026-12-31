-- 036: cobrança da assinatura pelo Asaas.
--  1. Cada contratação vira uma assinatura no Asaas, que gera as cobranças. O dinheiro não passa por aqui.
--  2. Os avisos do Asaas chegam pela função `asaas-webhook`. Cada um é guardado uma vez, e cada cobrança paga
--     renova a oficina uma única vez, mesmo com avisos repetidos ou fora de ordem.
--  3. O que precisa ser cancelado no Asaas entra em `asaas_tarefas`; a função `asaas-rotina` executa.
--  4. O registro manual continua, e cancela a cobrança do mesmo período no Asaas.
--  5. Marcar a exclusão da oficina encerra a cobrança na hora.
-- Só os dados: nada é cobrado ao aplicar. A migração 037 liga a rotina.

-- ---------------------------------------------------------------- 1
-- Sem chave estrangeira para a oficina: estes registros sobrevivem a ela, como os pagamentos.
create table painel.asaas_contratacoes (
  -- Vai para o Asaas como `externalReference`.
  id uuid primary key default gen_random_uuid(),
  oficina_id uuid not null,
  plano_id text not null references public.planos (id),
  ciclo text not null check (ciclo in ('mensal', 'anual')),
  valor_centavos bigint not null check (valor_centavos > 0),
  situacao text not null default 'preparada' check (situacao in ('preparada', 'ativa', 'cancelada')),
  -- Enquanto não passa, outro toque no botão não cria uma segunda assinatura.
  em_andamento_ate timestamptz,
  assinatura_id text unique,
  created_at timestamptz not null default now()
);
create unique index asaas_contratacoes_ativa_uq on painel.asaas_contratacoes (oficina_id) where situacao = 'ativa';
create index asaas_contratacoes_oficina_idx on painel.asaas_contratacoes (oficina_id);

create table painel.asaas_cobrancas (
  id text primary key,
  oficina_id uuid not null,
  contratacao_id uuid not null references painel.asaas_contratacoes (id),
  situacao text not null check (situacao in ('aguardando', 'paga', 'vencida', 'recusada', 'estornada', 'cancelada')),
  valor_centavos bigint not null,
  vencimento date not null,
  -- UNDEFINED = quem paga ainda vai escolher.
  forma text not null default 'UNDEFINED',
  link text,
  pago_em date,
  -- Hora do último aviso aplicado, no relógio do Asaas.
  aviso_em timestamp not null default '-infinity',
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index asaas_cobrancas_oficina_idx on painel.asaas_cobrancas (oficina_id, vencimento desc);

create table painel.asaas_avisos (
  id text primary key,
  tipo text not null,
  dados jsonb not null,
  recebido_em timestamptz not null default now(),
  processado_em timestamptz,
  tentativas int not null default 0,
  erro text
);
create index asaas_avisos_pendentes_idx on painel.asaas_avisos (recebido_em) where processado_em is null;

create table painel.asaas_tarefas (
  id bigint generated always as identity primary key,
  tipo text not null check (tipo in ('cancelar_cobranca', 'cancelar_assinatura')),
  asaas_id text not null,
  oficina_id uuid not null,
  tentativas int not null default 0,
  erro text,
  feita_em timestamptz,
  created_at timestamptz not null default now(),
  unique (tipo, asaas_id)
);

-- Pagamento e histórico sem administrador = feito pelo Asaas.
alter table painel.pagamentos_assinatura
  alter column administrador_id drop not null,
  add column cobranca_id text unique references painel.asaas_cobrancas (id),
  add constraint pagamentos_assinatura_origem check (administrador_id is not null or cobranca_id is not null);
alter table painel.registros alter column administrador_id drop not null;

-- ---------------------------------------------------------------- 2
create function painel._cancelar_contratacao(p_contratacao uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare c painel.asaas_contratacoes%rowtype;
begin
  update painel.asaas_contratacoes set situacao = 'cancelada', em_andamento_ate = null
   where id = p_contratacao returning * into c;
  update painel.asaas_cobrancas set situacao = 'cancelada', updated_at = now()
   where contratacao_id = p_contratacao and situacao in ('aguardando', 'vencida', 'recusada');
  if c.assinatura_id is not null then
    insert into painel.asaas_tarefas (tipo, asaas_id, oficina_id)
    values ('cancelar_assinatura', c.assinatura_id, c.oficina_id) on conflict do nothing;
  end if;
end $$;

-- Grava a cobrança como o Asaas a descreve. Aviso mais velho que o último aplicado não muda nada.
create function painel._salvar_cobranca(p_contratacao uuid, p_tipo text, p_em timestamp, p jsonb) returns void
language plpgsql security definer set search_path = '' as $$
declare v_situacao text; v_oficina uuid;
begin
  select oficina_id into strict v_oficina from painel.asaas_contratacoes where id = p_contratacao;
  v_situacao := case
    when p_tipo = 'PAYMENT_DELETED' or (p ->> 'deleted')::boolean then 'cancelada'
    when p ->> 'status' in ('REFUNDED', 'REFUND_REQUESTED', 'REFUND_IN_PROGRESS', 'CHARGEBACK_REQUESTED',
                            'CHARGEBACK_DISPUTE', 'AWAITING_CHARGEBACK_REVERSAL')
         or p_tipo = 'PAYMENT_PARTIALLY_REFUNDED' then 'estornada'
    when p ->> 'status' in ('CONFIRMED', 'RECEIVED', 'RECEIVED_IN_CASH', 'DUNNING_RECEIVED') then 'paga'
    when p_tipo in ('PAYMENT_CREDIT_CARD_CAPTURE_REFUSED', 'PAYMENT_REPROVED_BY_RISK_ANALYSIS') then 'recusada'
    when p ->> 'status' in ('OVERDUE', 'DUNNING_REQUESTED') then 'vencida'
    else 'aguardando' end;
  insert into painel.asaas_cobrancas as x
    (id, oficina_id, contratacao_id, situacao, valor_centavos, vencimento, forma, link, pago_em, aviso_em)
  values (p ->> 'id', v_oficina, p_contratacao, v_situacao, round((p ->> 'value')::numeric * 100),
          (p ->> 'dueDate')::date, coalesce(p ->> 'billingType', 'UNDEFINED'), p ->> 'invoiceUrl',
          case when v_situacao in ('paga', 'estornada') then
            coalesce(p ->> 'clientPaymentDate', p ->> 'confirmedDate', p ->> 'paymentDate')::date end, p_em)
  on conflict (id) do update
     set situacao = excluded.situacao, valor_centavos = excluded.valor_centavos, vencimento = excluded.vencimento,
         forma = excluded.forma, link = coalesce(excluded.link, x.link), pago_em = coalesce(excluded.pago_em, x.pago_em),
         aviso_em = excluded.aviso_em, updated_at = now()
   -- No mesmo segundo, "criada" não pode apagar "paga".
   where excluded.aviso_em > x.aviso_em
      or (excluded.aviso_em = x.aviso_em and x.situacao in ('aguardando', 'vencida', 'recusada'));
end $$;

-- Renova a oficina com a cobrança paga. O dinheiro já entrou: aqui não se recusa por limite de usuários.
create function painel._creditar_cobranca(p_cobranca text) returns void
language plpgsql security definer set search_path = '' as $$
declare
  k painel.asaas_cobrancas%rowtype; c painel.asaas_contratacoes%rowtype; a public.assinaturas%rowtype;
  v_hoje date := public._hoje_brasil(); v_inicio date; v_fim date; v_periodo interval;
begin
  select * into k from painel.asaas_cobrancas where id = p_cobranca for update;
  if k.situacao is distinct from 'paga'
     or exists (select 1 from painel.pagamentos_assinatura where cobranca_id = p_cobranca) then
    return;
  end if;
  select * into strict c from painel.asaas_contratacoes where id = k.contratacao_id;
  select * into a from public.assinaturas where oficina_id = k.oficina_id for update;
  if not found then raise exception 'Cobrança paga de uma oficina que não existe mais'; end if;
  v_periodo := case c.ciclo when 'anual' then interval '1 year' else interval '1 month' end;
  if a.suspensa_em <= v_hoje then
    -- Vai até o dia do próximo vencimento, para a oficina não aparecer como vencida na véspera.
    v_inicio := v_hoje;
    v_fim := (v_hoje + v_periodo)::date;
  else
    v_inicio := a.valida_ate + 1;
    -- As duas contas só diferem no fim do mês. A maior acompanha o vencimento do Asaas (31/01, 28/02, 31/03).
    v_fim := greatest((a.valida_ate + v_periodo)::date, (v_inicio + v_periodo)::date - 1);
  end if;
  update public.assinaturas set plano_id = c.plano_id, ciclo = c.ciclo, teste = false, valida_ate = v_fim
   where id = a.id;
  insert into painel.pagamentos_assinatura (oficina_id, plano_id, ciclo, valor_centavos, pago_em, inicio, fim, cobranca_id)
  values (k.oficina_id, c.plano_id, c.ciclo, k.valor_centavos, least(coalesce(k.pago_em, v_hoje), v_hoje),
          v_inicio, v_fim, k.id);
  insert into painel.registros (acao, oficina_id, descricao)
  select 'registrar_pagamento', k.oficina_id, 'O Asaas confirmou o pagamento do plano ' || nome || ' (' || c.ciclo
         || '), válido até ' || to_char(v_fim, 'DD/MM/YYYY') from public.planos where id = c.plano_id;
end $$;

create function painel._aplicar_aviso(p_tipo text, d jsonb) returns void
language plpgsql security definer set search_path = '' as $$
declare c painel.asaas_contratacoes%rowtype; p jsonb := d -> 'payment'; v_antes text; v_depois text;
begin
  if p_tipo in ('SUBSCRIPTION_DELETED', 'SUBSCRIPTION_INACTIVATED') then
    -- Encerrada direto no site do Asaas.
    select * into c from painel.asaas_contratacoes
     where assinatura_id = d -> 'subscription' ->> 'id' and situacao = 'ativa';
    if found then perform painel._cancelar_contratacao(c.id); end if;
    return;
  end if;
  if p is null then return; end if;
  -- A mesma conta do Asaas pode ter cobranças que não são do SysMec: essas não casam e são ignoradas.
  select * into c from painel.asaas_contratacoes
   where assinatura_id = p ->> 'subscription' or id::text = p ->> 'externalReference' limit 1;
  if not found then return; end if;
  if c.assinatura_id is null and p ->> 'subscription' is not null then
    update painel.asaas_contratacoes set assinatura_id = p ->> 'subscription' where id = c.id;
  end if;
  select situacao into v_antes from painel.asaas_cobrancas where id = p ->> 'id' for update;
  perform painel._salvar_cobranca(c.id, p_tipo, coalesce((d ->> 'dateCreated')::timestamp, now()::timestamp), p);
  perform painel._creditar_cobranca(p ->> 'id');
  select situacao into v_depois from painel.asaas_cobrancas where id = p ->> 'id';
  if v_depois = 'estornada' and v_antes is distinct from 'estornada' then
    -- Só avisa. Quem decide sobre a assinatura é o administrador do painel.
    insert into painel.registros (acao, oficina_id, descricao)
    values ('estorno_asaas', c.oficina_id, 'O Asaas informou estorno ou contestação da cobrança ' || (p ->> 'id'));
  end if;
  if c.situacao = 'cancelada' and v_depois in ('aguardando', 'vencida', 'recusada') then
    -- Assinatura criada no Asaas depois de encerrada aqui.
    perform painel._cancelar_contratacao(c.id);
  end if;
end $$;

-- Uma falha fica no aviso, para a rotina tentar de novo e o painel mostrar.
create function painel._processar_aviso(p_id text) returns void
language plpgsql security definer set search_path = '' as $$
declare a painel.asaas_avisos%rowtype;
begin
  select * into a from painel.asaas_avisos where id = p_id for update;
  if not found or a.processado_em is not null then return; end if;
  begin
    perform painel._aplicar_aviso(a.tipo, a.dados);
    update painel.asaas_avisos set processado_em = now(), erro = null, tentativas = tentativas + 1 where id = p_id;
  exception when others then
    update painel.asaas_avisos set erro = sqlerrm, tentativas = tentativas + 1 where id = p_id;
  end;
end $$;

-- ---------------------------------------------------------------- 3
-- Usadas pelas funções do Supabase (service_role).

-- Reserva a contratação e devolve o que o Asaas precisa. Repetir o pedido devolve a mesma reserva.
create function asaas_preparar(p_usuario uuid, p_plano text, p_ciclo text, p_documento text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  u public.usuarios%rowtype; o public.oficinas%rowtype; p public.planos%rowtype; a public.assinaturas%rowtype;
  c painel.asaas_contratacoes%rowtype; v_doc text := regexp_replace(coalesce(p_documento, ''), '\D', '', 'g');
  v_valor bigint; v_ativos int;
begin
  select * into u from public.usuarios
   where id = p_usuario and ativo and deleted_at is null and funcao = 'admin'
     and not exists (select 1 from painel.bloqueios b where b.oficina_id = usuarios.oficina_id);
  if not found then raise exception 'Somente o administrador da oficina pode contratar'; end if;
  if p_ciclo is null or p_ciclo not in ('mensal', 'anual') then raise exception 'Escolha mensal ou anual'; end if;
  if length(v_doc) not in (11, 14) then raise exception 'Informe o CPF ou CNPJ de quem vai pagar'; end if;
  select * into p from public.planos where id = p_plano and deleted_at is null;
  if not found then raise exception 'Plano não encontrado'; end if;
  select * into strict a from public.assinaturas where oficina_id = u.oficina_id for update;
  if exists (select 1 from public.exclusoes_oficina where oficina_id = u.oficina_id and deleted_at is null) then
    raise exception 'A oficina está marcada para exclusão. Cancele a exclusão antes de contratar';
  end if;
  select count(*) into v_ativos from public.usuarios
   where oficina_id = u.oficina_id and ativo and deleted_at is null;
  if v_ativos > p.max_usuarios then
    raise exception 'O plano % permite % usuários ativos e a oficina tem %. Desative antes quem não vai continuar',
      p.nome, p.max_usuarios, v_ativos;
  end if;
  select * into strict o from public.oficinas where id = u.oficina_id;
  if nullif(trim(o.documento), '') is null then
    update public.oficinas set documento = v_doc where id = o.id;
  end if;

  v_valor := case p_ciclo when 'anual' then p.anual_centavos else p.mensal_centavos end;
  select * into c from painel.asaas_contratacoes
   where oficina_id = o.id and situacao = 'ativa' and plano_id = p_plano and ciclo = p_ciclo and valor_centavos = v_valor;
  if not found then
    if exists (select 1 from painel.asaas_contratacoes where oficina_id = o.id and em_andamento_ate > now()) then
      raise exception 'A contratação já está em andamento. Tente de novo em um minuto';
    end if;
    select * into c from painel.asaas_contratacoes
     where oficina_id = o.id and situacao = 'preparada' and plano_id = p_plano and ciclo = p_ciclo
       and valor_centavos = v_valor order by created_at desc limit 1;
    if found then
      update painel.asaas_contratacoes set em_andamento_ate = now() + interval '1 minute' where id = c.id;
    else
      insert into painel.asaas_contratacoes (oficina_id, plano_id, ciclo, valor_centavos, em_andamento_ate)
      values (o.id, p_plano, p_ciclo, v_valor, now() + interval '1 minute') returning * into c;
    end if;
  end if;
  return jsonb_build_object('contratacao', c.id, 'ativa', c.situacao = 'ativa', 'oficina', o.id, 'nome', o.nome,
    'documento', v_doc, 'plano', p.nome, 'ciclo', c.ciclo, 'valor_centavos', c.valor_centavos,
    -- No fim do que já está pago (ou do teste). O período novo começa no dia seguinte.
    'vencimento', greatest(a.valida_ate, public._hoje_brasil()));
end $$;

-- Libera a reserva quando o Asaas recusou, para corrigir e tentar de novo sem esperar.
create function asaas_liberar(p_contratacao uuid) returns void
language sql security definer set search_path = '' as $$
  update painel.asaas_contratacoes set em_andamento_ate = null where id = p_contratacao
$$;

-- A assinatura existe no Asaas: passa a valer aqui e encerra a anterior, se houver.
create function asaas_ativar(p_contratacao uuid, p_assinatura text, p_cobranca jsonb) returns void
language plpgsql security definer set search_path = '' as $$
declare c painel.asaas_contratacoes%rowtype; v_outra uuid;
begin
  perform 1 from public.assinaturas
   where oficina_id = (select oficina_id from painel.asaas_contratacoes where id = p_contratacao) for update;
  update painel.asaas_contratacoes set assinatura_id = p_assinatura, em_andamento_ate = null
   where id = p_contratacao returning * into strict c;
  if c.situacao = 'cancelada' then
    perform painel._cancelar_contratacao(c.id);
    return;
  end if;
  for v_outra in select id from painel.asaas_contratacoes
                  where oficina_id = c.oficina_id and id <> c.id and situacao <> 'cancelada' loop
    perform painel._cancelar_contratacao(v_outra);
  end loop;
  update painel.asaas_contratacoes set situacao = 'ativa' where id = c.id;
  if p_cobranca is not null then
    perform painel._salvar_cobranca(c.id, '', '-infinity', p_cobranca);
  end if;
end $$;

create function asaas_receber_aviso(p_id text, p_tipo text, p_dados jsonb) returns void
language plpgsql security definer set search_path = '' as $$
begin
  insert into painel.asaas_avisos (id, tipo, dados) values (p_id, p_tipo, p_dados) on conflict do nothing;
  perform painel._processar_aviso(p_id);
end $$;

create function asaas_reprocessar_avisos() returns void
language plpgsql security definer set search_path = '' as $$
declare v_id text;
begin
  for v_id in select id from painel.asaas_avisos
               where processado_em is null and tentativas < 20 order by recebido_em limit 100 loop
    perform painel._processar_aviso(v_id);
  end loop;
end $$;

create function asaas_tarefas_pendentes() returns table (id bigint, tipo text, asaas_id text)
language sql stable security definer set search_path = '' as $$
  select t.id, t.tipo, t.asaas_id from painel.asaas_tarefas t
   where t.feita_em is null and t.tentativas < 100 order by t.tentativas, t.id limit 50
$$;

create function asaas_concluir_tarefa(p_id bigint, p_erro text) returns void
language sql security definer set search_path = '' as $$
  update painel.asaas_tarefas
     set tentativas = tentativas + 1, erro = p_erro, feita_em = case when p_erro is null then now() end
   where id = p_id and feita_em is null
$$;

create function asaas_ha_pendencias() returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.asaas_tarefas_pendentes())
      or exists (select 1 from painel.asaas_avisos where processado_em is null and tentativas < 20)
$$;

revoke all on function asaas_preparar(uuid, text, text, text), asaas_liberar(uuid), asaas_ativar(uuid, text, jsonb),
  asaas_receber_aviso(text, text, jsonb), asaas_reprocessar_avisos(), asaas_tarefas_pendentes(),
  asaas_concluir_tarefa(bigint, text), asaas_ha_pendencias() from public, anon, authenticated;
grant execute on function asaas_preparar(uuid, text, text, text), asaas_liberar(uuid), asaas_ativar(uuid, text, jsonb),
  asaas_receber_aviso(text, text, jsonb), asaas_reprocessar_avisos(), asaas_tarefas_pendentes(),
  asaas_concluir_tarefa(bigint, text) to service_role;

-- Usadas pelo app (administrador da oficina).
create function minha_cobranca() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare c painel.asaas_contratacoes%rowtype;
begin
  if public.funcao_atual() is distinct from 'admin' then
    raise exception 'Somente o administrador pode ver a cobrança';
  end if;
  select * into c from painel.asaas_contratacoes
   where oficina_id = public.oficina_atual() and situacao = 'ativa';
  if not found then return null; end if;
  return jsonb_build_object('plano_id', c.plano_id, 'ciclo', c.ciclo, 'valor_centavos', c.valor_centavos,
    'cobranca', (select jsonb_build_object('situacao', k.situacao, 'valor_centavos', k.valor_centavos,
                                           'vencimento', k.vencimento, 'link', k.link)
                   from painel.asaas_cobrancas k
                  where k.contratacao_id = c.id and k.situacao in ('aguardando', 'vencida', 'recusada')
                  order by k.vencimento, k.id limit 1));
end $$;

-- Para de cobrar. O que já foi pago continua valendo até o fim.
create function cancelar_renovacao() returns void
language plpgsql security definer set search_path = '' as $$
declare v_id uuid; v_oficina uuid := public.oficina_atual();
begin
  if v_oficina is null or public.funcao_atual() is distinct from 'admin' then
    raise exception 'Somente o administrador pode cancelar a renovação';
  end if;
  perform 1 from public.assinaturas where oficina_id = v_oficina for update;
  for v_id in select id from painel.asaas_contratacoes where oficina_id = v_oficina and situacao <> 'cancelada' loop
    perform painel._cancelar_contratacao(v_id);
  end loop;
end $$;
revoke all on function minha_cobranca(), cancelar_renovacao() from public, anon, authenticated;
grant execute on function minha_cobranca(), cancelar_renovacao() to authenticated;

-- ---------------------------------------------------------------- 4
-- Igual à da 031, mais o acerto com o Asaas no final.
create or replace function painel.registrar_pagamento_assinatura(
  p_admin bigint, p_oficina uuid, p_plano text, p_ciclo text, p_pago_em date,
  p_valor_centavos bigint default null, p_observacao text default null) returns date
language plpgsql security definer set search_path = '' as $$
declare
  a public.assinaturas%rowtype; p public.planos%rowtype; v_hoje date := public._hoje_brasil();
  v_inicio date; v_fim date; v_valor bigint; c painel.asaas_contratacoes%rowtype; v_cobranca text;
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

  -- Mesmo plano e período: cancela só a cobrança que este pagamento substitui. Se mudou, ou se ainda não há
  -- cobrança para substituir, encerra a renovação; a oficina contrata de novo quando quiser.
  select * into c from painel.asaas_contratacoes where oficina_id = p_oficina and situacao = 'ativa';
  if found then
    select id into v_cobranca from painel.asaas_cobrancas
     where contratacao_id = c.id and situacao in ('aguardando', 'vencida', 'recusada')
     order by vencimento, id limit 1 for update;
    if v_cobranca is not null and c.plano_id = p_plano and c.ciclo = p_ciclo then
      update painel.asaas_cobrancas set situacao = 'cancelada', updated_at = now() where id = v_cobranca;
      insert into painel.asaas_tarefas (tipo, asaas_id, oficina_id)
      values ('cancelar_cobranca', v_cobranca, p_oficina) on conflict do nothing;
    else
      perform painel._cancelar_contratacao(c.id);
      insert into painel.registros (administrador_id, acao, oficina_id, descricao)
      values (p_admin, 'encerrar_renovacao', p_oficina, 'O pagamento manual encerrou a renovação automática no Asaas');
    end if;
  end if;
  return v_fim;
end $$;

-- Tira da lista de falhas o que já foi resolvido por fora.
create function painel.resolver_falha_asaas(p_admin bigint, p_falha text) returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform painel._exigir_administrador(p_admin);
  update painel.asaas_avisos set processado_em = now() where 'aviso:' || id = p_falha and processado_em is null;
  if not found then
    update painel.asaas_tarefas set feita_em = now() where 'tarefa:' || id = p_falha and feita_em is null;
    if not found then raise exception 'Esta falha já foi resolvida'; end if;
  end if;
  insert into painel.registros (administrador_id, acao, descricao)
  values (p_admin, 'resolver_falha', 'Marcou como resolvida a falha do Asaas ' || p_falha);
end $$;

create view painel.v_cobrancas as
select k.id, k.oficina_id, coalesce(o.nome, x.nome, 'Oficina excluída') as oficina_nome, c.plano_id,
       p.nome as plano_nome, c.ciclo, k.situacao, k.valor_centavos, k.vencimento, k.forma, k.link, k.pago_em,
       k.created_at, k.updated_at
from painel.asaas_cobrancas k
join painel.asaas_contratacoes c on c.id = k.contratacao_id
join public.planos p on p.id = c.plano_id
left join public.oficinas o on o.id = k.oficina_id
left join painel.oficinas_excluidas x on x.oficina_id = k.oficina_id;

create view painel.v_falhas_asaas as
select 'aviso:' || id as id, 'Aviso ' || tipo || coalesce(' da cobrança ' || (dados -> 'payment' ->> 'id'), '') as descricao,
       erro, tentativas, recebido_em as desde
from painel.asaas_avisos where processado_em is null and erro is not null
union all
select 'tarefa:' || t.id, case t.tipo when 'cancelar_cobranca' then 'Cancelar a cobrança ' else 'Cancelar a assinatura ' end
       || t.asaas_id, t.erro, t.tentativas, t.created_at
from painel.asaas_tarefas t where t.feita_em is null and t.erro is not null;

-- ---------------------------------------------------------------- 5
create function trg_exclusao_encerra_cobranca() returns trigger
language plpgsql security definer set search_path = '' as $$
declare v_id uuid;
begin
  if new.deleted_at is null then
    for v_id in select id from painel.asaas_contratacoes
                 where oficina_id = new.oficina_id and situacao <> 'cancelada' loop
      perform painel._cancelar_contratacao(v_id);
    end loop;
  end if;
  return null;
end $$;
create trigger trg_exclusao_encerra_cobranca after insert or update on exclusoes_oficina
  for each row execute function trg_exclusao_encerra_cobranca();

revoke all on function trg_exclusao_encerra_cobranca(), painel._cancelar_contratacao(uuid),
  painel._salvar_cobranca(uuid, text, timestamp, jsonb), painel._creditar_cobranca(text),
  painel._aplicar_aviso(text, jsonb), painel._processar_aviso(text), painel.resolver_falha_asaas(bigint, text)
  from public, anon, authenticated;
grant execute on function painel.resolver_falha_asaas(bigint, text) to painel_app;
grant select on painel.v_cobrancas, painel.v_falhas_asaas to painel_app;

alter table painel.asaas_contratacoes enable row level security;
alter table painel.asaas_cobrancas enable row level security;
alter table painel.asaas_avisos enable row level security;
alter table painel.asaas_tarefas enable row level security;
revoke all on painel.asaas_contratacoes, painel.asaas_cobrancas, painel.asaas_avisos, painel.asaas_tarefas
  from public, anon, authenticated;
