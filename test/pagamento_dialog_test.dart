import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sysmec/core/util/json.dart';
import 'package:sysmec/features/vendas/pagamento_dialog.dart';

typedef Resposta = ({int valor, String? conta});

void main() {
  Json conta(String id, String tipo) =>
      {'id': id, 'nome': 'Conta $id', 'tipo': tipo, 'ativa': true};
  final contas = [conta('cx', 'caixa'), conta('bk', 'banco')];

  /// Abre a janela para R$ 45,00; a resposta chega em [respostas] ao fechar.
  Future<List<Resposta?>> abrir(WidgetTester tester, String forma) async {
    final respostas = <Resposta?>[];
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (c) => TextButton(
            onPressed: () async => respostas.add(await pedirPagamento(c,
                forma: forma, restante: 4500, contas: contas)),
            child: const Text('abrir'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('abrir'));
    await tester.pumpAndSettle();
    return respostas;
  }

  Future<void> adicionar(WidgetTester tester) async {
    await tester.tap(find.text('Adicionar'));
    await tester.pumpAndSettle();
  }

  testWidgets('confirmar direto recebe tudo na conta sugerida', (tester) async {
    final r = await abrir(tester, 'pix');
    expect(find.text('45,00'), findsOneWidget);
    await adicionar(tester);
    expect(r, [(valor: 4500, conta: 'bk')]);
  });

  testWidgets('aceita só uma parte, em outra conta', (tester) async {
    final r = await abrir(tester, 'pix');
    await tester.enterText(find.byType(TextField), '15,00');
    await tester.tap(find.text('Conta bk'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Conta cx').last);
    await tester.pumpAndSettle();
    await adicionar(tester);
    expect(r, [(valor: 1500, conta: 'cx')]);
  });

  testWidgets('recusa zero e valor acima do que falta', (tester) async {
    final r = await abrir(tester, 'dinheiro');
    await tester.enterText(find.byType(TextField), '0');
    await adicionar(tester);
    expect(find.text('Informe um valor maior que zero'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '50,00');
    await adicionar(tester);
    expect(find.textContaining('Faltam só'), findsOneWidget);
    expect(r, isEmpty);
    await tester.tap(find.text('Cancelar'));
    await tester.pumpAndSettle();
    expect(r, [null]);
  });

  testWidgets('fiado não pergunta a conta', (tester) async {
    final r = await abrir(tester, 'fiado');
    expect(find.text('Entra em qual conta?'), findsNothing);
    await adicionar(tester);
    expect(r, [(valor: 4500, conta: null)]);
  });
}
