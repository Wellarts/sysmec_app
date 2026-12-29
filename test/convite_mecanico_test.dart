import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
// Só nos testes: já vem junto com o supabase_flutter.
// ignore: depend_on_referenced_packages
import 'package:http/http.dart' as http;
// ignore: depend_on_referenced_packages
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:sysmec/core/data/armazem.dart';
import 'package:sysmec/core/database/app_database.dart';
import 'package:sysmec/core/providers.dart';
import 'package:sysmec/features/auth/perfil.dart';
import 'package:sysmec/features/equipe/equipe_page.dart';

const _campo = 'Mecânico que vai usar este convite';

void main() {
  late AppDatabase db;
  late List<Map<String, dynamic>> enviados;

  Future<void> abrir(WidgetTester tester, {String? comLogin}) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    enviados = [];
    db = AppDatabase.forTesting(NativeDatabase.memory());
    await db.gravarRegistro('mecanicos', {
      'id': 'm1',
      'nome': 'Pedro',
      'ativo': true,
      'usuario_id': comLogin,
    });
    final cliente = SupabaseClient(
      'http://teste.local',
      'chave',
      authOptions: const AuthClientOptions(autoRefreshToken: false),
      // Recusa de propósito: aqui só interessa o que o app mandou.
      httpClient: MockClient((r) async {
        enviados.add(jsonDecode(r.body) as Map<String, dynamic>);
        return http.Response('{"message":"parou","code":"P0001"}', 400,
            request: r, headers: {'content-type': 'application/json'});
      }),
    );
    await tester.pumpWidget(ProviderScope(
      overrides: [
        databaseProvider.overrideWithValue(db),
        armazemProvider.overrideWithValue(Armazem(db, aoMudar: () {})),
        supabaseProvider.overrideWithValue(cliente),
      ],
      child: const MaterialApp(
        home: Scaffold(
          body: EquipePage(
              perfil: Perfil(
                  id: 'u', oficinaId: 'of', nome: 'Ana', funcao: Funcao.admin)),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Convites'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Novo convite'));
    await tester.pumpAndSettle();
  }

  Future<void> escolherMecanico(WidgetTester tester) async {
    await tester.tap(find.text('Atendente'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Mecânico').last);
    await tester.pumpAndSettle();
  }

  Future<void> criar(WidgetTester tester) async {
    await tester.tap(find.text('Criar convite'));
    await tester.pumpAndSettle();
  }

  Future<void> fechar(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
    await db.close();
  }

  testWidgets('convite de mecânico só sai com o mecânico escolhido',
      (tester) async {
    await abrir(tester);
    await escolherMecanico(tester);
    await criar(tester);
    expect(find.text('Selecione uma opção'), findsOneWidget);
    expect(enviados, isEmpty);

    await tester.tap(find.text(_campo), warnIfMissed: false);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pedro').last);
    await tester.pumpAndSettle();
    expect(find.text('Selecione uma opção'), findsNothing);
    await criar(tester);
    expect(enviados.single['funcao'], 'mecanico');
    expect(enviados.single['mecanico_id'], 'm1');
    await fechar(tester);
  });

  testWidgets('sem mecânico livre, orienta a cadastrar e não cria',
      (tester) async {
    await abrir(tester, comLogin: 'u9');
    await escolherMecanico(tester);
    expect(find.textContaining('Cadastre o mecânico na aba Mecânicos'),
        findsOneWidget);
    await criar(tester);
    expect(enviados, isEmpty);
    await fechar(tester);
  });

  testWidgets('convite de atendente continua sem pedir mecânico',
      (tester) async {
    await abrir(tester);
    expect(find.text(_campo), findsNothing);
    await criar(tester);
    expect(enviados.single['funcao'], 'atendente');
    expect(enviados.single['mecanico_id'], isNull);
    await fechar(tester);
  });
}
