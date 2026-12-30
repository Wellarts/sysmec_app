import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../database/app_database.dart';
import '../providers.dart';
import '../sync/sync_providers.dart';
import '../util/json.dart';

/// Porta de entrada dos dados das telas (exceto clientes, que têm repositório próprio).
///
/// Leitura: sempre do banco local. Escrita: grava local (para a tela atualizar na
/// hora) e enfileira a operação para o servidor, que valida e é a fonte final.
class Armazem {
  Armazem(this._db, {required this.aoMudar});

  final AppDatabase _db;

  /// Chamado depois de gravações (normalmente dispara uma sincronização).
  final void Function() aoMudar;

  static const _uuid = Uuid();

  String novoId() => _uuid.v4();

  int _lotes = 0;

  Stream<List<Json>> observar(String tabela) => _db.observarRegistros(tabela);

  Future<Json?> obter(String tabela, String id) =>
      _db.obterRegistro(tabela, id);

  /// Agrupa várias gravações em uma transação e sincroniza uma só vez no fim.
  /// A ordem das gravações é a ordem de envio ao servidor.
  Future<T> emLote<T>(Future<T> Function() corpo) async {
    _lotes++;
    try {
      return await _db.transaction(corpo);
    } finally {
      _lotes--;
      if (_lotes == 0) aoMudar();
    }
  }

  /// Cria um registro. Se [dados] não tiver 'id', gera um UUID. Devolve o id.
  Future<String> inserir(String tabela, Json dados) async {
    final id = (dados['id'] as String?) ?? _uuid.v4();
    final registro = <String, dynamic>{...dados, 'id': id};
    await emLote(() async {
      await _db.gravarRegistro(tabela, registro);
      await _enfileirar(tabela, id, 'insert', registro);
    });
    return id;
  }

  /// Altera só os campos informados.
  Future<void> atualizar(String tabela, String id, Json alteracoes) async {
    if (alteracoes.isEmpty) return;
    await emLote(() async {
      final atual =
          await _db.obterRegistro(tabela, id) ?? <String, dynamic>{'id': id};
      await _db.gravarRegistro(tabela, {...atual, ...alteracoes});
      await _enfileirar(tabela, id, 'update', alteracoes);
    });
  }

  /// Atualiza só a cópia local (para quando a alteração já foi feita direto no servidor).
  Future<void> atualizarLocal(String tabela, String id, Json alteracoes) async {
    final atual =
        await _db.obterRegistro(tabela, id) ?? <String, dynamic>{'id': id};
    await _db.gravarRegistro(tabela, {...atual, ...alteracoes});
  }

  /// Exclusão lógica (a API não tem DELETE).
  Future<void> excluir(String tabela, String id) {
    return atualizar(
        tabela, id, {'deleted_at': DateTime.now().toUtc().toIso8601String()});
  }

  /// Grava [registros] no aparelho e enfileira uma única chamada à [funcao] do
  /// servidor, que faz tudo ou nada. O primeiro registro identifica a operação.
  /// Se o servidor recusar, todos eles são desfeitos no aparelho.
  Future<void> executar(String funcao, Json params,
      {required List<(String, Json)> registros}) async {
    final (tabela, principal) = registros.first;
    await emLote(() async {
      for (final (t, dados) in registros) {
        await _db.gravarRegistro(t, dados);
      }
      await _enfileirar(tabela, principal['id'] as String, 'rpc', {
        'funcao': funcao,
        'params': params,
        'registros': [
          for (final (t, dados) in registros) [t, dados['id']]
        ],
      });
    });
  }

  /// Guarda uma foto no aparelho e a coloca na fila de envio. [registroId] é o
  /// registro que vai apontar para ela: grave-o depois, no mesmo lote.
  Future<void> anexarFoto(
      String tabela, String registroId, String caminho, Uint8List bytes) {
    return emLote(() async {
      await _db.guardarFoto(caminho, bytes);
      await _enfileirar(tabela, registroId, 'foto', {'caminho': caminho});
    });
  }

  Future<void> _enfileirar(
      String tabela, String id, String operacao, Json payload) async {
    await _db.exigirAssinatura(tabela);
    await _db.into(_db.syncOutbox).insert(
          SyncOutboxCompanion.insert(
            tabela: tabela,
            registroId: id,
            operacao: operacao,
            payload: jsonEncode(payload),
          ),
        );
  }
}

final armazemProvider = Provider.autoDispose<Armazem>((ref) {
  final motor = ref.watch(syncEngineProvider);
  return Armazem(ref.watch(databaseProvider), aoMudar: motor.sincronizar);
});

/// Registros de uma tabela (sem os apagados), sempre atualizados.
final tabelaProvider =
    StreamProvider.autoDispose.family<List<Json>, String>((ref, tabela) {
  return ref.watch(armazemProvider).observar(tabela);
});

/// Atalho: lista da tabela (vazia enquanto carrega).
List<Json> lerTabela(WidgetRef ref, String tabela) =>
    ref.watch(tabelaProvider(tabela)).valueOrNull ?? const <Json>[];
