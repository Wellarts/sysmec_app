import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../database/app_database.dart';
import '../util/json.dart';

/// Situação do usuário logado, mesmo desativado (a RLS esconde tudo dele).
/// null = ainda não pertence a uma oficina.
Future<Json?> buscarSituacao(SupabaseClient client) async {
  final r = await client.rpc<dynamic>('minha_situacao');
  return r is Map ? Map<String, dynamic>.from(r) : null;
}

/// Entrega ao administrador o que o usuário desativado ainda não tinha enviado.
/// Devolve quantas alterações foram aceitas para revisão. Reenviar não duplica.
Future<int> entregarPendentes(AppDatabase db, SupabaseClient client) async {
  final itens = await (db.select(db.syncOutbox)
        ..where((o) => o.status.equals('pendente'))
        ..orderBy([(o) => OrderingTerm.asc(o.id)]))
      .get();
  // As fotos não vão: o servidor já não aceita arquivos deste usuário.
  final alteracoes = itens.where((i) => i.operacao != 'foto').toList();
  if (alteracoes.isEmpty) return 0;
  final aceitas =
      await client.rpc<dynamic>('enviar_alteracoes_pendentes', params: {
    'p_alteracoes': [
      for (final i in alteracoes)
        {
          'chave':
              '${i.registroId}:${i.id}:${i.criadoEm.millisecondsSinceEpoch}',
          'tabela': i.tabela,
          'registro_id': i.registroId,
          'operacao': i.operacao,
          'dados': jsonDecode(i.payload),
        }
    ]
  });
  await (db.delete(db.syncOutbox)
        ..where((o) => o.id.isIn([for (final i in itens) i.id])))
      .go();
  return (aceitas as num).toInt();
}
