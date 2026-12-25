import 'dart:async';
import 'dart:convert';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../database/app_database.dart';

/// Motor de sincronização offline-first.
///
/// Contrato com o servidor (veja supabase/README.md):
///  * ENVIO: INSERT com "ignorar duplicados" e UPDATE só com os campos alterados.
///    Nunca enviar created_at, updated_at, numero, saldos de estoque ou totais.
///    Operações compostas (ex.: venda) vão em uma única chamada de função ('rpc').
///  * RECEBIMENTO: incremental por updated_at, com margem de segurança no
///    início de cada rodada. Registros apagados chegam com deleted_at.
///  * Registros com alteração local pendente não são sobrescritos pelo servidor.
///
/// Códigos de erro do servidor tratados aqui:
///  * P0402 (assinatura suspensa): a fila espera, nada é descartado;
///  * demais erros de regra (ex.: P0403 limite do plano, estoque insuficiente):
///    a operação vai para 'erro', aparece no painel de pendências e o registro
///    local volta a ser o do servidor (ou some, se não existir lá).
class SyncEngine {
  SyncEngine(this._db, this._client, {this.tabelas = const []});

  final AppDatabase _db;
  final SupabaseClient _client;

  /// Tabelas do armazém genérico que esta função de usuário recebe.
  final List<String> tabelas;

  bool _rodando = false;
  Timer? _timer;
  StreamSubscription<List<ConnectivityResult>>? _conexao;

  static const _margem = Duration(minutes: 2);
  static const _pagina = 500;

  void iniciar() {
    sincronizar();
    _timer = Timer.periodic(const Duration(minutes: 1), (_) => sincronizar());
    _conexao = Connectivity().onConnectivityChanged.listen((resultados) {
      if (!resultados.contains(ConnectivityResult.none)) sincronizar();
    });
  }

  void parar() {
    _timer?.cancel();
    _conexao?.cancel();
  }

  /// Uma rodada completa: envia a fila e depois busca as mudanças do servidor.
  Future<void> sincronizar() async {
    if (_rodando || _client.auth.currentSession == null) return;
    _rodando = true;
    try {
      await _enviar();
      await _reporRejeitados();
      await _receberClientes();
      for (final tabela in tabelas) {
        try {
          await _receberRegistros(tabela);
        } on PostgrestException catch (e) {
          if (_sessaoExpirada(e)) rethrow;
          // Tabela sem permissão para esta função: segue com as demais.
          debugPrint('Sem acesso a $tabela: ${e.message}');
        }
      }
    } catch (e) {
      // Sem rede, sessão expirada ou assinatura suspensa: tenta na próxima rodada.
      debugPrint('Sincronização interrompida: $e');
    } finally {
      _rodando = false;
    }
  }

  bool _sessaoExpirada(PostgrestException e) =>
      e.code == 'PGRST301' || e.code == 'PGRST303';

  Future<void> _enviar() async {
    final itens = await (_db.select(_db.syncOutbox)
          ..where((o) => o.status.equals('pendente'))
          ..orderBy([(o) => OrderingTerm.asc(o.id)]))
        .get();

    for (final item in itens) {
      final dados = jsonDecode(item.payload) as Map<String, dynamic>;
      try {
        if (item.operacao == 'insert') {
          await _client
              .from(item.tabela)
              .upsert(dados, onConflict: 'id', ignoreDuplicates: true);
        } else if (item.operacao == 'rpc') {
          await _client.rpc<dynamic>(dados['funcao'] as String,
              params: dados['params'] as Map<String, dynamic>);
        } else {
          final alteracoes = Map<String, dynamic>.of(dados)
            ..remove('id')
            ..remove('oficina_id');
          final alterados = await _client
              .from(item.tabela)
              .update(alteracoes)
              .eq('id', item.registroId)
              .select('id');
          // A RLS não devolve erro quando barra um UPDATE: só não altera nada.
          if (alterados.isEmpty) {
            throw const PostgrestException(
                message: 'Registro inexistente ou sem permissão para alterar.');
          }
        }
        await (_db.delete(_db.syncOutbox)..where((o) => o.id.equals(item.id)))
            .go();
      } on PostgrestException catch (e) {
        // Sessão expirada ou assinatura suspensa: interrompe sem marcar erro.
        if (_sessaoExpirada(e) || e.code == 'P0402') rethrow;
        // Regra de negócio ou permissão: marca a operação e segue com a fila.
        await (_db.update(_db.syncOutbox)..where((o) => o.id.equals(item.id)))
            .write(
          SyncOutboxCompanion(
            status: const Value('erro'),
            erro: Value(e.code == '23505'
                ? 'Já existe um registro com esses dados (ex.: código repetido).'
                : e.message.trim()),
          ),
        );
      }
      // Qualquer outro erro (rede) sobe e interrompe a rodada, preservando a ordem.
    }
  }

  /// Registros locais que a operação gravou (uma 'rpc' pode ter vários).
  List<(String, String)> _registrosDe(ItemOutbox item) {
    if (item.operacao != 'rpc') return [(item.tabela, item.registroId)];
    final dados = jsonDecode(item.payload) as Map<String, dynamic>;
    return [
      for (final r in dados['registros'] as List)
        ((r as List)[0] as String, r[1] as String)
    ];
  }

  /// Desfaz no aparelho o que o servidor recusou. Roda a cada rodada, então uma
  /// queda de rede no meio não deixa registro falso para trás.
  Future<void> _reporRejeitados() async {
    final itens = await (_db.select(_db.syncOutbox)
          ..where((o) => o.status.equals('erro')))
        .get();
    for (final (tabela, id) in itens.expand(_registrosDe).toSet()) {
      try {
        await _reporDoServidor(tabela, id);
      } on PostgrestException catch (e) {
        if (_sessaoExpirada(e)) rethrow;
        debugPrint('Não foi possível repor $tabela/$id: ${e.message}');
      }
    }
  }

  /// Troca a cópia local pela do servidor. Se há alteração pendente, não mexe.
  Future<void> _reporDoServidor(String tabela, String id) async {
    final linha =
        await _client.from(tabela).select().eq('id', id).maybeSingle();
    if ((await _idsComPendencia(tabela)).contains(id)) return;
    if (linha == null) {
      await _db.removerLocal(tabela, id);
    } else if (tabela == 'clientes') {
      await _db.into(_db.clientes).insertOnConflictUpdate(_cliente(linha));
    } else {
      await _db.gravarRegistro(tabela, linha);
    }
  }

  /// Descarta uma operação recusada, garantindo antes que o registro local
  /// está igual ao do servidor. Precisa de conexão.
  Future<void> descartar(ItemOutbox item) async {
    for (final (tabela, id) in _registrosDe(item)) {
      await _reporDoServidor(tabela, id);
    }
    await _db.descartarOutbox(item.id);
  }

  Future<DateTime?> _lerCursor(String chave) async {
    final linha = await (_db.select(_db.syncEstado)
          ..where((e) => e.chave.equals(chave)))
        .getSingleOrNull();
    return linha == null ? null : DateTime.tryParse(linha.valor);
  }

  Future<void> _gravarCursor(String chave, DateTime valor) {
    return _db.into(_db.syncEstado).insertOnConflictUpdate(
          SyncEstadoCompanion.insert(
              chave: chave, valor: valor.toUtc().toIso8601String()),
        );
  }

  /// Busca as linhas alteradas depois do cursor, em páginas, e entrega cada página
  /// ao [gravar]. A margem vale só no início da rodada.
  Future<void> _receberPaginas(
    String tabela,
    Future<void> Function(
            List<Map<String, dynamic>> linhas, Set<String> comPendencia)
        gravar,
  ) async {
    final chave = 'cursor:$tabela';
    final salvo = await _lerCursor(chave);
    var consulta = salvo?.subtract(_margem);
    var maior = salvo;

    while (true) {
      var q = _client.from(tabela).select();
      if (consulta != null) {
        q = q.gt('updated_at', consulta.toUtc().toIso8601String());
      }
      final linhas =
          await q.order('updated_at', ascending: true).limit(_pagina);
      if (linhas.isEmpty) break;

      await gravar(linhas, await _idsComPendencia(tabela));

      final ultimo = _data(linhas.last['updated_at'])!;
      consulta = ultimo;
      if (maior == null || ultimo.isAfter(maior)) maior = ultimo;
      if (linhas.length < _pagina) break;
    }

    if (maior != null) await _gravarCursor(chave, maior);
  }

  Future<void> _receberRegistros(String tabela) {
    return _receberPaginas(tabela, (linhas, comPendencia) async {
      await _db.transaction(() async {
        for (final j in linhas) {
          if (comPendencia.contains(j['id'])) continue;
          await _db.gravarRegistro(tabela, j);
        }
      });
    });
  }

  Future<void> _receberClientes() {
    return _receberPaginas('clientes', (linhas, comPendencia) async {
      await _db.batch((b) {
        for (final j in linhas) {
          if (comPendencia.contains(j['id'])) continue;
          b.insert(_db.clientes, _cliente(j), mode: InsertMode.insertOrReplace);
        }
      });
    });
  }

  ClientesCompanion _cliente(Map<String, dynamic> j) => ClientesCompanion(
        id: Value(j['id'] as String),
        oficinaId: Value(j['oficina_id'] as String),
        nome: Value(j['nome'] as String),
        telefone: Value(j['telefone'] as String?),
        whatsapp: Value(j['whatsapp'] as String?),
        documento: Value(j['documento'] as String?),
        email: Value(j['email'] as String?),
        endereco: Value(j['endereco'] as String?),
        cidade: Value(j['cidade'] as String?),
        estado: Value(j['estado'] as String?),
        observacoes: Value(j['observacoes'] as String?),
        createdAt: Value(_data(j['created_at'])),
        updatedAt: Value(_data(j['updated_at'])),
        deletedAt: Value(_data(j['deleted_at'])),
      );

  Future<Set<String>> _idsComPendencia(String tabela) async {
    final itens = await (_db.select(_db.syncOutbox)
          ..where((o) =>
              o.status.equals('pendente') &
              (o.tabela.equals(tabela) | o.operacao.equals('rpc'))))
        .get();
    return {
      for (final (t, id) in itens.expand(_registrosDe))
        if (t == tabela) id
    };
  }

  DateTime? _data(Object? valor) =>
      valor == null ? null : DateTime.parse(valor as String);
}
