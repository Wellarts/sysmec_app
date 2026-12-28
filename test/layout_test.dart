import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sysmec/app/tema.dart';
import 'package:sysmec/core/ui/seletor.dart';

void main() {
  testWidgets('botão contornado tem a altura do preenchido', (t) async {
    await t.pumpWidget(MaterialApp(
      theme: construirTema(Brightness.light),
      home: Scaffold(
        body: Wrap(children: [
          FilledButton.tonal(
              onPressed: () {}, child: const Text('Entregar veículo')),
          OutlinedButton(onPressed: () {}, child: const Text('Cancelar OS')),
        ]),
      ),
    ));
    expect(t.getSize(find.byType(OutlinedButton)).height,
        t.getSize(find.byType(FilledButton)).height);
  });

  testWidgets('abas encolhem em vez de cortar com letra grande', (t) async {
    t.view.physicalSize = const Size(360, 640);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(
      theme: construirTema(Brightness.light),
      home: MediaQuery(
        data: const MediaQueryData(
            size: Size(360, 640), textScaler: TextScaler.linear(1.6)),
        child: DefaultTabController(
          length: 2,
          child: Scaffold(
            appBar: AppBar(
              bottom: const TabBar(tabs: [
                Tab(child: RotuloSeletor('Fluxo de caixa')),
                Tab(child: RotuloSeletor('Fechamento de caixa')),
              ]),
            ),
          ),
        ),
      ),
    ));
    expect(t.takeException(), isNull);
    final aba = t.getRect(find.byType(RotuloSeletor).last);
    final texto = t.getRect(find.text('Fechamento de caixa'));
    expect(texto.left, greaterThanOrEqualTo(aba.left - 0.5));
    expect(texto.right, lessThanOrEqualTo(aba.right + 0.5));
  });
}
