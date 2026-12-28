import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:sysmec/core/data/armazem.dart';
import 'package:sysmec/core/database/app_database.dart';
import 'package:sysmec/core/sync/envio_desativado.dart';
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
  var desativado = false;
  int? erroUsuario;
  String? codigoUsuario;
  late List<Object?> entregues;

  String? repetido;
  var osRepassada = false;
  late List<HttpRequest> insercoes;

  setUp(() async {
    repetido = null;
    osRepassada = false;
    insercoes = [];
    recusar = false;
    desativado = false;
    erroUsuario = null;
    codigoUsuario = null;
    entregues = [];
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
      } else if (erroUsuario != null && pedido.uri.path.endsWith('/user')) {
        resposta.statusCode = erroUsuario!;
        // O servidor de verdade manda a versão; sem ela o código não é lido.
        resposta.headers.set('x-supabase-api-version', '2024-01-01');
        resposta.write(
            jsonEncode({'code': codigoUsuario, 'message': 'recusado'}));
      } else if (pedido.uri.path.endsWith('/rpc/minha_situacao')) {
        resposta.write(jsonEncode({'ativo': !desativado, 'oficina': 'A'}));
      } else if (pedido.uri.path.endsWith('/rpc/enviar_alteracoes_pendentes')) {
        final lista = (jsonDecode(corpo) as Map)['p_alteracoes'] as List;
        entregues.addAll(lista);
        resposta.write('${lista.length}');
      } else if (pedido.method == 'POST' &&
          pedido.uri.path.endsWith('/movimentos_estoque')) {
        insercoes.add(pedido);
        if (repetido != null) {
          resposta.statusCode = 409;
          resposta.write(jsonEncode({
            'code': '23505',
            'message':
                'duplicate key value violates unique constraint "$repetido"',
          }));
        } else {
          resposta.statusCode = 201;
        }
      } else if (osRepassada &&
          pedido.uri.path.endsWith('/ordens_servico')) {
        resposta.write(jsonEncode([
          {'id': 'os6', 'updated_at': '2026-12-25T22:00:00Z'}
        ]));
      } else if (osRepassada && pedido.uri.path.endsWith('/os_itens')) {
        final daOs = pedido.uri.queryParameters['os_id'];
        resposta.write(jsonEncode([
          if (daOs != null && daOs.contains('os6'))
            {'id': 'i1', 'os_id': 'os6', 'updated_at': '2026-12-01T00:00:00Z'}
        ]));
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

  Future<void> ajustar() async {
    await armazem.inserir('movimentos_estoque',
        {'peca_id': 'p1', 'tipo': 'ajuste', 'quantidade': -1});
    await motor.sincronizar();
  }

  test('registro novo é enviado sem exigir permissão de leitura', () async {
    await ajustar();
    expect(insercoes, hasLength(1));
    expect(
        insercoes.single.uri.queryParameters, isNot(contains('on_conflict')));
    expect(insercoes.single.headers.value('prefer') ?? '',
        isNot(contains('resolution')));
    expect(await db.select(db.syncOutbox).get(), isEmpty);
  });

  test('reenvio de um registro já gravado conta como entregue', () async {
    repetido = 'movimentos_estoque_pkey';
    await ajustar();
    expect(await db.select(db.syncOutbox).get(), isEmpty);
  });

  test('código repetido em outro campo continua sendo recusado', () async {
    repetido = 'pecas_sku_uq';
    await ajustar();
    expect((await db.select(db.syncOutbox).getSingle()).status, 'erro');
  });

  test('o que é salvo durante uma sincronização sai em seguida', () async {
    final primeira = motor.sincronizar();
    await armazem.inserir('movimentos_estoque',
        {'peca_id': 'p1', 'tipo': 'ajuste', 'quantidade': -1});
    await Future.wait([primeira, motor.sincronizar()]);
    expect(insercoes, hasLength(1));
    expect(await db.select(db.syncOutbox).get(), isEmpty);
  });

  test('OS repassada ao mecânico chega com os itens antigos', () async {
    osRepassada = true;
    await db.into(db.syncEstado).insert(SyncEstadoCompanion.insert(
        chave: 'cursor:os_itens', valor: '2026-12-25T00:00:00Z'));
    final doMecanico = SyncEngine(db, cliente,
        tabelas: const ['ordens_servico', 'os_itens']);
    await doMecanico.sincronizar();
    expect(await armazem.obter('ordens_servico', 'os6'), isNotNull);
    expect(await armazem.obter('os_itens', 'i1'), isNotNull);
  });

  test('sessão encerrada no servidor: avisa, não envia e guarda a fila',
      () async {
    erroUsuario = 403;
    codigoUsuario = 'session_not_found';
    var avisos = 0;
    final m = SyncEngine(db, cliente, aoPerderSessao: () => avisos++);
    await m.sincronizar();

    expect(avisos, 1);
    expect(vendasRecebidas, isEmpty);
    expect((await db.select(db.syncOutbox).get()).single.status, 'pendente');
    expect(await armazem.obter('vendas', 'v1'), isNotNull);
  });

  test('falha ao conferir a sessão não derruba o usuário', () async {
    for (final (status, codigo) in [
      (500, 'unexpected_failure'),
      (429, 'over_request_rate_limit'),
    ]) {
      erroUsuario = status;
      codigoUsuario = codigo;
      var avisos = 0;
      final m = SyncEngine(db, cliente, aoPerderSessao: () => avisos++);
      await m.sincronizar();
      expect(avisos, 0, reason: codigo);
    }
    expect(vendasRecebidas, hasLength(1));
  });

  test('usuário desativado: nada se perde e a fila vai para revisão', () async {
    desativado = true;
    var avisos = 0;
    final m = SyncEngine(db, cliente, aoDesativar: () => avisos++);
    await m.sincronizar();

    expect(avisos, 1);
    expect(vendasRecebidas, isEmpty);
    expect((await db.select(db.syncOutbox).get()).single.status, 'pendente');
    expect(await armazem.obter('vendas', 'v1'), isNotNull);

    await armazem.inserir('pecas', {'id': 'p9', 'nome': 'Recusada'});
    await (db.update(db.syncOutbox)..where((o) => o.registroId.equals('p9')))
        .write(const SyncOutboxCompanion(status: Value('erro')));
    await db.limparMenosPendentes();
    expect(await db.select(db.registros).get(), isEmpty);
    expect(await db.select(db.clientes).get(), isEmpty);
    expect(await db.select(db.syncEstado).get(), isEmpty);
    expect((await db.select(db.syncOutbox).get()).single.registroId, 'v1');

    expect(await entregarPendentes(db, cliente), 1);
    final e = entregues.single as Map;
    expect((e['tabela'], e['registro_id'], e['operacao']),
        ('vendas', 'v1', 'rpc'));
    expect((e['dados'] as Map)['funcao'], 'registrar_venda');
    expect(await db.select(db.syncOutbox).get(), isEmpty);
    expect(await entregarPendentes(db, cliente), 0);
  });
}
