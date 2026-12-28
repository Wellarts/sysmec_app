import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';
import 'package:sysmec/core/data/armazem.dart';
import 'package:sysmec/core/data/fotos.dart';
import 'package:sysmec/core/database/app_database.dart';
import 'package:sysmec/core/providers.dart';
import 'package:sysmec/core/util/checklist.dart';
import 'package:sysmec/core/util/comprimir_foto.dart';
import 'package:sysmec/core/util/json.dart';
import 'package:sysmec/features/auth/perfil.dart';
import 'package:sysmec/features/ordens_servico/checklist_page.dart';

const _os = '00000000-0000-4000-8000-000000000009';

/// Foto com muito detalhe, o pior caso para reduzir.
img.Image _ruido(int largura, int altura) {
  final sorte = Random(1);
  final foto = img.Image(width: largura, height: altura);
  for (final p in foto) {
    p.setRgb(sorte.nextInt(256), sorte.nextInt(256), sorte.nextInt(256));
  }
  return foto;
}

void main() {
  group('listas', () {
    test('são iguais às do banco', () {
      final sql = File('supabase/migrations/028_checklist_e_fotos.sql')
          .readAsStringSync();
      List<String> doBanco(String condicao) {
        final trecho = RegExp("$condicao then\\s+array\\[([^\\]]*)\\]")
            .firstMatch(sql)![1]!;
        return RegExp("'(\\w+)'").allMatches(trecho).map((m) => m[1]!).toList();
      }

      List<String> doApp(String? tipo, String etapa) =>
          [for (final i in itensChecklist(tipo, etapa)) i.chave];

      expect(doApp(null, 'saida'), doBanco("p_etapa = 'saida'"));
      for (final tipo in ['carro', 'moto', 'bicicleta', 'eletrico']) {
        final itens = doApp(tipo, 'entrada');
        expect(itens, doBanco("p_tipo = '$tipo'"), reason: tipo);
        expect(itens.toSet(), hasLength(10), reason: tipo);
      }
    });

    test('conta o que falta só desta OS e desta etapa', () {
      Json r(String os, String etapa, String item) =>
          {'os_id': os, 'etapa': etapa, 'item': item};
      final todas = [
        r(_os, 'entrada', 'pneus'),
        r(_os, 'saida', 'veiculo_limpo'),
        r('outra', 'entrada', 'freios'),
      ];
      expect(faltamNoChecklist(todas, _os, 'carro', 'entrada'), 9);
      expect(faltamNoChecklist(todas, _os, 'carro', 'saida'), 3);
    });
  });

  test('o checklist só trava a OS quando o parâmetro exige', () {
    String? p(String atual, String nova,
            {bool entrada = true, bool saida = true}) =>
        checklistPendente(
            atual: atual,
            nova: nova,
            exigeEntrada: entrada,
            exigeSaida: saida,
            faltamEntrada: 1,
            faltamSaida: 1);
    expect(p('aprovada', 'em_andamento'), 'entrada');
    expect(p('orcamento', 'em_andamento'), 'entrada');
    expect(p('aprovada', 'concluida'), 'entrada');
    expect(p('aprovada', 'concluida', entrada: false), 'saida');
    expect(p('em_andamento', 'concluida'), 'saida');
    expect(p('em_andamento', 'concluida', saida: false), isNull);
    expect(p('aguardando_peca', 'em_andamento'), isNull);
    expect(p('orcamento', 'aprovada'), isNull);
    expect(p('aprovada', 'cancelada'), isNull);
  });

  group('redução da foto', () {
    test('cabe no limite mesmo no pior caso', () {
      final original = img.encodeJpg(_ruido(1600, 1200), quality: 95);
      final menor = comprimirFoto(original, fotoOs)!;
      expect(original.length, greaterThan(1024 * 1024));
      expect(menor.length, lessThanOrEqualTo(fotoOs.bytes));
      final foto = img.decodeJpg(menor)!;
      expect(foto.width / foto.height, closeTo(4 / 3, 0.02));
    });

    test('foto simples mantém 1024 de lado e perde os dados da câmera', () {
      final grande = img.Image(width: 2000, height: 1000)
        ..clear(img.ColorRgb8(200, 30, 30));
      grande.exif.gpsIfd['GPSLatitudeRef'] = 'S';
      grande.exif.imageIfd.orientation = 6; // tirada em pé
      final foto =
          img.decodeJpg(comprimirFoto(img.encodeJpg(grande), fotoOs)!)!;
      expect((foto.width, foto.height), (512, 1024));
      expect(foto.exif.gpsIfd.isEmpty, isTrue);
    });

    test('print transparente fica com fundo branco', () {
      final png =
          img.encodePng(img.Image(width: 20, height: 20, numChannels: 4));
      final foto = img.decodeJpg(comprimirFoto(png, fotoComprovante)!)!;
      expect(foto.getPixel(10, 10).r, greaterThan(250));
    });

    test('arquivo que não é foto', () {
      expect(comprimirFoto(Uint8List.fromList([1, 2, 3]), fotoOs), isNull);
    });
  });

  group('tela', () {
    late AppDatabase db;
    late Armazem armazem;
    late Uint8List? daCamera; // null = a pessoa desistiu
    final foto = img.encodeJpg(img.Image(width: 8, height: 8));

    Future<void> abrir(WidgetTester tester,
        {String status = 'aprovada', String etapa = 'entrada'}) async {
      daCamera = foto;
      tester.view.physicalSize = const Size(1080, 6000);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      db = AppDatabase.forTesting(NativeDatabase.memory());
      armazem = Armazem(db, aoMudar: () {});
      await db.gravarRegistro('ordens_servico',
          {'id': _os, 'numero': 7, 'status': status, 'veiculo_id': 'v'});
      await db.gravarRegistro(
          'veiculos', {'id': 'v', 'tipo': 'moto', 'modelo': 'CG'});
      await tester.pumpWidget(ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          armazemProvider.overrideWithValue(armazem),
          pegarFotoProvider.overrideWithValue(
              ({required camera, required tamanho}) async => daCamera),
        ],
        child: MaterialApp(
          home: ChecklistPage(
              perfil: const Perfil(
                  id: 'u', oficinaId: 'of', nome: 'Ana', funcao: Funcao.admin),
              osId: _os,
              etapa: etapa),
        ),
      ));
      await tester.pumpAndSettle();
    }

    Future<void> fechar(WidgetTester tester) async {
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
      await db.close();
    }

    testWidgets('OK grava na hora', (tester) async {
      await abrir(tester);
      await tester.tap(find.text('OK').first);
      await tester.pumpAndSettle();
      expect(find.text('1 de 10 itens respondidos'), findsOneWidget);
      final fila = await db.select(db.syncOutbox).get();
      expect(
          fila.single.registroId, idItemChecklist(_os, 'entrada', 'pintura'));
      await fechar(tester);
    });

    Future<Json?> resposta(String item) =>
        db.obterRegistro('os_checklist', idItemChecklist(_os, 'entrada', item));

    /// Marca o primeiro item com problema e escolhe tirar a foto.
    Future<void> marcarProblema(WidgetTester tester) async {
      await tester.tap(find.text('Com problema').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Tirar foto'));
      await tester.pumpAndSettle();
    }

    testWidgets('problema só fica marcado com a foto', (tester) async {
      await abrir(tester);
      daCamera = null;
      await marcarProblema(tester);
      expect(await resposta('pintura'), isNull);
      expect(await db.select(db.syncOutbox).get(), isEmpty);

      daCamera = foto;
      await marcarProblema(tester);
      final r = (await resposta('pintura'))!;
      expect(r['situacao'], 'problema');
      expect(r['foto'], startsWith('of/os/$_os/'));
      expect(await db.obterFoto(r['foto'] as String), foto);
      final fila = await db.select(db.syncOutbox).get();
      expect(fila.map((i) => i.operacao), ['foto', 'insert']);
      expect(find.text('Trocar foto'), findsOneWidget);
      await fechar(tester);
    });

    testWidgets('voltar para OK avisa e tira a foto', (tester) async {
      await abrir(tester);
      await marcarProblema(tester);
      await tester.tap(find.text('OK').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Mudar'));
      await tester.pumpAndSettle();
      final r = (await resposta('pintura'))!;
      expect((r['situacao'], r['foto']), ('ok', null));
      await fechar(tester);
    });

    testWidgets('na saída, problema não pede foto', (tester) async {
      await abrir(tester, status: 'em_andamento', etapa: 'saida');
      await tester.tap(find.text('Com problema').first);
      await tester.pumpAndSettle();
      expect(find.text('Tirar foto'), findsNothing);
      expect(find.text('1 de 4 itens respondidos'), findsOneWidget);
      await fechar(tester);
    });

    testWidgets('etapa encerrada não aceita mudança', (tester) async {
      await abrir(tester, status: 'concluida');
      await tester.tap(find.text('OK').first);
      await tester.pumpAndSettle();
      expect(await db.select(db.syncOutbox).get(), isEmpty);
      expect(find.textContaining('já foi encerrada'), findsOneWidget);
      await fechar(tester);
    });
  });
}
