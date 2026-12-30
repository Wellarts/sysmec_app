import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sysmec/core/data/armazem.dart';
import 'package:sysmec/core/data/consultas.dart';
import 'package:sysmec/core/ui/documento_pdf.dart';
import 'package:sysmec/core/util/documentos.dart';
import 'package:sysmec/core/util/json.dart';
import 'package:sysmec/features/auth/perfil.dart';
import 'package:sysmec/features/comissoes/comissoes_page.dart';

const _fechamento = <String, dynamic>{
  'id': 'f1',
  'beneficiario_mecanico_id': 'm1',
  'periodo_inicio': '2026-12-01',
  'periodo_fim': '2026-12-25',
  'total_centavos': 7200,
  'pago_em': '2026-12-25T15:00:00Z',
};

Json _comissao(String id, String dia, int valor,
        {String? fechamento = 'f1',
        double percentual = 0,
        int base = 0,
        int fixo = 0,
        String tipo = 'geracao'}) =>
    {
      'id': id,
      'beneficiario_mecanico_id': 'm1',
      'os_id': 'os1',
      'status': fechamento == null ? 'aprovada' : 'paga',
      'fechamento_id': fechamento,
      'competencia': dia,
      'valor_centavos': valor,
      'percentual': percentual,
      'base_centavos': base,
      'fixo_centavos': fixo,
      'tipo_registro': tipo,
    };

final _comissoes = [
  _comissao('c2', '2026-12-20', -800,
      percentual: 10, base: -8000, tipo: 'estorno'),
  _comissao('c1', '2026-12-10', 8000, percentual: 10, base: 70000, fixo: 1000),
  _comissao('c3', '2026-12-21', 500, fechamento: null),
];

ReciboComissao _recibo(List<Json> comissoes) => reciboDaComissao(
      fechamento: _fechamento,
      comissoes: comissoes,
      oficina: {'nome': 'Oficina Teste', 'telefone': '(11) 3333-4444'},
      beneficiario: 'Carlos Motor',
      origem: (_) => 'OS #5',
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('mostra beneficiário, período, itens do fechamento e total', () {
    final r = _recibo(_comissoes);
    expect(r.beneficiario, 'Carlos Motor');
    expect((r.inicio, r.fim, r.pagoEm),
        ('01/12/2026', '25/12/2026', '25/12/2026'));
    expect(r.itens.map((i) => (i.descricao, i.data, i.calculo, i.valorCentavos)),
        [
          ('OS #5', '10/12/2026', '10% de R\$ 700,00 + R\$ 10,00 fixo', 8000),
          ('OS #5 (estorno)', '20/12/2026', '10% de -R\$ 80,00', -800),
        ]);
    expect(r.totalCentavos, 7200);
    expect(r.completo, isTrue);
    expect(r.nomeArquivo, 'Recibo_de_comissao_01_12_2026_a_25_12_2026.pdf');
  });

  test('comissão de recebimento parcial diz que é parte', () {
    final r = _recibo([
      _comissao('a', '2026-12-25', 2105, percentual: 40, base: 18000),
      _comissao('b', '2026-12-25', 5095, percentual: 40, base: 18000),
    ]);
    expect(r.itens.map((i) => i.calculo).toSet(),
        {'40% de R\$ 180,00 (parte recebida)'});
    expect(r.completo, isTrue);
  });

  test('sem todos os itens sincronizados, o recibo não está completo', () {
    expect(_recibo(_comissoes.sublist(1)).completo, isFalse);
    expect(_recibo(const []).completo, isFalse);
  });

  test('gera o PDF, também com muitas linhas', () async {
    final bytes = await gerarPdfRecibo(_recibo(_comissoes));
    expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
    final destino = Platform.environment['RECIBO_PDF'];
    if (destino != null) File(destino).writeAsBytesSync(bytes);

    final muitas = await gerarPdfRecibo(_recibo([
      for (var i = 0; i < 120; i++) _comissao('$i', '2026-12-10', 60),
    ]));
    expect(muitas.length, greaterThan(bytes.length));
  });

  Future<void> abrir(WidgetTester tester, List<Json> comissoes) async {
    tester.view.physicalSize = const Size(1000, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final tabelas = {
      'comissoes': comissoes,
      'fechamentos_comissao': [_fechamento],
      'mecanicos': [
        {'id': 'm1', 'nome': 'Carlos Motor'}
      ],
    };
    await tester.pumpWidget(ProviderScope(
      overrides: [
        tabelaProvider.overrideWith(
            (ref, tabela) => Stream.value(tabelas[tabela] ?? const [])),
      ],
      child: const MaterialApp(
        home: Scaffold(
          body: ComissoesPage(
            perfil: Perfil(
                id: 'u1', oficinaId: 'of1', nome: 'Ana', funcao: Funcao.admin),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Recibo'), findsNothing);
    await tester.tap(find.text('Paga').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Recibo'));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('01/12/2026 a 25/12/2026'));
    await tester.pumpAndSettle();
  }

  testWidgets('admin escolhe o fechamento e vê o recibo', (tester) async {
    await abrir(tester, _comissoes);
    expect(find.text('Recibo de comissão'), findsOneWidget);
    expect(find.textContaining('2 itens · R\$ 72,00'), findsOneWidget);
    expect(find.text('Imprimir'), findsOneWidget);
    expect(find.text('PDF'), findsOneWidget);
  });

  testWidgets('avisa quando falta item, em vez de gerar recibo errado',
      (tester) async {
    await abrir(tester, _comissoes.sublist(1));
    expect(find.text('Recibo de comissão'), findsNothing);
    expect(find.textContaining('ainda não chegaram todas'), findsOneWidget);
  });
}
