import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../core/database/app_database.dart';
import '../../core/providers.dart';
import '../../core/sync/sync_providers.dart';
import '../../core/util/busca.dart';

/// Acesso aos clientes: lê do banco local e grava local + fila de envio.
class ClientesRepository {
  ClientesRepository(this._db, {required this.aoMudar});

  final AppDatabase _db;

  /// Chamado depois de cada gravação (normalmente dispara uma sincronização).
  final void Function() aoMudar;

  static const _uuid = Uuid();

  Stream<List<Cliente>> observar([String busca = '']) {
    final consulta = _db.select(_db.clientes)
      ..where((c) => c.deletedAt.isNull());
    // Filtro e ordem são feitos aqui porque o SQLite não entende acentos.
    return consulta.watch().map((lista) => [
          for (final c in lista)
            if (encontra(
                '${c.nome} ${c.telefone ?? ''} ${c.whatsapp ?? ''}', busca))
              c
        ]..sort((a, b) => normalizar(a.nome).compareTo(normalizar(b.nome))));
  }

  /// Quantidade de clientes ativos (para o indicador da tela inicial).
  Stream<int> contar() {
    final total = _db.clientes.id.count();
    final consulta = _db.selectOnly(_db.clientes)
      ..addColumns([total])
      ..where(_db.clientes.deletedAt.isNull());
    return consulta.map((linha) => linha.read(total) ?? 0).watchSingle();
  }

  String? _vazioParaNulo(String? valor) {
    final t = valor?.trim();
    return (t == null || t.isEmpty) ? null : t;
  }

  /// Cria (id null) ou atualiza um cliente. Devolve o id.
  Future<String> salvar({
    String? id,
    required String oficinaId,
    required String nome,
    String? telefone,
    String? whatsapp,
    String? documento,
    String? email,
    String? endereco,
    String? cidade,
    String? estado,
    String? observacoes,
  }) async {
    final novo = id == null;
    final idFinal = id ?? _uuid.v4();
    final campos = <String, dynamic>{
      'nome': nome.trim(),
      'telefone': _vazioParaNulo(telefone),
      'whatsapp': _vazioParaNulo(whatsapp),
      'documento': _vazioParaNulo(documento),
      'email': _vazioParaNulo(email),
      'endereco': _vazioParaNulo(endereco),
      'cidade': _vazioParaNulo(cidade),
      'estado': _vazioParaNulo(estado),
      'observacoes': _vazioParaNulo(observacoes),
    };

    await _db.transaction(() async {
      await _db.into(_db.clientes).insertOnConflictUpdate(
            ClientesCompanion(
              id: Value(idFinal),
              oficinaId: Value(oficinaId),
              nome: Value(campos['nome'] as String),
              telefone: Value(campos['telefone'] as String?),
              whatsapp: Value(campos['whatsapp'] as String?),
              documento: Value(campos['documento'] as String?),
              email: Value(campos['email'] as String?),
              endereco: Value(campos['endereco'] as String?),
              cidade: Value(campos['cidade'] as String?),
              estado: Value(campos['estado'] as String?),
              observacoes: Value(campos['observacoes'] as String?),
            ),
          );
      await _enfileirar(idFinal, novo ? 'insert' : 'update', {
        'id': idFinal,
        'oficina_id': oficinaId,
        ...campos,
      });
    });
    aoMudar();
    return idFinal;
  }

  /// Exclusão lógica: preenche deleted_at (a API não tem DELETE).
  Future<void> excluir(String id) async {
    final agora = DateTime.now().toUtc();
    await _db.transaction(() async {
      await (_db.update(_db.clientes)..where((c) => c.id.equals(id)))
          .write(ClientesCompanion(deletedAt: Value(agora)));
      await _enfileirar(id, 'update', {'deleted_at': agora.toIso8601String()});
    });
    aoMudar();
  }

  Future<void> _enfileirar(
      String registroId, String operacao, Map<String, dynamic> payload) {
    return _db.into(_db.syncOutbox).insert(
          SyncOutboxCompanion.insert(
            tabela: 'clientes',
            registroId: registroId,
            operacao: operacao,
            payload: jsonEncode(payload),
          ),
        );
  }
}

final clientesRepositoryProvider =
    Provider.autoDispose<ClientesRepository>((ref) {
  final motor = ref.watch(syncEngineProvider);
  return ClientesRepository(ref.watch(databaseProvider),
      aoMudar: motor.sincronizar);
});

final clientesProvider =
    StreamProvider.autoDispose.family<List<Cliente>, String>((ref, busca) {
  return ref.watch(clientesRepositoryProvider).observar(busca);
});

final totalClientesProvider = StreamProvider.autoDispose<int>((ref) {
  return ref.watch(clientesRepositoryProvider).contar();
});
