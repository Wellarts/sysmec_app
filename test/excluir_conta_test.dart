// O http já vem com o supabase_flutter; aqui só simula o servidor.
// ignore_for_file: depend_on_referenced_packages

import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:sysmec/core/database/app_database.dart';
import 'package:sysmec/core/providers.dart';
import 'package:sysmec/core/sync/sync_engine.dart';
import 'package:sysmec/core/sync/sync_providers.dart';
import 'package:sysmec/core/util/exclusao.dart';
import 'package:sysmec/features/auth/perfil.dart';
import 'package:sysmec/features/conta/excluir_conta_page.dart';
import 'package:sysmec/features/conta/faixa_exclusao.dart';

Perfil _perfil(Funcao f) =>
    Perfil(id: 'eu', oficinaId: 'of', nome: 'Ana', funcao: f);

void main() {
  test('aviso com a data, e depois do prazo', () {
    final agora = DateTime(2027, 1, 5, 10);
    expect(avisoExclusao(DateTime(2027, 1, 12, 9, 30), agora),
        contains('em 12/01/2027, às 09:30'));
    expect(avisoExclusao(DateTime(2027, 1, 6, 9), agora), contains('amanhã'));
    expect(avisoExclusao(DateTime(2027, 1, 5, 9), agora),
        contains('O prazo terminou'));
    expect(exclusaoMarcada(const []), isNull);
  });

  group('telas', () {
    late AppDatabase db;
    late List<(String, Map<String, dynamic>)> chamadas;
    late http.Response Function(String rpc) resposta;

    setUp(() async {
      db = AppDatabase.forTesting(NativeDatabase.memory());
      chamadas = [];
      resposta = (_) => http.Response('null', 200,
          headers: {'content-type': 'application/json'});
      await db.gravarRegistro('oficinas', {'id': 'of', 'nome': 'Oficina Um'});
      await db.gravarRegistro('usuarios',
          {'id': 'eu', 'nome': 'Ana', 'funcao': 'admin', 'ativo': true});
    });

    Future<void> abrir(WidgetTester t, Widget tela) async {
      t.view.physicalSize = const Size(360, 1100);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final servidor = SupabaseClient('http://teste.local', 'chave',
          authOptions: const AuthClientOptions(autoRefreshToken: false),
          httpClient: MockClient((r) async {
        final rpc = r.url.pathSegments.last;
        if (r.url.path.contains('/rpc/')) {
          chamadas.add((
            rpc,
            // Sem parâmetros, o corpo é "null".
            (r.body.isEmpty ? null : jsonDecode(r.body))
                    as Map<String, dynamic>? ??
                {}
          ));
        }
        final p = resposta(rpc);
        return http.Response.bytes(p.bodyBytes, p.statusCode,
            headers: p.headers, request: r);
      }));
      await t.pumpWidget(ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          supabaseProvider.overrideWithValue(servidor),
          // Sem tabelas e sem iniciar: aqui só importa o que a tela chama.
          syncEngineProvider.overrideWithValue(_SemRede(db, servidor)),
        ],
        child: MaterialApp(home: Scaffold(body: tela)),
      ));
      await t.pumpAndSettle();
    }

    Future<void> fechar(WidgetTester t) async {
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 5));
      await db.close();
    }

    Future<void> tocar(WidgetTester t, String texto) async {
      await t.ensureVisible(find.text(texto).last);
      await t.pumpAndSettle();
      await t.tap(find.text(texto).last);
      await t.pumpAndSettle();
    }

    Finder senha() => find.widgetWithText(TextFormField, 'Sua senha');

    http.Response erro(String m) => http.Response(
        jsonEncode({'code': 'P0001', 'message': m}), 400,
        headers: {'content-type': 'application/json; charset=utf-8'});

    testWidgets('o admin marca a exclusão da oficina e depois cancela',
        (t) async {
      await abrir(t, ExcluirContaPage(perfil: _perfil(Funcao.admin)));
      expect(find.textContaining('Você é o único administrador'),
          findsOneWidget);
      await tocar(t, 'Excluir a oficina');
      expect(chamadas, isEmpty);
      final nome = find.widgetWithText(TextFormField, 'Digite o nome da oficina');
      await t.enterText(nome, 'Outra');
      await t.enterText(senha(), 'segredo1');
      await tocar(t, 'Excluir a oficina');
      expect(find.text('O nome não confere: Oficina Um'), findsOneWidget);

      await t.enterText(nome, ' oficina um');
      await tocar(t, 'Excluir a oficina');
      await tocar(t, 'Cancelar');
      expect(chamadas, isEmpty, reason: 'desistiu na pergunta');

      resposta = (_) => erro('Senha incorreta');
      await tocar(t, 'Excluir a oficina');
      await tocar(t, 'Marcar exclusão');
      expect(find.text('Senha incorreta'), findsOneWidget);

      final em = DateTime.now().add(const Duration(days: 7)).toUtc();
      resposta = (_) => http.Response(jsonEncode(em.toIso8601String()), 200,
          headers: {'content-type': 'application/json'});
      await tocar(t, 'Excluir a oficina');
      await tocar(t, 'Marcar exclusão');
      expect(chamadas.last.$1, 'solicitar_exclusao_oficina');
      expect(chamadas.last.$2['p_senha'], 'segredo1');
      expect(find.text('Exclusão marcada'), findsOneWidget);

      resposta = (_) => http.Response('', 204);
      await tocar(t, 'Cancelar a exclusão');
      expect(chamadas.last.$1, 'cancelar_exclusao_oficina');
      expect(find.text('Excluir a oficina e todos os dados'), findsOneWidget);
      await fechar(t);
    });

    testWidgets('o mecânico exclui só o acesso e o aparelho fica limpo',
        (t) async {
      await abrir(t, ExcluirContaPage(perfil: _perfil(Funcao.mecanico)));
      expect(find.text('Excluir a oficina'), findsNothing);
      await t.enterText(senha(), 'segredo1');
      resposta = (_) => erro('Senha incorreta');
      await tocar(t, 'Excluir meu acesso');
      await tocar(t, 'Excluir meu acesso');
      expect(find.text('Senha incorreta'), findsOneWidget);
      expect(await db.select(db.registros).get(), isNotEmpty);

      resposta = (_) => http.Response('', 204);
      await tocar(t, 'Excluir meu acesso');
      await tocar(t, 'Excluir meu acesso');
      expect(chamadas.last.$1, 'excluir_minha_conta');
      expect(await db.select(db.registros).get(), isEmpty);
      await fechar(t);
    });

    testWidgets('o admin sai sozinho quando há outro administrador',
        (t) async {
      await db.gravarRegistro('usuarios',
          {'id': 'x', 'nome': 'Bia', 'funcao': 'admin', 'ativo': true});
      await abrir(t, ExcluirContaPage(perfil: _perfil(Funcao.admin)));
      expect(find.text('Excluir meu acesso'), findsOneWidget);
      await fechar(t);
    });

    testWidgets('a faixa avisa a equipe e só o admin abre a tela', (t) async {
      final em = DateTime.now().add(const Duration(days: 3));
      await db.gravarRegistro('exclusoes_oficina',
          {'id': 'e', 'excluir_em': em.toUtc().toIso8601String()});
      var toques = 0;
      await abrir(
          t,
          Column(children: [
            for (final f in [Funcao.admin, Funcao.atendente])
              FaixaExclusao(perfil: _perfil(f), aoTocar: () => toques++),
          ]));
      await t.tap(find.textContaining('Toque para ver ou cancelar'));
      await t.tap(find.textContaining('Fale com o administrador'));
      expect(toques, 1);
      await fechar(t);
    });
  });

  test('a cópia do aparelho só é limpa depois do prazo', () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    Future<int> depois(Duration falta) async {
      await db.gravarRegistro('exclusoes_oficina', {
        'id': 'e',
        'excluir_em': DateTime.now().add(falta).toUtc().toIso8601String(),
      });
      await db.limparSeOficinaExcluida();
      return (await db.select(db.registros).get()).length;
    }

    await db.limparSeOficinaExcluida();
    expect(await depois(const Duration(hours: 1)), 1);
    expect(await depois(const Duration(hours: -1)), 0);
  });
}

class _SemRede extends SyncEngine {
  _SemRede(super.db, super.client);

  @override
  Future<void> sincronizar() async {}
}
