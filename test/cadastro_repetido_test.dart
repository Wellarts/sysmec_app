import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
// Só nos testes: já vem junto com o supabase_flutter.
// ignore: depend_on_referenced_packages
import 'package:http/http.dart' as http;
// ignore: depend_on_referenced_packages
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:sysmec/core/database/app_database.dart';
import 'package:sysmec/core/providers.dart';
import 'package:sysmec/features/auth/auth_gate.dart';
import 'package:sysmec/features/auth/auth_providers.dart';
import 'package:sysmec/features/auth/cadastro_situacao.dart';

class _BancoFalso extends Fake implements AppDatabase {
  @override
  Future<void> limparTudo() async {}
  @override
  Future<void> limparMenosPendentes() async {}
  @override
  Future<String?> lerPerfilCache() async => null;
}

Map<String, dynamic> _usuario({
  String criada = '2026-12-24T13:31:12Z',
  String enviada = '2026-12-28T12:56:50Z',
  bool comIdentidade = true,
  Map<String, dynamic>? cadastro,
}) =>
    {
      'id': 'u1',
      'aud': 'authenticated',
      'email': 'ana@teste.com',
      'created_at': criada,
      'confirmation_sent_at': enviada,
      'app_metadata': <String, dynamic>{},
      'user_metadata': {'cadastro': cadastro},
      'identities': [
        if (comIdentidade)
          {
            'id': 'i1',
            'identity_id': 'i1',
            'user_id': 'u1',
            'provider': 'email',
            'identity_data': <String, dynamic>{},
            'created_at': criada,
            'last_sign_in_at': criada,
            'updated_at': criada,
          }
      ],
    };

/// Servidor de mentira que, como o de verdade, guarda os dados do 1º cadastro.
class _Servidor {
  _Servidor({this.recusarSenha = false, this.falharAoGravar = false});

  final bool recusarSenha;
  final bool falharAoGravar;
  final chamadas = <String>[];
  final gravacoes = <Map<String, dynamic>>[];
  final convites = <Map<String, dynamic>>[];
  Map<String, dynamic> cadastro = {
    'tipo': 'convite',
    'nome': 'João',
    'codigo': 'ANTIGO1234',
  };

  Future<http.Response> responder(http.Request r) async {
    final caminho = r.url.path;
    chamadas.add('${r.method} $caminho');
    http.Response json(Object? corpo, [int status = 200]) =>
        http.Response.bytes(utf8.encode(jsonEncode(corpo)), status,
            headers: {'content-type': 'application/json'}, request: r);

    if (caminho.endsWith('/signup')) return json(_usuario(cadastro: cadastro));
    if (caminho.endsWith('/verify')) {
      String parte(Object o) =>
          base64Url.encode(utf8.encode(jsonEncode(o))).replaceAll('=', '');
      final vence = DateTime.now().millisecondsSinceEpoch ~/ 1000 + 3600;
      return json({
        'access_token':
            '${parte({'alg': 'HS256'})}.${parte({'exp': vence, 'sub': 'u1'})}.YQ',
        'token_type': 'bearer',
        'expires_in': 3600,
        'refresh_token': 'r1',
        'user': _usuario(cadastro: cadastro),
      });
    }
    if (caminho.endsWith('/user')) {
      final corpo = jsonDecode(r.body) as Map<String, dynamic>;
      gravacoes.add(corpo);
      if (falharAoGravar) return json({'message': 'falhou'}, 400);
      if (recusarSenha && corpo['password'] != null) {
        return json({
          'code': 'same_password',
          'message': 'New password should be different from the old password.'
        }, 422);
      }
      cadastro = (corpo['data'] as Map)['cadastro'] as Map<String, dynamic>;
      return json(_usuario(cadastro: cadastro));
    }
    if (caminho.endsWith('/aceitar_convite')) {
      convites.add(jsonDecode(r.body) as Map<String, dynamic>);
      return json('o1');
    }
    if (caminho.endsWith('/usuarios')) return json(<Object>[]);
    if (caminho.endsWith('/minha_situacao')) return json(null);
    return json(<String, dynamic>{}); // recover e logout
  }

  bool chamou(String fim) => chamadas.any((c) => c.endsWith(fim));
}

void main() {
  group('situacaoDoCadastro', () {
    SituacaoCadastro situacao(Map<String, dynamic> u) =>
        situacaoDoCadastro(AuthResponse(user: User.fromJson(u)));

    test('conta nova espera a confirmação do e-mail', () {
      expect(
          situacao(_usuario(
              criada: '2026-12-28T14:21:23.337943Z',
              enviada: '2026-12-28T14:21:23.396119Z')),
          SituacaoCadastro.confirmarEmail);
    });
    test('cadastro começado antes é reconhecido', () {
      expect(situacao(_usuario()), SituacaoCadastro.cadastroAntigo);
    });
    test('e-mail já confirmado é reconhecido', () {
      expect(
          situacao(_usuario(comIdentidade: false)), SituacaoCadastro.jaExiste);
    });
  });

  Future<void> cadastrarDeNovo(WidgetTester tester, _Servidor servidor) async {
    tester.view.physicalSize = const Size(1080, 3200);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    // A letra dos testes é bem mais larga que a do app.
    tester.platformDispatcher.textScaleFactorTestValue = 0.6;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final cliente = SupabaseClient(
      'https://teste.local',
      'chave',
      httpClient: MockClient(servidor.responder),
      authOptions: const AuthClientOptions(
          autoRefreshToken: false, authFlowType: AuthFlowType.implicit),
    );
    await tester.pumpWidget(ProviderScope(
      overrides: [
        supabaseProvider.overrideWithValue(cliente),
        databaseProvider.overrideWithValue(_BancoFalso()),
      ],
      child: const MaterialApp(home: AuthGate()),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Criar conta'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tenho convite'));
    await tester.pumpAndSettle();
    Future<void> preencher(String rotulo, String texto) =>
        tester.enterText(find.widgetWithText(TextFormField, rotulo), texto);
    await preencher('Seu nome', 'Ana');
    await preencher('Código do convite', 'NOVO567890');
    await preencher('E-mail', 'ana@teste.com');
    await preencher('Senha', 'senha-nova');
    await preencher('Confirmar senha', 'senha-nova');
    await tester.tap(find.widgetWithText(FilledButton, 'Criar conta'));
    await tester.pumpAndSettle();
    expect(find.text('Concluir o cadastro'), findsOneWidget);
    expect(servidor.chamou('/recover'), isTrue);

    await preencher('Código do e-mail', '123456');
    await tester.tap(find.text('Concluir cadastro'));
    await tester.pumpAndSettle();
  }

  const conviteNovo = {'p_codigo': 'NOVO567890', 'p_nome': 'Ana'};

  testWidgets('cadastro repetido usa a senha e o convite novos',
      (tester) async {
    final servidor = _Servidor();
    await cadastrarDeNovo(tester, servidor);
    expect(servidor.gravacoes.single['password'], 'senha-nova');
    // Só o convite novo: o antigo não pode ser usado nem por um instante.
    expect(servidor.convites, [conviteNovo]);
  });

  testWidgets('repetir a mesma senha não impede de trocar os dados',
      (tester) async {
    final servidor = _Servidor(recusarSenha: true);
    await cadastrarDeNovo(tester, servidor);
    expect(servidor.convites, [conviteNovo]);
  });

  testWidgets('sessão encerrada fecha a tela aberta por cima e explica',
      (tester) async {
    await cadastrarDeNovo(tester, _Servidor());
    expect(find.text('Bem-vindo de volta'), findsNothing);
    tester.state<NavigatorState>(find.byType(Navigator)).push(
        MaterialPageRoute<void>(builder: (_) => const Text('Tela por cima')));
    await tester.pumpAndSettle();
    expect(find.text('Tela por cima'), findsOneWidget);

    final escopo = ProviderScope.containerOf(
        tester.element(find.text('Tela por cima')));
    escopo.read(sessaoEncerradaProvider.notifier).state = true;
    escopo.read(supabaseProvider).auth.signOut();
    await tester.pumpAndSettle();

    expect(find.text('Tela por cima'), findsNothing);
    expect(find.text('Bem-vindo de volta'), findsOneWidget);
    expect(find.textContaining('Sua sessão foi encerrada'), findsOneWidget);
  });

  testWidgets('desistir no meio encerra a sessão sem usar o convite antigo',
      (tester) async {
    final servidor = _Servidor(falharAoGravar: true);
    await cadastrarDeNovo(tester, servidor);
    expect(find.text('Concluir o cadastro'), findsOneWidget);
    tester.state<NavigatorState>(find.byType(Navigator)).popUntil(
        (r) => r.isFirst);
    await tester.pumpAndSettle();
    expect(servidor.chamou('/logout'), isTrue);
    expect(servidor.convites, isEmpty);
    expect(find.text('Bem-vindo de volta'), findsOneWidget);
  });
}
