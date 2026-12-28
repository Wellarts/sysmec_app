import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sysmec/core/ui/seletor.dart';

void main() {
  for (final (largura, escala) in [(288.0, 1.0), (352.0, 2.0), (900.0, 1.0)]) {
    testWidgets('seletor cabe em $largura com letra $escala', (tester) async {
      await tester.pumpWidget(MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(textScaler: TextScaler.linear(escala)),
          child: Scaffold(
            body: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: largura,
                child: SeletorComAcao(
                  seletor: SegmentedButton<int>(
                    segments: const [
                      ButtonSegment(value: 0, label: RotuloSeletor('A pagar')),
                      ButtonSegment(value: 1, label: RotuloSeletor('Pagos')),
                      ButtonSegment(
                          value: 2, label: RotuloSeletor('Cancelados')),
                    ],
                    selected: const {0},
                    onSelectionChanged: (_) {},
                  ),
                  acao: FilledButton(
                      onPressed: () {}, child: const Text('Nova despesa')),
                ),
              ),
            ),
          ),
        ),
      ));
      expect(tester.takeException(), isNull);
      // Uma linha só: o seletor não cresce para baixo.
      expect(tester.getSize(find.byType(SegmentedButton<int>)).height,
          lessThan(80));
      // Estreito: o botão desce. Largo: fica ao lado.
      final abaixo = tester.getTopLeft(find.byType(FilledButton)).dy >=
          tester.getBottomLeft(find.byType(SegmentedButton<int>)).dy;
      expect(abaixo, largura < 480);
    });
  }
}
