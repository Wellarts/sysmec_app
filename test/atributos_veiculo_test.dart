import 'dart:convert';

import 'package:drift/drift.dart' show OrderingTerm;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sysmec/core/data/armazem.dart';
import 'package:sysmec/core/data/consultas.dart';
import 'package:sysmec/core/database/app_database.dart';
import 'package:sysmec/core/util/atributos_veiculo.dart';
import 'package:sysmec/core/util/calculos.dart';
import 'package:sysmec/core/util/json.dart';
import 'package:sysmec/features/auth/perfil.dart';
import 'package:sysmec/features/veiculos/veiculo_form_page.dart';

void main() {
  late AppDatabase db;
  late Armazem armazem;

  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    armazem = Armazem(db, aoMudar: () {});
  });
  tearDown(() => db.close());

  Future<List<ItemOutbox>> fila() =>
      (db.select(db.syncOutbox)..orderBy([(o) => OrderingTerm.asc(o.id)]))
          .get();

  Future<void> gravar(
          String veiculo, Map<String, Json> antes, Map<String, String?> v) =>
      gravarAtributos(armazem,
          oficinaId: 'of1', veiculoId: veiculo, antes: antes, valores: v);

  test('todo tipo de veículo tem campos próprios, sem chave repetida', () {
    for (final tipo in rotulosTipoVeiculo.keys) {
      expect(atributosDoTipo(tipo), isNotEmpty, reason: tipo);
    }
    expect(chavesAtributos.toSet(), hasLength(chavesAtributos.length));
  });

  test('cria, muda e apaga, enviando só o que mudou', () async {
    final id = armazem.novoId();
    await gravar(id, {}, {'aro': '29', 'marchas': null});
    var salvos = await lerAtributos(armazem, id);
    expect(salvos.keys, ['aro']);
    expect(await fila(), hasLength(1));

    await gravar(id, salvos, {'aro': '29'});
    expect(await fila(), hasLength(1));

    await gravar(id, salvos, {'aro': null});
    salvos = await lerAtributos(armazem, id);
    expect(salvos['aro']!.strN('valor'), isNull);
    expect(jsonDecode((await fila()).last.payload), {'valor': null});

    // Preencher de novo altera a mesma linha: o banco só aceita uma por chave.
    await gravar(id, salvos, {'aro': '26'});
    expect((await fila()).last.operacao, 'update');
    expect((await lerAtributos(armazem, id))['aro']!.str('valor'), '26');
  });

  test('não mistura veículos, e o id depende do veículo e do campo', () async {
    final a = armazem.novoId(), b = armazem.novoId();
    await gravar(a, {}, {'aro': '29'});
    await gravar(b, {}, {'bateria': '36 V'});
    expect((await lerAtributos(armazem, a)).keys, ['aro']);
    expect(idAtributo(a, 'aro'), idAtributo(a, 'aro'));
    expect(idAtributo(a, 'aro'), isNot(idAtributo(b, 'aro')));
    expect(idAtributo(a, 'aro'), isNot(idAtributo(a, 'marchas')));
  });

  testWidgets('a tela mostra só os campos do tipo escolhido', (tester) async {
    tester.view.physicalSize = const Size(1000, 2600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        armazemProvider.overrideWithValue(armazem),
        clientesMapaProvider.overrideWith((ref) => Stream.value(const {})),
      ],
      child: const MaterialApp(
        home: VeiculoFormPage(
          perfil: Perfil(
              id: 'u1',
              oficinaId: 'of1',
              nome: 'Ana',
              funcao: Funcao.atendente),
        ),
      ),
    ));
    await tester.pumpAndSettle();

    var atual = 'carro';
    for (final tipo in ['carro', 'moto', 'bicicleta', 'eletrico']) {
      if (tipo != atual) {
        await tester.tap(find.text(rotulosTipoVeiculo[atual]!));
        await tester.pumpAndSettle();
        await tester.tap(find.text(rotulosTipoVeiculo[tipo]!).last);
        await tester.pumpAndSettle();
        atual = tipo;
      }
      final doTipo = atributosDoTipo(tipo).map((a) => a.chave).toSet();
      for (final chave in chavesAtributos) {
        expect(find.byKey(ValueKey(chave)),
            doTipo.contains(chave) ? findsOneWidget : findsNothing,
            reason: '$chave em $tipo');
      }
    }
  });
}
