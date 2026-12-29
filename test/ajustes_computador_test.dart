import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sysmec/app/tema.dart';
import 'package:sysmec/core/database/app_database.dart';
import 'package:sysmec/features/home/home_page.dart';

double _contraste(Color a, Color b) {
  final claro = a.computeLuminance(), escuro = b.computeLuminance();
  final maior = claro > escuro ? claro : escuro;
  final menor = claro > escuro ? escuro : claro;
  return (maior + 0.05) / (menor + 0.05);
}

void main() {
  test('verde de entrada dá para ler nos dois temas', () {
    for (final brilho in Brightness.values) {
      final cores = construirTema(brilho).colorScheme;
      for (final fundo in [cores.surface, cores.surfaceContainerLow]) {
        expect(_contraste(corEntrada(brilho), fundo), greaterThan(4.5),
            reason: '$brilho');
      }
    }
  });

  test('menu lateral alarga com a letra, sem tomar a janela', () {
    expect(larguraMenuAberto(TextScaler.noScaling, 1280), 244);
    expect(larguraMenuAberto(const TextScaler.linear(1.79), 1280),
        greaterThan(360));
    expect(larguraMenuAberto(const TextScaler.linear(2.25), 900), 360);
    expect(larguraMenuAberto(TextScaler.noScaling, 500), 244);
  });

  test('só o computador guarda os dados na pasta interna', () {
    expect(dadosNaPastaInterna(TargetPlatform.windows), isTrue);
    // Mudar no celular faria a atualização começar sem os dados.
    expect(dadosNaPastaInterna(TargetPlatform.android), isFalse);
    expect(dadosNaPastaInterna(TargetPlatform.iOS), isFalse);
  });

  testWidgets('todo o app usa a mesma fonte, inclusive os botões', (t) async {
    await t.pumpWidget(MaterialApp(
      theme: construirTema(Brightness.light),
      home: Scaffold(
        appBar: AppBar(title: const Text('Título')),
        body: Column(children: [
          const Text('Texto'),
          FilledButton(onPressed: () {}, child: const Text('Preenchido')),
          OutlinedButton(onPressed: () {}, child: const Text('Contornado')),
          TextButton(onPressed: () {}, child: const Text('Simples')),
          Chip(label: const Text('Etiqueta'), onDeleted: () {}),
          const TextField(decoration: InputDecoration(labelText: 'Campo')),
        ]),
      ),
    ));
    for (final rotulo in [
      'Título', 'Texto', 'Preenchido', 'Contornado', 'Simples', 'Etiqueta', 'Campo' //
    ]) {
      final linha = t.widget<RichText>(find.descendant(
          of: find.text(rotulo), matching: find.byType(RichText)));
      expect(linha.text.style?.fontFamily, 'Inter', reason: rotulo);
    }
  });
}
