import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:sysmec/core/data/armazem.dart';
import 'package:sysmec/core/database/app_database.dart';
import 'package:sysmec/core/sync/sync_engine.dart';

/// Sessão falsa, válida por uma hora, só para o motor aceitar sincronizar.
String _sessao() {
  final expira = DateTime.now().millisecondsSinceEpoch ~/ 1000 + 3600;
  String parte(Object o) =>
      base64Url.encode(utf8.encode(jsonEncode(o))).replaceAll('=', '');
  return jsonEncode({
    'access_token':
        '${parte({'alg': 'HS256'})}.${parte({'exp': expira, 'sub': 'u1'})}.x',
    'token_type': 'bearer',
    'expires_in': 3600,
    'expires_at': expira,
    'refresh_token': 'r',
    'user': {
      'id': 'u1',
      'aud': 'authenticated',
      'app_metadata': <String, dynamic>{},
      'user_metadata': <String, dynamic>{},
      'created_at': '2026-01-01T00:00:00Z',
    },
  });
}

void main() {
  late HttpServer servidor;
  late SupabaseClient cliente;
  late AppDatabase db;
  late Armazem armazem;
  late SyncEngine motor;
  late List<Object?> vendasRecebidas;
  var recusar = false;

  setUp(() async {
    recusar = false;
    vendasRecebidas = [];
    // Servidor de mentira: só conhece registrar_venda; as tabelas estão vazias.
    servidor = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    servidor.listen((pedido) async {
      final corpo = await utf8.decoder.bind(pedido).join();
      final resposta = pedido.response..headers.contentType = ContentType.json;
      if (pedido.uri.path.endsWith('/rpc/registrar_venda')) {
        vendasRecebidas.add(jsonDecode(corpo));
        if (recusar) {
          resposta.statusCode = 400;
          resposta.write(jsonEncode({
            'code': 'P0001',
            'message': 'Estoque disponível insuficiente para "Óleo"',
          }));
        } else {
          resposta.write(jsonEncode('v1'));
        }
      } else {
        resposta.write('[]');
      }
      await resposta.close();
    });
    cliente = SupabaseClient('http://127.0.0.1:${servidor.port}', 'chave',
        authOptions: const AuthClientOptions(autoRefreshToken: false));
    await cliente.auth.recoverSession(_sessao());
    db = AppDatabase.forTesting(NativeDatabase.memory());
    armazem = Armazem(db, aoMudar: () {});
    motor = SyncEngine(db, cliente);

    await armazem.executar('registrar_venda', {
      'p_venda': {'id': 'v1'}
    }, registros: [
      ('vendas', {'id': 'v1', 'status': 'concluida'}),
      ('venda_itens', {'id': 'i1', 'venda_id': 'v1'}),
      ('recebimentos', {'id': 'r1', 'venda_id': 'v1'}),
    ]);
  });

  tearDown(() async {
    await db.close();
    await cliente.dispose();
    await servidor.close(force: true);
  });

  test('venda aceita sai da fila em uma única chamada', () async {
    await motor.sincronizar();

    expect(vendasRecebidas, [
      {
        'p_venda': {'id': 'v1'}
      }
    ]);
    expect(await db.select(db.syncOutbox).get(), isEmpty);
    expect(await armazem.obter('vendas', 'v1'), isNotNull);
  });

  test('venda recusada some inteira do aparelho e guarda o motivo', () async {
    recusar = true;
    await motor.sincronizar();

    final item = (await db.select(db.syncOutbox).get()).single;
    expect(item.status, 'erro');
    expect(item.erro, 'Estoque disponível insuficiente para "Óleo"');
    expect(await armazem.obter('vendas', 'v1'), isNull);
    expect(await armazem.obter('venda_itens', 'i1'), isNull);
    expect(await armazem.obter('recebimentos', 'r1'), isNull);

    await motor.descartar(item);
    expect(await db.select(db.syncOutbox).get(), isEmpty);
  });
}
