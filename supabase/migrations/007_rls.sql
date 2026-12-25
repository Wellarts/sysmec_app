do $$
declare t text;
begin
  for t in select table_name from information_schema.tables
           where table_schema = 'public' and table_type = 'BASE TABLE' loop
    execute format('alter table %I enable row level security', t);
  end loop;
end $$;

revoke all on all tables in schema public from anon;
grant usage on schema public to authenticated;
grant select, insert, update on all tables in schema public to authenticated;

revoke execute on all functions in schema public from public, anon, authenticated;
grant execute on function oficina_atual(), funcao_atual(), mecanico_atual(),
                          os_do_mecanico(uuid), pode_vender() to authenticated;
grant execute on function criar_oficina(text, text), aceitar_convite(text, text),
                          enviar_alteracoes_pendentes(jsonb), resolver_alteracao(uuid, text, text),
                          registrar_compra(uuid, jsonb, date, text), aprovar_comissoes(uuid[]),
                          fechar_comissoes(uuid, uuid, date, date, uuid) to authenticated;

create policy oficinas_select on oficinas for select
  using (id = oficina_atual());
create policy oficinas_update on oficinas for update
  using (id = oficina_atual() and funcao_atual() = 'admin')
  with check (id = oficina_atual());

create policy usuarios_select on usuarios for select
  using (oficina_id = oficina_atual());
create policy usuarios_update on usuarios for update
  using (oficina_id = oficina_atual() and funcao_atual() = 'admin')
  with check (oficina_id = oficina_atual());

do $$
declare t text;
begin
  foreach t in array array['contas_financeiras', 'pagamentos', 'lancamentos', 'fechamentos_caixa',
                           'fechamentos_comissao', 'convites', 'pecas_custo', 'os_itens_custo',
                           'venda_itens_custo'] loop
    execute format($f$create policy %1$s_admin on %1$I for all
      using (oficina_id = oficina_atual() and funcao_atual() = 'admin')
      with check (oficina_id = oficina_atual() and funcao_atual() = 'admin')$f$, t);
  end loop;
end $$;

do $$
declare t text;
begin
  foreach t in array array['recebimentos', 'fornecedores'] loop
    execute format($f$create policy %1$s_balcao on %1$I for all
      using (oficina_id = oficina_atual() and funcao_atual() in ('admin', 'atendente'))
      with check (oficina_id = oficina_atual() and funcao_atual() in ('admin', 'atendente'))$f$, t);
  end loop;
end $$;

do $$
declare t text;
begin
  foreach t in array array['clientes', 'veiculos', 'veiculo_atributos'] loop
    execute format($f$create policy %1$s_select on %1$I for select
      using (oficina_id = oficina_atual())$f$, t);
    execute format($f$create policy %1$s_insert on %1$I for insert
      with check (oficina_id = oficina_atual())$f$, t);
    execute format($f$create policy %1$s_update on %1$I for update
      using (oficina_id = oficina_atual() and funcao_atual() in ('admin', 'atendente'))
      with check (oficina_id = oficina_atual())$f$, t);
  end loop;
end $$;

create policy mecanicos_select on mecanicos for select
  using (oficina_id = oficina_atual());
create policy mecanicos_insert on mecanicos for insert
  with check (oficina_id = oficina_atual() and funcao_atual() = 'admin');
create policy mecanicos_update on mecanicos for update
  using (oficina_id = oficina_atual() and funcao_atual() = 'admin')
  with check (oficina_id = oficina_atual());

create policy comissao_regras_select on comissao_regras for select
  using (oficina_id = oficina_atual() and (funcao_atual() = 'admin' or mecanico_id = mecanico_atual()));
create policy comissao_regras_insert on comissao_regras for insert
  with check (oficina_id = oficina_atual() and funcao_atual() = 'admin');
create policy comissao_regras_update on comissao_regras for update
  using (oficina_id = oficina_atual() and funcao_atual() = 'admin')
  with check (oficina_id = oficina_atual());

create policy pecas_select on pecas for select
  using (oficina_id = oficina_atual());
create policy pecas_insert on pecas for insert
  with check (oficina_id = oficina_atual() and funcao_atual() in ('admin', 'atendente'));
create policy pecas_update on pecas for update
  using (oficina_id = oficina_atual() and funcao_atual() in ('admin', 'atendente'))
  with check (oficina_id = oficina_atual());

create policy mov_select on movimentos_estoque for select
  using (oficina_id = oficina_atual() and funcao_atual() = 'admin');
create policy mov_insert on movimentos_estoque for insert
  with check (oficina_id = oficina_atual() and funcao_atual() in ('admin', 'atendente'));

create policy os_select on ordens_servico for select
  using (oficina_id = oficina_atual()
         and (funcao_atual() in ('admin', 'atendente') or os_do_mecanico(id)));
create policy os_insert on ordens_servico for insert
  with check (oficina_id = oficina_atual()
              and (funcao_atual() in ('admin', 'atendente') or criado_por = auth.uid()));
create policy os_update on ordens_servico for update
  using (oficina_id = oficina_atual()
         and (funcao_atual() in ('admin', 'atendente') or os_do_mecanico(id)))
  with check (oficina_id = oficina_atual());

create policy os_itens_select on os_itens for select
  using (oficina_id = oficina_atual()
         and (funcao_atual() in ('admin', 'atendente') or os_do_mecanico(os_id)));
create policy os_itens_insert on os_itens for insert
  with check (oficina_id = oficina_atual()
              and (funcao_atual() in ('admin', 'atendente') or os_do_mecanico(os_id)));
create policy os_itens_update on os_itens for update
  using (oficina_id = oficina_atual()
         and (funcao_atual() in ('admin', 'atendente') or os_do_mecanico(os_id)))
  with check (oficina_id = oficina_atual());

do $$
declare t text;
begin
  foreach t in array array['vendas', 'venda_itens', 'venda_devolucoes', 'venda_devolucao_itens'] loop
    execute format($f$create policy %1$s_select on %1$I for select
      using (oficina_id = oficina_atual() and pode_vender())$f$, t);
    execute format($f$create policy %1$s_insert on %1$I for insert
      with check (oficina_id = oficina_atual() and pode_vender())$f$, t);
    execute format($f$create policy %1$s_update on %1$I for update
      using (oficina_id = oficina_atual() and pode_vender())
      with check (oficina_id = oficina_atual())$f$, t);
  end loop;
end $$;

create policy comissoes_select on comissoes for select
  using (oficina_id = oficina_atual()
         and (funcao_atual() = 'admin'
              or beneficiario_mecanico_id = mecanico_atual()
              or beneficiario_usuario_id = auth.uid()));
create policy comissoes_update on comissoes for update
  using (oficina_id = oficina_atual() and funcao_atual() = 'admin')
  with check (oficina_id = oficina_atual());

create policy parametros_padrao_select on parametros_padrao for select to authenticated
  using (true);

create policy parametros_select on parametros for select
  using (oficina_id = oficina_atual());
create policy parametros_insert on parametros for insert
  with check (oficina_id = oficina_atual() and funcao_atual() = 'admin');
create policy parametros_update on parametros for update
  using (oficina_id = oficina_atual() and funcao_atual() = 'admin')
  with check (oficina_id = oficina_atual());

create policy parametros_historico_select on parametros_historico for select
  using (oficina_id = oficina_atual() and funcao_atual() = 'admin');

create policy revisao_select on alteracoes_em_revisao for select
  using (oficina_id = oficina_atual() and funcao_atual() = 'admin');

create view v_fluxo_caixa_diario with (security_invoker = true) as
select oficina_id, conta_id, coalesce(data_realizada, data_prevista) as data,
       sum(case when tipo = 'entrada' then valor_centavos else 0 end) as entradas_centavos,
       sum(case when tipo = 'saida'   then valor_centavos else 0 end) as saidas_centavos
from lancamentos
where deleted_at is null
group by oficina_id, conta_id, coalesce(data_realizada, data_prevista);

grant select on v_fluxo_caixa_diario to authenticated;

