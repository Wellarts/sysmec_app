import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/auth/auth_providers.dart';
import '../../features/auth/perfil.dart';
import '../database/app_database.dart';
import '../providers.dart';
import 'sync_engine.dart';

const _comuns = [
  'assinaturas',
  'exclusoes_oficina',
  'oficinas',
  'usuarios',
  'parametros',
  'veiculos',
  'veiculo_atributos',
  'mecanicos',
  'pecas',
  'ordens_servico',
  // O banco só entrega ao mecânico os agendamentos dele.
  'agendamentos',
  'os_itens',
  'os_checklist',
  'comissoes',
  'comissao_regras',
];
const _vendas = [
  'vendas',
  'venda_itens',
  'venda_devolucoes',
  'venda_devolucao_itens',
  'recebimentos',
  // Só os nomes, para escolher onde o dinheiro entra. Os saldos são do admin.
  'contas_financeiras',
];
const _balcao = ['fornecedores', ..._vendas];
const _gestao = [
  'planos',
  'transferencias',
  'pagamentos',
  'categorias_despesa',
  'movimentos_estoque',
  'lancamentos',
  'fechamentos_caixa',
  'fechamentos_comissao',
  'convites',
  'alteracoes_em_revisao',
];

/// Tabelas que cada função recebe (o banco já filtra por RLS; isto evita consultas inúteis).
List<String> tabelasDaFuncao(Funcao? funcao) => switch (funcao) {
      Funcao.admin => [..._comuns, ..._balcao, ..._gestao],
      Funcao.atendente => [..._comuns, ..._balcao],
      // O banco só entrega as vendas ao mecânico se o parâmetro permitir.
      Funcao.mecanico => [..._comuns, ..._vendas],
      null => _comuns,
    };

/// Vive enquanto a tela inicial estiver aberta (usuário logado).
final syncEngineProvider = Provider.autoDispose<SyncEngine>((ref) {
  final funcao = ref.watch(perfilProvider.select((p) => p.valueOrNull?.funcao));
  final motor = SyncEngine(
    ref.watch(databaseProvider),
    ref.watch(supabaseProvider),
    tabelas: tabelasDaFuncao(funcao),
    aoDesativar: () => ref.invalidate(perfilProvider),
    aoPerderSessao: () {
      ref.read(sessaoEncerradaProvider.notifier).state = true;
      // A sessão já não existe no servidor: falha ao avisá-lo não importa.
      ref.read(supabaseProvider).auth.signOut().catchError((_) {});
    },
  );
  motor.iniciar();
  ref.onDispose(motor.parar);
  return motor;
});

/// Operações ainda não enviadas (status 'pendente') ou rejeitadas pelo servidor ('erro').
final outboxProvider = StreamProvider.autoDispose<List<ItemOutbox>>((ref) {
  final db = ref.watch(databaseProvider);
  return (db.select(db.syncOutbox)..orderBy([(o) => OrderingTerm.asc(o.id)]))
      .watch();
});
