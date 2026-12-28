import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sysmec/core/data/armazem.dart';
import 'package:sysmec/core/ui/leitor_codigo.dart';
import 'package:sysmec/core/ui/selecionar.dart';
import 'package:sysmec/core/util/codigo_barras.dart';
import 'package:sysmec/features/auth/perfil.dart';
import 'package:sysmec/features/pecas/pecas_page.dart';

const _oleo = '7891234567895';
const _filtro = '036000291452'; // UPC-A, 12 números

const _pecas = [
  {'id': 'p1', 'nome': 'Óleo 10W30', 'codigo_barras': _oleo, 'ativo': true},
  {'id': 'p2', 'nome': 'Filtro', 'codigo_barras': _filtro, 'ativo': true},
  {'id': 'p3', 'nome': 'Vela', 'codigo_barras': null, 'ativo': true},
];

/// Câmera de mentira: devolve sempre [lido].
Override _camera(String? lido) =>
    leitorCodigoProvider.overrideWithValue((_) async => lido);

void main() {
  test('compara códigos sem contar zeros à esquerda e espaços', () {
    expect(mesmoCodigo(_filtro, '0$_filtro'), isTrue);
    expect(mesmoCodigo(' $_oleo ', _oleo), isTrue);
    expect(mesmoCodigo('abc-1', 'ABC-1'), isTrue);
    expect(mesmoCodigo('0ABC', 'ABC'), isFalse);
    expect(mesmoCodigo(_oleo, _filtro), isFalse);
    expect(mesmoCodigo('0', '00'), isTrue);
    expect(mesmoCodigo('', ''), isFalse);
    expect(mesmoCodigo(null, null), isFalse);
  });

  Future<void> abrirPecas(WidgetTester tester, Override camera) async {
    tester.view.physicalSize = const Size(1000, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        camera,
        tabelaProvider.overrideWith((ref, tabela) =>
            Stream.value(tabela == 'pecas' ? _pecas : const [])),
      ],
      child: const MaterialApp(
        home: PecasPage(
          perfil: Perfil(
              id: 'u1',
              oficinaId: 'of1',
              nome: 'Ana',
              funcao: Funcao.atendente),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Vela'), findsOneWidget);
  }

  testWidgets('Peças: a câmera encontra a peça', (tester) async {
    await abrirPecas(tester, _camera('0$_filtro'));
    await tester.tap(find.byTooltip('Ler código de barras'));
    await tester.pumpAndSettle();
    expect(find.text('Filtro'), findsOneWidget);
    expect(find.text('Óleo 10W30'), findsNothing);
    expect(find.text('Vela'), findsNothing);
  });

  testWidgets('Peças: desistir da câmera não muda a lista', (tester) async {
    await abrirPecas(tester, _camera(null));
    await tester.tap(find.byTooltip('Ler código de barras'));
    await tester.pumpAndSettle();
    expect(find.text('Vela'), findsOneWidget);
  });

  testWidgets('Peças: código desconhecido avisa que não encontrou',
      (tester) async {
    await abrirPecas(tester, _camera('999'));
    await tester.tap(find.byTooltip('Ler código de barras'));
    await tester.pumpAndSettle();
    expect(find.text('Nenhuma peça encontrada'), findsOneWidget);
  });

  testWidgets('Peças no computador: o leitor USB lê uma peça atrás da outra',
      (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    await abrirPecas(tester, leitorCodigoProvider.overrideWithValue(null));
    expect(find.byTooltip('Ler código de barras'), findsNothing);
    final campo = tester.widget<TextField>(find.byType(TextField));

    for (final (codigo, nome) in [(_oleo, 'Óleo 10W30'), (_filtro, 'Filtro')]) {
      // O campo já está com o foco, e o texto anterior fica selecionado: o que
      // o leitor digita entra no lugar dele.
      expect(campo.focusNode!.hasFocus, isTrue);
      final s = campo.controller!.selection;
      expect(s.end - s.start, campo.controller!.text.length);
      tester.testTextInput.enterText(codigo);
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
      expect(find.text(nome), findsOneWidget);
      expect(find.text('Vela'), findsNothing);
    }
    debugDefaultTargetPlatformOverride = null;
  });

  group('escolher peça (venda, OS e compra)', () {
    late Object? escolhida;

    Future<void> abrir(WidgetTester tester, Override camera) async {
      escolhida = null;
      await tester.pumpWidget(ProviderScope(
        overrides: [camera],
        child: MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () async => escolhida = await escolher<String>(
                  context,
                  titulo: 'Adicionar peça',
                  opcoes: [
                    for (final p in _pecas)
                      Opcao(p['id'] as String, p['nome'] as String, null,
                          p['codigo_barras'] as String?),
                  ],
                ),
                child: const Text('abrir'),
              ),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('abrir'));
      await tester.pumpAndSettle();
      expect(find.text('Adicionar peça'), findsOneWidget);
    }

    testWidgets('a câmera escolhe a peça e fecha a lista', (tester) async {
      await abrir(tester, _camera(_oleo));
      await tester.tap(find.byTooltip('Ler código de barras'));
      await tester.pumpAndSettle();
      expect(escolhida, 'p1');
      expect(find.text('Adicionar peça'), findsNothing);
    });

    testWidgets('o leitor USB escolhe a peça', (tester) async {
      await abrir(tester, _camera(null));
      await tester.enterText(find.byType(TextField), _filtro);
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
      expect(escolhida, 'p2');
    });

    testWidgets('Enter com parte do nome só filtra, não escolhe',
        (tester) async {
      await abrir(tester, _camera(null));
      await tester.enterText(find.byType(TextField), 'filt');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
      expect(escolhida, isNull);
      expect(find.text('Filtro'), findsOneWidget);
      expect(find.text('Vela'), findsNothing);
    });
  });
}
