import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sysmec/core/data/armazem.dart';
import 'package:sysmec/core/database/app_database.dart';
import 'package:sysmec/core/providers.dart';
import 'package:sysmec/core/util/calculos.dart';
import 'package:sysmec/core/util/json.dart';
import 'package:sysmec/features/auth/perfil.dart';
import 'package:sysmec/features/ordens_servico/os_detalhe_page.dart';

const _peca = {
  'id': 'i1',
  'os_id': 'os1',
  'tipo': 'peca',
  'descricao': 'Filtro',
  'quantidade': 1,
  'valor_unitario_centavos': 1000,
};
final _servico = {..._peca, 'id': 'i2', 'tipo': 'servico'};

void main() {
  test('aprovar exige laudo e peça ou serviço', () {
    Json os(String? laudo) => {'id': 'os1', 'laudo': laudo};
    expect(faltaParaAprovar(os('Trocar o filtro'), [_peca]), isNull);
    expect(faltaParaAprovar(os('Trocar o filtro'), [_servico]), isNull);
    expect(faltaParaAprovar(os(null), [_peca]), contains('laudo'));
    expect(faltaParaAprovar(os(' \n '), [_peca]), contains('laudo'));
    for (final itens in <List<Json>>[
      [],
      [
        {..._peca, 'deleted_at': '2026-12-28'}
      ],
      [
        {..._peca, 'os_id': 'outra'}
      ],
    ]) {
      expect(faltaParaAprovar(os('ok'), itens), startsWith('Inclua'));
    }
    expect(faltaParaAprovar(os(null), []),
        allOf(contains('laudo'), contains('peça')));
  });

  group('tela', () {
    late AppDatabase db;

    Future<void> abrir(WidgetTester tester, {String? laudo, Json? item}) async {
      tester.view.physicalSize = const Size(1080, 6000);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      db = AppDatabase.forTesting(NativeDatabase.memory());
      await db.gravarRegistro('ordens_servico',
          {'id': 'os1', 'numero': 7, 'status': 'orcamento', 'laudo': laudo});
      if (item != null) {
        await db.gravarRegistro('os_itens', item);
      }
      await tester.pumpWidget(ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          armazemProvider.overrideWithValue(Armazem(db, aoMudar: () {})),
        ],
        child: const MaterialApp(
          home: OsDetalhePage(
              perfil: Perfil(
                  id: 'u', oficinaId: 'of', nome: 'Ana', funcao: Funcao.admin),
              osId: 'os1'),
        ),
      ));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Aprovar orçamento'));
      await tester.pumpAndSettle();
    }

    Future<void> fechar(WidgetTester tester) async {
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
      await db.close();
    }

    testWidgets('sem item, avisa e não aprova', (tester) async {
      await abrir(tester, laudo: 'Filtro sujo');
      expect(find.textContaining('Inclua pelo menos uma peça ou serviço'),
          findsOneWidget);
      expect(find.text('Aprovar o orçamento?'), findsNothing);
      expect(await db.select(db.syncOutbox).get(), isEmpty);
      await fechar(tester);
    });

    testWidgets('com laudo e serviço, aprova', (tester) async {
      await abrir(tester, laudo: 'Filtro sujo', item: _servico);
      await tester.tap(find.text('Aprovar'));
      await tester.pumpAndSettle();
      final os = (await db.obterRegistro('ordens_servico', 'os1'))!;
      expect(os['status'], 'aprovada');
      await fechar(tester);
    });
  });
}
