import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sysmec/core/data/armazem.dart';
import 'package:sysmec/core/data/consultas.dart';
import 'package:sysmec/core/sync/sync_providers.dart';
import 'package:sysmec/core/ui/relatorio_pdf.dart';
import 'package:sysmec/core/util/json.dart';
import 'package:sysmec/core/util/lucro.dart';
import 'package:sysmec/core/util/relatorio.dart';
import 'package:sysmec/features/auth/perfil.dart';
import 'package:sysmec/features/relatorios/relatorios_page.dart';

String _em(int mes, int dia, [int hora = 12, int minuto = 0]) =>
    DateTime(2026, mes, dia, hora, minuto).toUtc().toIso8601String();

final _tabelas = <String, List<Json>>{
  'ordens_servico': [
    {
      'id': 'os1', 'numero': 1, 'status': 'entregue', 'total_centavos': 27000,
      'concluida_em': _em(12, 1, 0, 5), 'cliente_id': 'c1',
      'mecanico_responsavel_id': 'm1', 'criado_por': 'u1',
    },
    // Fora: outro mês, cancelada, aberta, e concluída só neste aparelho.
    {'id': 'os2', 'numero': 2, 'status': 'concluida', 'total_centavos': 999, 'concluida_em': _em(11, 30, 23, 55)},
    {'id': 'os3', 'numero': 3, 'status': 'cancelada', 'total_centavos': 999, 'concluida_em': _em(12, 5)},
    {'id': 'os4', 'numero': 4, 'status': 'aprovada', 'total_centavos': 999},
    {'id': 'os5', 'status': 'concluida', 'total_centavos': 999},
  ],
  'os_itens': [
    {'id': 'i1', 'os_id': 'os1', 'tipo': 'servico', 'descricao': 'Troca', 'quantidade': 1, 'valor_total_centavos': 20000, 'mecanico_id': 'm2'},
    {'id': 'i2', 'os_id': 'os1', 'tipo': 'peca', 'descricao': 'Óleo', 'peca_id': 'p1', 'quantidade': 2, 'valor_total_centavos': 10000},
    {'id': 'ix', 'os_id': 'os1', 'tipo': 'peca', 'descricao': 'Removido', 'quantidade': 1, 'valor_total_centavos': 5000, 'deleted_at': '2026-12-01'},
    for (final n in ['2', '3', '4', '5'])
      {'id': 'i-$n', 'os_id': 'os$n', 'tipo': 'servico', 'quantidade': 1, 'valor_total_centavos': 999},
  ],
  'vendas': [
    // 2 óleos com 10% de desconto; 1 voltou.
    {'id': 'v1', 'numero': 1, 'status': 'concluida', 'subtotal_centavos': 9000, 'total_centavos': 8100, 'concluida_em': _em(12, 31, 23, 50), 'cliente_id': 'c2', 'vendedor_id': 'u2'},
    // Bateria sem custo, sem cliente.
    {'id': 'v2', 'numero': 2, 'status': 'concluida', 'subtotal_centavos': 50000, 'total_centavos': 50000, 'concluida_em': _em(12, 10), 'vendedor_id': 'u2'},
    {'id': 'v3', 'numero': 3, 'status': 'cancelada', 'total_centavos': 4500, 'concluida_em': _em(12, 10)},
    // Toda devolvida.
    {'id': 'v4', 'numero': 4, 'status': 'concluida', 'subtotal_centavos': 4500, 'total_centavos': 4500, 'concluida_em': _em(12, 11), 'cliente_id': 'c3', 'vendedor_id': 'u1'},
  ],
  'venda_itens': [
    {'id': 'vi1', 'venda_id': 'v1', 'peca_id': 'p1', 'quantidade': 2, 'valor_total_centavos': 9000},
    {'id': 'vi2', 'venda_id': 'v2', 'peca_id': 'p2', 'quantidade': 1, 'valor_total_centavos': 50000},
    {'id': 'vi3', 'venda_id': 'v3', 'peca_id': 'p1', 'quantidade': 1, 'valor_total_centavos': 4500},
    {'id': 'vi4', 'venda_id': 'v4', 'peca_id': 'p1', 'quantidade': 1, 'valor_total_centavos': 4500},
  ],
  'venda_devolucao_itens': [
    {'id': 'd1', 'venda_item_id': 'vi1', 'quantidade': 1},
    {'id': 'd2', 'venda_item_id': 'vi4', 'quantidade': 1},
  ],
  'movimentos_estoque': [
    {'os_id': 'os1', 'peca_id': 'p1', 'quantidade': -2, 'custo_unitario_centavos': 2650},
    {'venda_id': 'v1', 'peca_id': 'p1', 'quantidade': -2, 'custo_unitario_centavos': 2650},
    {'venda_id': 'v1', 'peca_id': 'p1', 'quantidade': 1, 'custo_unitario_centavos': 2650},
    {'venda_id': 'v2', 'peca_id': 'p2', 'quantidade': -1, 'custo_unitario_centavos': 0},
    {'venda_id': 'v4', 'peca_id': 'p1', 'quantidade': -1, 'custo_unitario_centavos': 2650},
    {'venda_id': 'v4', 'peca_id': 'p1', 'quantidade': 1, 'custo_unitario_centavos': 2650},
    // Compra: não é custo de ninguém.
    {'peca_id': 'p1', 'quantidade': 10, 'custo_unitario_centavos': 2650},
  ],
  'comissoes': [
    {'os_id': 'os1', 'os_item_id': 'i1', 'valor_centavos': 5000},
    {'os_id': 'os1', 'os_item_id': 'i1', 'valor_centavos': -1000, 'tipo_registro': 'estorno'},
    {'venda_id': 'v2', 'valor_centavos': 2500},
  ],
  'recebimentos': [
    {'os_id': 'os1', 'status': 'recebido', 'taxa_centavos': 300},
    {'os_id': 'os1', 'status': 'estornado', 'taxa_centavos': 9999},
  ],
  'pecas': [
    {'id': 'p1', 'nome': 'Óleo 10W30'},
    {'id': 'p2', 'nome': 'Bateria'},
  ],
  'mecanicos': [
    {'id': 'm1', 'nome': 'Carlos'},
    {'id': 'm2', 'nome': 'Davi'},
  ],
  'usuarios': [
    {'id': 'u1', 'nome': 'Ana'},
    {'id': 'u2', 'nome': 'Bruno'},
  ],
};

const _nomes = {
  'c1': 'José', 'c2': 'Maria', 'c3': 'Rita', 'm1': 'Carlos', 'm2': 'Davi',
  'u1': 'Ana', 'u2': 'Bruno', 'p1': 'Óleo 10W30', 'p2': 'Bateria',
};

List<LinhaLucro> _linhas() => linhasDeLucro(
      inicio: DateTime(2026, 12, 1),
      fim: DateTime(2026, 12, 31),
      ordens: _tabelas['ordens_servico']!,
      itensOs: _tabelas['os_itens']!,
      vendas: _tabelas['vendas']!,
      itensVenda: _tabelas['venda_itens']!,
      itensDevolucao: _tabelas['venda_devolucao_itens']!,
      movimentos: _tabelas['movimentos_estoque']!,
      comissoes: _tabelas['comissoes']!,
      recebimentos: _tabelas['recebimentos']!,
      pecas: porId(_tabelas['pecas']!),
    );

RelatorioLucro _r(VisaoLucro v, [OrdemLucro o = OrdemLucro.faturamento]) =>
    agruparLucro(_linhas(), v, o, (id) => _nomes[id]!);

List<(String, int, int)> _resumo(RelatorioLucro r) =>
    [for (final g in r.grupos) (g.nome, g.faturamento, g.lucro)];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('ratear não perde nem cria centavos', () {
    expect(ratear(100, [1, 1, 1]), [33, 34, 33]);
    expect(ratear(-100, [1, 1, 1]).reduce((a, b) => a + b), -100);
    expect(ratear(7, [0, 0]).reduce((a, b) => a + b), 7);
    expect(ratear(7, []), isEmpty);
  });

  test('OS e vendas: desconto, custo, comissão, taxa e devolução', () {
    final r = _r(VisaoLucro.documentos);
    // OS: 270,00 - 53,00 de óleo - 40,00 de comissão - 3,00 de taxa.
    // Venda 1: 81,00 menos a metade devolvida, menos 26,50 de custo.
    expect(_resumo(r), [
      ('Venda 2', 50000, 47500),
      ('OS 1 · José', 27000, 17400),
      ('Venda 1 · Maria', 4050, 1400),
    ]);
    expect(r.total.faturamento, 81050);
    expect(r.total.lucro, 66300);
    expect(r.grupos.first.semCusto, isTrue);
    expect(r.grupos[1].semCusto, isFalse);
    expect(r.grupos[1].margem, 64.4);
  });

  test('clientes: por lucro, com as vendas sem cliente à parte', () {
    final r = _r(VisaoLucro.clientes, OrdemLucro.lucro);
    expect(_resumo(r), [('José', 27000, 17400), ('Maria', 4050, 1400)]);
    expect(r.fora!.faturamento, 50000);
    expect(textoFora(r), contains('Sem cliente informado: R\$ 500,00'));
  });

  test('mecânicos: o do item, ou o responsável; sem as vendas', () {
    final r = _r(VisaoLucro.mecanicos);
    // Davi fez o serviço: 180,00 - 40,00 - 2,00. O óleo ficou com o Carlos.
    expect(_resumo(r), [('Davi', 18000, 13800), ('Carlos', 9000, 3600)]);
    expect(r.total.faturamento, 27000);
    expect(r.fora, isNull);
  });

  test('atendentes: quem abriu a OS ou fez a venda', () {
    expect(_resumo(_r(VisaoLucro.atendentes)),
        [('Bruno', 54050, 48900), ('Ana', 27000, 17400)]);
  });

  test('peças: soma OS e balcão, sem o que voltou; ordena por margem', () {
    final r = _r(VisaoLucro.pecas, OrdemLucro.margem);
    expect(_resumo(r),
        [('Bateria', 50000, 47500), ('Óleo 10W30', 13050, 5000)]);
    expect(r.grupos.last.quantidade, 3);
    expect(r.grupos.last.custo, 7950);
    expect(r.grupos.first.semCusto, isTrue);
  });

  test('todas as visões fecham com o total', () {
    for (final v in [VisaoLucro.documentos, VisaoLucro.clientes, VisaoLucro.atendentes]) {
      final r = _r(v);
      final soma = r.grupos.fold<int>(0, (s, g) => s + g.lucro);
      expect(soma + (r.fora?.lucro ?? 0), 66300, reason: v.aba);
    }
  });

  test('só os 10 primeiros, e o total conta todos', () {
    final linhas = [
      for (var i = 1; i <= 12; i++)
        LinhaLucro(
          ehOs: true, documentoId: '$i', documento: 'OS $i',
          data: DateTime(2026, 12, 1), clienteId: 'c$i', mecanicoId: null,
          atendenteId: null, pecaId: null, ehPeca: false, descricao: '',
          quantidade: 1,
        )..faturamento = i * 100
    ];
    final r = agruparLucro(
        linhas, VisaoLucro.clientes, OrdemLucro.faturamento, (id) => id);
    expect(r.grupos, hasLength(10));
    expect(r.grupos.first.nome, 'c12');
    expect(r.grupos.last.nome, 'c3');
    expect(r.total.faturamento, 7800);
  });

  test('planilha com prejuízo, e PDF de cada visão', () async {
    final linhas = _linhas();
    linhas.first.comissao = 90000;
    final r = agruparLucro(
        linhas, VisaoLucro.mecanicos, OrdemLucro.lucro, (id) => _nomes[id]!);
    final texto = const LineSplitter()
        .convert(utf8.decode(gerarPlanilhaLucro(r)));
    expect(texto.first, contains('Mecânico;OS;Faturamento;Custo das peças'));
    expect(texto.last, 'Davi;1;180,00;0,00;900,00;2,00;-722,00;-401,1;');
    for (final v in VisaoLucro.values) {
      final pdf = await gerarPdfLucro(_r(v), 'dezembro', {'nome': 'Oficina'});
      expect(String.fromCharCodes(pdf.take(4)), '%PDF');
      final colunas = colunasLucro(v).length + 1;
      for (final l in const LineSplitter()
          .convert(utf8.decode(gerarPlanilhaLucro(_r(v))))) {
        expect(l.split(';'), hasLength(colunas));
      }
    }
  });

  for (final largura in [360.0, 1200.0]) {
    testWidgets('abas de lucro na tela de $largura', (tester) async {
      tester.view.physicalSize = Size(largura, 3000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final hoje = DateTime.now().toUtc().toIso8601String();
      await tester.pumpWidget(ProviderScope(
        overrides: [
          outboxProvider.overrideWith((ref) => Stream.value(const [])),
          clientesMapaProvider.overrideWith((ref) => Stream.value(const {})),
          tabelaProvider.overrideWith((ref, t) => Stream.value([
                for (final j in _tabelas[t] ?? const <Json>[])
                  {...j, if (j['concluida_em'] != null) 'concluida_em': hoje}
              ])),
        ],
        child: const MaterialApp(
          home: Scaffold(
            body: RelatoriosPage(
              perfil: Perfil(
                  id: 'u1', oficinaId: 'of1', nome: 'Ana', funcao: Funcao.admin),
            ),
          ),
        ),
      ));
      await tester.pumpAndSettle();
      for (final v in VisaoLucro.values) {
        final aba = find.widgetWithText(Tab, v.aba);
        await tester.ensureVisible(aba);
        await tester.tap(aba);
        await tester.pumpAndSettle();
        expect(find.text(v.titulo), findsOneWidget);
        expect(tester.takeException(), isNull);
      }
      expect(find.text('1. Bateria'), findsOneWidget);
      expect(find.text('Peça sem custo: lucro maior que o real'), findsOneWidget);
      await tester.tap(find.text('Mês passado'));
      await tester.pumpAndSettle();
      expect(find.text('Nada concluído no período'), findsOneWidget);
    });
  }
}
