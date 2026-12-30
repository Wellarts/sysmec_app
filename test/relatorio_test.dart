import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sysmec/core/data/armazem.dart';
import 'package:sysmec/core/sync/sync_providers.dart';
import 'package:sysmec/core/ui/relatorio_pdf.dart';
import 'package:sysmec/core/util/formatos.dart';
import 'package:sysmec/core/util/json.dart';
import 'package:sysmec/core/util/relatorio.dart';
import 'package:sysmec/features/auth/perfil.dart';
import 'package:sysmec/features/financeiro/financeiro_page.dart';
import 'package:sysmec/features/home/modulos.dart';
import 'package:sysmec/features/relatorios/relatorios_page.dart';

const _contas = <Json>[
  {'id': 'bk', 'nome': 'Banco', 'tipo': 'banco', 'ativa': true},
  {'id': 'cx', 'nome': 'Caixa', 'tipo': 'caixa', 'ativa': true},
];

Json _l(String dia, String conta, String tipo, int valor, String categoria,
        {String origem = 'recebimento', String? descricao}) =>
    {
      'conta_id': conta,
      'tipo': tipo,
      'valor_centavos': valor,
      'categoria': categoria,
      'origem': origem,
      'descricao': descricao,
      'data_realizada': dia,
      'data_prevista': dia,
    };

final _lancamentos = <Json>[
  _l('2026-11-20', 'cx', 'entrada', 1000, 'servicos'),
  _l('2026-11-21', 'cx', 'saida', 300, 'Aluguel', origem: 'pagamento'),
  // Saldo inicial com data no meio do período: não é movimento.
  _l('2026-12-10', 'bk', 'entrada', 50000, 'saldo_inicial',
      origem: 'saldo_inicial'),
  _l('2026-12-01', 'cx', 'entrada', 20000, 'servicos'),
  _l('2026-12-31', 'bk', 'entrada', 5000, 'vendas_balcao'),
  _l('2026-12-15', 'bk', 'entrada', 7000, 'servicos'),
  _l('2026-12-16', 'cx', 'saida', 2550, 'Aluguel',
      origem: 'pagamento', descricao: 'Aluguel; "dezembro"'),
  _l('2026-12-17', 'cx', 'saida', 4000, 'transferencia',
      origem: 'transferencia_saida'),
  _l('2026-12-17', 'bk', 'entrada', 4000, 'transferencia',
      origem: 'transferencia_entrada'),
  _l('2027-01-01', 'cx', 'entrada', 99999, 'servicos'),
  // Previsto, ainda não aconteceu.
  {..._l('2026-12-05', 'cx', 'entrada', 88888, 'servicos'), 'data_realizada': null},
];

RelatorioFinanceiro _dezembro([List<Json>? lancamentos]) => montarRelatorio(
      inicio: DateTime(2026, 12, 1),
      fim: DateTime(2026, 12, 31),
      lancamentos: lancamentos ?? _lancamentos,
      contas: _contas,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('soma o período, com o primeiro e o último dia', () {
    final r = _dezembro();
    expect(r.entradas, 32000);
    expect(r.saidas, 2550);
    expect(r.resultado, 29450);
    expect(r.transferido, 4000);
    expect([for (final c in r.entradasPorCategoria) (c.nome, c.centavos)],
        [('Serviços', 27000), ('Vendas de balcão', 5000)]);
    expect([for (final c in r.saidasPorCategoria) (c.nome, c.centavos)],
        [('Aluguel', 2550)]);
  });

  test('cada conta: saldo antes, movimento com transferência e saldo no fim',
      () {
    final r = _dezembro();
    expect([
      for (final c in r.contas)
        (c.nome, c.saldoAnterior, c.entradas, c.saidas, c.saldoFinal)
    ], [
      ('Caixa', 700, 20000, 6550, 14150),
      ('Banco', 50000, 16000, 0, 66000),
    ]);
  });

  test('as somas fecham: resumo, categorias e contas', () {
    final r = _dezembro();
    int soma(Iterable<int> v) => v.fold(0, (s, x) => s + x);
    expect(soma(r.entradasPorCategoria.map((c) => c.centavos)), r.entradas);
    expect(soma(r.saidasPorCategoria.map((c) => c.centavos)), r.saidas);
    expect(soma(r.contas.map((c) => c.entradas)), r.entradas + r.transferido);
    expect(soma(r.contas.map((c) => c.saidas)), r.saidas + r.transferido);
  });

  test('período antes do saldo inicial não conta esse saldo', () {
    final r = montarRelatorio(
        inicio: DateTime(2026, 11, 1),
        fim: DateTime(2026, 11, 30),
        lancamentos: _lancamentos,
        contas: _contas);
    expect(r.contas.last.saldoFinal, 0);
    expect(r.contas.first.saldoFinal, 700);
    expect(r.periodo, '01/11/2026 a 30/11/2026');
    expect(r.nomeArquivo('pdf'), 'Relatorio_2026-11-01_a_2026-11-30.pdf');
  });

  test('planilha abre no Excel: marca, separador, vírgula e aspas', () {
    final bytes = gerarPlanilha(_dezembro());
    expect(bytes.take(3), [0xEF, 0xBB, 0xBF]);
    final linhas = const LineSplitter().convert(utf8.decode(bytes));
    expect(linhas.first, endsWith('Data;Conta;Categoria;Descrição;Entrada;Saída'));
    expect(linhas, hasLength(1 + _dezembro().lancamentos.length));
    expect(linhas[1], '01/12/2026;Caixa;Serviços;Serviços;200,00;');
    expect(linhas,
        contains('16/12/2026;Caixa;Aluguel;"Aluguel; ""dezembro""";;25,50'));
  });

  test('planilha: descrição não vira fórmula', () {
    final texto = utf8.decode(gerarPlanilha(_dezembro([
      _l('2026-12-02', 'cx', 'saida', 5, 'Outros', descricao: '=1+1'),
    ])));
    expect(texto, contains("Outros;'=1+1;;0,05"));
  });

  test('gera o PDF, também vazio e com muitas páginas', () async {
    for (final lista in [
      _lancamentos,
      <Json>[],
      [for (var i = 0; i < 400; i++) _l('2026-12-02', 'cx', 'entrada', 100, 'servicos')],
    ]) {
      final pdf = await gerarPdfRelatorio(_dezembro(lista), {'nome': 'Oficina'});
      expect(String.fromCharCodes(pdf.take(4)), '%PDF');
    }
  });

  test('só o administrador vê os relatórios', () {
    bool ve(Funcao f) => modulosPara(f).any((m) => m.titulo == 'Relatórios');
    expect(ve(Funcao.admin), isTrue);
    expect(ve(Funcao.atendente), isFalse);
    expect(ve(Funcao.mecanico), isFalse);
  });

  testWidgets('os totais são iguais aos do extrato por conta', (tester) async {
    tester.view.physicalSize = const Size(900, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    const perfil = Perfil(
        id: 'u1', oficinaId: 'of1', nome: 'Ana', funcao: Funcao.admin);
    final agora = DateTime.now();
    final hoje = dataSql(agora);
    final antes = dataSql(DateTime(agora.year, agora.month, 0));
    final lancamentos = [
      _l(antes, 'cx', 'entrada', 1111, 'servicos'),
      _l(hoje, 'bk', 'entrada', 50000, 'saldo_inicial', origem: 'saldo_inicial'),
      _l(hoje, 'cx', 'entrada', 23456, 'servicos'),
      _l(hoje, 'cx', 'saida', 3210, 'Aluguel', origem: 'pagamento'),
      _l(hoje, 'bk', 'entrada', 789, 'vendas_balcao'),
      _l(hoje, 'cx', 'saida', 4000, 'transferencia',
          origem: 'transferencia_saida'),
      _l(hoje, 'bk', 'entrada', 4000, 'transferencia',
          origem: 'transferencia_entrada'),
    ];
    Future<void> abrir(Widget pagina) async {
      await tester.pumpWidget(ProviderScope(
        key: UniqueKey(),
        overrides: [
          outboxProvider.overrideWith((ref) => Stream.value(const [])),
          tabelaProvider.overrideWith((ref, tabela) => Stream.value(switch (tabela) {
                'lancamentos' => lancamentos,
                'contas_financeiras' => _contas,
                _ => const <Json>[],
              })),
        ],
        child: MaterialApp(home: Scaffold(body: pagina)),
      ));
      await tester.pumpAndSettle();
    }

    // Extrato: [entradas, saídas] de cada escolha de conta.
    await abrir(const FinanceiroPage(perfil: perfil));
    final extrato = <String, List<String>>{};
    for (final conta in ['Todas as contas', 'Caixa', 'Banco']) {
      await tester.tap(find.widgetWithText(ChoiceChip, conta));
      await tester.pumpAndSettle();
      extrato[conta] = [
        for (final rotulo in ['Entradas', 'Saídas'])
          tester
              .widgetList<Text>(find.descendant(
                  of: find
                      .ancestor(
                          of: find.text(rotulo), matching: find.byType(Column))
                      .first,
                  matching: find.byType(Text)))
              .last
              .data!
      ];
    }
    expect(extrato['Todas as contas'], ['R\$ 242,45', 'R\$ 32,10']);

    await abrir(const RelatoriosPage(perfil: perfil));
    final valores = {
      for (final rotulo in ['Entradas', 'Saídas'])
        rotulo: [
          for (final e in find.text(rotulo).evaluate())
            ((e.findAncestorWidgetOfExactType<Row>()!).children.last as Text)
                .data!
        ]
    };
    // Na tela: o resumo, depois o Caixa, depois o Banco.
    for (final (i, conta) in ['Todas as contas', 'Caixa', 'Banco'].indexed) {
      expect([valores['Entradas']![i], valores['Saídas']![i]], extrato[conta],
          reason: conta);
    }
    expect(find.text('Planilha'), findsOneWidget);
    expect(find.text('PDF'), findsOneWidget);
  });
}
