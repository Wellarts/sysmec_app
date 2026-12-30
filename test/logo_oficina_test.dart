import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';
import 'package:sysmec/core/data/armazem.dart';
import 'package:sysmec/core/data/consultas.dart';
import 'package:sysmec/core/data/fotos.dart';
import 'package:sysmec/core/database/app_database.dart';
import 'package:sysmec/core/providers.dart';
import 'package:sysmec/core/ui/documento_pdf.dart';
import 'package:sysmec/core/ui/relatorio_pdf.dart';
import 'package:sysmec/core/util/json.dart';
import 'package:sysmec/core/util/lucro.dart';
import 'package:sysmec/core/util/relatorio.dart';
import 'package:sysmec/features/auth/perfil.dart';
import 'package:sysmec/features/parametros/parametros_page.dart';

const _of = '00000000-0000-4000-8000-000000000001';

Uint8List _imagem(int largura, int altura) {
  final i = img.Image(width: largura, height: altura)
    ..clear(img.ColorRgb8(20, 120, 90));
  img.fillCircle(i,
      x: largura ~/ 2,
      y: altura ~/ 2,
      radius: altura ~/ 3,
      color: img.ColorRgb8(250, 200, 40));
  return img.encodeJpg(i);
}

const _oficina = <String, dynamic>{
  'id': _of,
  'nome': 'Auto Mecânica São João & Filhos',
  'documento': '11.222.333/0001-81',
  'telefone': '(11) 98888-7777',
  'endereco': 'Rua das Oficinas, 1200, Galpão 3, Vila Industrial, São Paulo, SP',
  'logo_url': '$_of/logo/$_of/a.jpg',
};

Json _os(String status) => {
      'id': 'abcdef12',
      'numero': 1587,
      'status': status,
      'created_at': '2026-12-28T15:00:00Z',
      'desconto_centavos': 5000,
      'defeito_relatado': 'Barulho na roda dianteira ao frear – piora no frio.',
    };

List<Json> _itens(int n) => [
      for (var i = 0; i < n; i++)
        {
          'tipo': i.isEven ? 'peca' : 'servico',
          'descricao': i == 1
              ? 'Substituição das pastilhas e dos discos de freio dianteiros, com sangria do sistema e teste de rodagem'
              : 'Item número ${i + 1}',
          'quantidade': 1 + i % 3,
          'valor_unitario_centavos': 12345 + i * 100,
        },
    ];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  /// Com PDF_DIR, guarda os arquivos para conferir a aparência.
  void conferir(String nome, Uint8List pdf) {
    expect(String.fromCharCodes(pdf.take(4)), '%PDF');
    final pasta = Platform.environment['PDF_DIR'];
    if (pasta != null) File('$pasta/$nome.pdf').writeAsBytesSync(pdf);
  }

  bool temImagem(Uint8List pdf) =>
      latin1.decode(pdf).contains(RegExp(r'/Subtype\s*/Image'));

  test('a logo entra em todos os PDFs, larga, alta ou sem ela', () async {
    final larga = _imagem(800, 200);
    final alta = _imagem(300, 800);

    final orcamento = documentoDaOs(
        os: _os('orcamento'),
        itens: _itens(5),
        recebimentos: const [],
        oficina: _oficina,
        cliente: 'Maria Aparecida de Souza',
        veiculo: 'Honda Civic · ABC1D23',
        validade: DateTime(2027, 1, 4));
    expect(orcamento.logoOficina, _oficina['logo_url']);
    final comLogo = await gerarPdf(orcamento, logo: larga);
    final semLogo = await gerarPdf(orcamento);
    expect((temImagem(comLogo), temImagem(semLogo)), (true, false));
    conferir('orcamento', comLogo);
    conferir('orcamento_sem_logo', semLogo);

    conferir(
        'os_longa',
        await gerarPdf(
            documentoDaOs(
                os: _os('cancelada'),
                itens: _itens(60),
                recebimentos: const [
                  {'forma': 'pix', 'valor_centavos': 30000, 'status': 'recebido'},
                  {'forma': 'boleto', 'valor_centavos': 20000, 'status': 'x'},
                ],
                oficina: _oficina,
                cliente: 'Maria',
                veiculo: null),
            logo: alta));

    final recibo = reciboDaComissao(
        fechamento: const {
          'id': 'f1',
          'periodo_inicio': '2026-12-01',
          'periodo_fim': '2026-12-25',
          'total_centavos': 8000,
          'pago_em': '2026-12-25T15:00:00Z',
        },
        comissoes: const [
          {
            'fechamento_id': 'f1',
            'competencia': '2026-12-10',
            'valor_centavos': 8000,
            'percentual': 10,
            'base_centavos': 80000,
          }
        ],
        oficina: _oficina,
        beneficiario: 'Carlos Motor',
        origem: (_) => 'OS #5');
    expect(recibo.logoOficina, _oficina['logo_url']);
    final pdfRecibo = await gerarPdfRecibo(recibo, logo: larga);
    expect(temImagem(pdfRecibo), isTrue);
    conferir('recibo', pdfRecibo);

    final financeiro = await gerarPdfRelatorio(
        montarRelatorio(
          inicio: DateTime(2026, 12),
          fim: DateTime(2026, 12, 31),
          contas: const [
            {'id': 'cx', 'nome': 'Caixa', 'saldo_inicial_centavos': 0}
          ],
          lancamentos: [
            for (var i = 0; i < 50; i++)
              {
                'id': '$i',
                'conta_id': 'cx',
                'tipo': i % 4 == 0 ? 'saida' : 'entrada',
                'categoria': 'servicos',
                'descricao': 'Lançamento $i',
                'valor_centavos': 1000 * (i + 1),
                'data_realizada': '2026-12-${10 + i % 20}',
                'realizado': true,
              }
          ],
        ),
        _oficina,
        logo: larga);
    expect(temImagem(financeiro), isTrue);
    conferir('financeiro', financeiro);

    final lucro = await gerarPdfLucro(
        agruparLucro(const [], VisaoLucro.values.first, OrdemLucro.values.first,
            (_) => ''),
        '01/12/2026 a 31/12/2026',
        _oficina,
        logo: larga);
    expect(temImagem(lucro), isTrue);
    conferir('lucro', lucro);
  });

  group('dados da oficina', () {
    late AppDatabase db;

    Future<void> abrir(WidgetTester tester, {String? logo}) async {
      tester.view.physicalSize = const Size(900, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      db = AppDatabase.forTesting(NativeDatabase.memory());
      await db.gravarRegistro('oficinas', {..._oficina, 'logo_url': logo});
      if (logo != null) await db.guardarFoto(logo, _imagem(80, 40));
      await tester.pumpWidget(ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          armazemProvider.overrideWithValue(Armazem(db, aoMudar: () {})),
          pegarFotoProvider.overrideWithValue(
              ({required camera, required tamanho}) async => _imagem(80, 40)),
          fotoProvider.overrideWith((ref, c) async => (await db.obterFoto(c))!),
        ],
        child: const MaterialApp(
          home: Scaffold(
            body: ParametrosPage(
                perfil: Perfil(
                    id: 'u', oficinaId: _of, nome: 'Ana', funcao: Funcao.admin)),
          ),
        ),
      ));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Editar'));
      await tester.pumpAndSettle();
    }

    Future<void> salvar(WidgetTester tester) async {
      await tester.tap(find.text('Salvar'));
      await tester.pumpAndSettle();
    }

    Future<void> fechar(WidgetTester tester) async {
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
      await db.close();
    }

    testWidgets('escolher a logo envia a imagem antes do cadastro',
        (tester) async {
      await abrir(tester);
      expect(find.text('Tirar logo'), findsNothing);
      // No Android, pergunta entre câmera e galeria.
      await tester.tap(find.text('Escolher logo'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Escolher uma foto pronta'));
      await tester.pumpAndSettle();
      expect(await db.select(db.syncOutbox).get(), isEmpty);
      await salvar(tester);

      final fila = await db.select(db.syncOutbox).get();
      expect(fila.map((i) => (i.tabela, i.operacao)),
          [('oficinas', 'foto'), ('oficinas', 'update')]);
      final caminho = (jsonDecode(fila.last.payload) as Json)['logo_url'];
      expect(caminho, matches('^$_of/logo/$_of/[0-9a-f-]{36}\\.jpg\$'));
      expect(await db.obterFoto(caminho as String), isNotNull);
      expect(find.bySemanticsLabel('Logo da oficina'), findsOneWidget);
      await fechar(tester);
    });

    testWidgets('tirar a logo limpa o cadastro', (tester) async {
      await abrir(tester, logo: _oficina['logo_url'] as String);
      await tester.tap(find.text('Tirar logo'));
      await tester.pumpAndSettle();
      await salvar(tester);
      final fila = await db.select(db.syncOutbox).get();
      expect(jsonDecode(fila.single.payload), {'logo_url': null});
      await fechar(tester);
    });

    testWidgets('salvar sem mexer na logo não a altera', (tester) async {
      await abrir(tester, logo: _oficina['logo_url'] as String);
      await salvar(tester);
      expect(await db.select(db.syncOutbox).get(), isEmpty);
      await fechar(tester);
    });
  });
}
