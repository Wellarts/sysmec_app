import 'dart:async';
import 'dart:convert';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../database/app_database.dart';
import '../util/erros.dart';
import 'envio_desativado.dart';

/// Onde as fotos ficam no servidor.
const espacoFotos = 'fotos';

/// Motor de sincronização offline-first.
///
/// Contrato com o servidor (veja supabase/README.md):
///  * ENVIO: INSERT com "ignorar duplicados" e UPDATE só com os campos alterados.
///    Nunca enviar created_at (exceto o da OS), updated_at, numero, saldos de estoque ou totais.
///    Operações compostas (ex.: venda) vão em uma única chamada de função ('rpc').
///  * RECEBIMENTO: incremental por updated_at, com margem de segurança no
///    início de cada rodada. Registros apagados chegam com deleted_at.
///  * Registros com alteração local pendente não são sobrescritos pelo servidor.
///
/// Códigos de erro do servidor tratados aqui:
///  * P0402 (assinatura suspensa): a fila espera, nada é descartado, e o
///    recebimento continua (é por ele que o app sabe que a assinatura voltou);
///  * demais erros de regra (ex.: P0403 limite do plano, estoque insuficiente):
///    a operação vai para 'erro', aparece no painel de pendências e o registro
///    local volta a ser o do servidor (ou some, se não existir lá).
class SyncEngine {
  SyncEngine(this._db, this._client,
      {this.tabelas = const [], this.aoDesativar, this.aoPerderSessao});

  final AppDatabase _db;
  final SupabaseClient _client;

  /// Tabelas do armazém genérico que esta função de usuário recebe.
  final List<String> tabelas;

  /// O usuário foi desativado: a fila fica guardada e a tela muda para o aviso,
  /// que entrega as alterações ao administrador.
  final void Function()? aoDesativar;

  /// O servidor encerrou a sessão (ex.: o administrador trocou a senha). Nada é
  /// enviado, e a fila fica no aparelho para quando o usuário entrar de novo.
  final void Function()? aoPerderSessao;

  /// Sincronização em andamento, e se chegou outro pedido no meio dela.
  Future<void>? _emCurso;
  bool _repetir = false;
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

  /// Envia a fila e busca as mudanças do servidor. Um pedido feito no meio de uma
  /// rodada gera outra logo em seguida: senão o que acabou de ser salvo só sairia
  /// do aparelho no próximo minuto.
  Future<void> sincronizar() {
    if (_client.auth.currentSession == null) return Future.value();
    _repetir = true;
    return _emCurso ??= _rodadas().whenComplete(() => _emCurso = null);
  }

  Future<void> _rodadas() async {
    while (_repetir) {
      _repetir = false;
      await _rodada();
    }
  }

  Future<void> _rodada() async {
    try {
      if (await _sessaoEncerrada()) {
        aoPerderSessao?.call();
        return;
      }
      if (await _desativado()) return;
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
      // Sem rede ou sessão expirada: tenta na próxima rodada.
      debugPrint('Sincronização interrompida: $e');
    }
  }

  /// O token vale por até uma hora mesmo com a sessão já encerrada, e o banco
  /// confere só o prazo dele. Por isso a pergunta vai ao serviço de login.
  /// Na dúvida (sem rede, resposta estranha), a sessão continua.
  Future<bool> _sessaoEncerrada() async {
    try {
      await _client.auth.getUser();
      return false;
    } on AuthException catch (e) {
      // A conta foi excluída: nada mais pode ser enviado, e os dados não podem
      // ficar no aparelho.
      if (e.code == 'user_not_found') await _db.limparTudo();
      return const {'session_not_found', 'session_expired', 'user_not_found'}
          .contains(e.code);
    } catch (_) {
      return false;
    }
  }

  Future<bool> _desativado() async {
    try {
      final situacao = await buscarSituacao(_client);
      if (situacao?['ativo'] != false) return false;
    } on PostgrestException catch (e) {
      if (_sessaoExpirada(e)) rethrow;
      return false;
    }
    aoDesativar?.call();
    return true;
  }

  bool _sessaoExpirada(PostgrestException e) =>
      e.code == 'PGRST301' || e.code == 'PGRST303';

  Future<void> _enviar() async {
    final itens = await (_db.select(_db.syncOutbox)
          ..where((o) => o.status.equals('pendente'))
          ..orderBy([(o) => OrderingTerm.asc(o.id)]))
        .get();

    // Se o envio de uma foto falha por um problema passageiro, o que depende dela
    // espera a próxima rodada; o resto da fila segue.
    final adiados = <Object?>{};
    for (final item in itens) {
      final dados = jsonDecode(item.payload) as Map<String, dynamic>;
      if (adiados.contains(item.registroId) ||
          adiados.contains(dados['os_id'])) {
        adiados.add(item.registroId);
        continue;
      }
      try {
        if (item.operacao == 'foto') {
          await _enviarFoto(dados['caminho'] as String);
        } else if (item.operacao == 'insert') {
          await _inserir(item.tabela, dados);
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
        // Sessão expirada: interrompe sem marcar erro.
        if (_sessaoExpirada(e)) rethrow;
        // Assinatura suspensa: a fila espera, mas a consulta segue atualizada.
        if (e.code == 'P0402') return;
        // Desativado no meio do envio: guarda a fila em vez de marcar erro.
        if (await _desativado()) throw StateError('usuário desativado');
        // Regra de negócio ou permissão: marca a operação e segue com a fila.
        await (_db.update(_db.syncOutbox)..where((o) => o.id.equals(item.id)))
            .write(
          SyncOutboxCompanion(
            status: const Value('erro'),
            erro: Value(mensagemServidor(e)),
          ),
        );
      } on StorageException catch (e) {
        if (_recusaDefinitiva(e)) {
          if (await _desativado()) throw StateError('usuário desativado');
          await (_db.update(_db.syncOutbox)..where((o) => o.id.equals(item.id)))
              .write(const SyncOutboxCompanion(
            status: Value('erro'),
            erro: Value('O servidor não aceitou a foto. Tire outra foto.'),
          ));
        } else {
          debugPrint('Foto adiada: $e');
          // O caminho é oficina/pasta/dono/arquivo.
          adiados.add(item.registroId);
          adiados.add((dados['caminho'] as String).split('/')[2]);
        }
      }
      // Qualquer outro erro (rede) sobe e interrompe a rodada, preservando a ordem.
    }
  }

  Future<void> _enviarFoto(String caminho) async {
    final bytes = await _db.obterFoto(caminho);
    if (bytes == null) {
      throw const StorageException('Foto não encontrada no aparelho',
          statusCode: '404');
    }
    try {
      await _client.storage.from(espacoFotos).uploadBinary(caminho, bytes,
          fileOptions: const FileOptions(contentType: 'image/jpeg'));
    } on StorageException catch (e) {
      // Já tinha chegado: a internet caiu antes da resposta.
      if (e.statusCode != '409') rethrow;
    }
  }

  /// Repetir não adianta? Queda de rede, servidor ocupado e login vencido passam.
  bool _recusaDefinitiva(StorageException e) {
    final codigo = int.tryParse(e.statusCode ?? '');
    return codigo != null &&
        codigo >= 400 &&
        codigo < 500 &&
        !const {401, 408, 429}.contains(codigo) &&
        !e.message.toLowerCase().contains(RegExp('jwt|"exp"'));
  }

  /// Insere sem duplicar: se a internet caiu depois de o servidor gravar, o
  /// reenvio encontra o mesmo id e conta como entregue.
  ///
  /// Não usa upsert: ele exige permissão de leitura da linha nova, e aí o banco
  /// recusava o ajuste de estoque do atendente e a OS aberta pelo mecânico.
  Future<void> _inserir(String tabela, Map<String, dynamic> dados) async {
    try {
      await _client.from(tabela).insert(dados);
    } on PostgrestException catch (e) {
      final jaEntregue =
          e.code == '23505' && e.message.contains('"${tabela}_pkey"');
      if (!jaEntregue) rethrow;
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
      if (tabela == 'ordens_servico') await _receberItensDasNovas(linhas);
      await _db.transaction(() async {
        for (final j in linhas) {
          if (comPendencia.contains(j['id'])) continue;
          await _db.gravarRegistro(tabela, j);
        }
      });
    });
  }

  /// Uma OS antiga pode chegar só agora: a que foi passada para este mecânico. Os
  /// itens e o checklist dela não mudaram, então o cursor deles não os traria.
  Future<void> _receberItensDasNovas(List<Map<String, dynamic>> ordens) async {
    final novas = [
      for (final o in ordens)
        if (await _db.obterRegistro('ordens_servico', o['id'] as String) ==
            null)
          o['id'] as String
    ];
    for (final tabela in const ['os_itens', 'os_checklist']) {
      if (await _lerCursor('cursor:$tabela') == null) continue;
      // Em blocos, para o endereço da consulta não ficar grande demais.
      for (var i = 0; i < novas.length; i += 50) {
        final linhas = await _client
            .from(tabela)
            .select()
            .inFilter('os_id', novas.skip(i).take(50).toList());
        final comPendencia = await _idsComPendencia(tabela);
        for (final linha in linhas) {
          if (comPendencia.contains(linha['id'])) continue;
          await _db.gravarRegistro(tabela, linha);
        }
      }
    }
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
