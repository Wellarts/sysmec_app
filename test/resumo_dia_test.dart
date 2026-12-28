import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sysmec/app/tema.dart';
import 'package:sysmec/core/util/resumo_dia.dart';
import 'package:sysmec/features/home/movimento_do_dia.dart';

void main() {
  final agora = DateTime(2026, 12, 25, 22, 30);
  String em(int dia, [int hora = 12]) =>
      DateTime(2026, 12, dia, hora).toUtc().toIso8601String();

  test('faturamento soma OS e vendas no dia da conclusão e desconta devoluções',
      () {
    final r = faturamentoDiario(
      agora: agora,
      ordens: [
        {
          'status': 'entregue',
          'concluida_em': em(25, 22),
          'total_centavos': 10000
        },
        {'status': 'concluida', 'concluida_em': em(24), 'total_centavos': 500},
        {'status': 'em_andamento', 'total_centavos': 999},
        {'status': 'cancelada', 'concluida_em': em(25), 'total_centavos': 999},
        {'status': 'concluida', 'concluida_em': em(1), 'total_centavos': 999},
      ],
      vendas: [
        {
          'id': 'v1',
          'status': 'concluida',
          'concluida_em': em(24),
          'subtotal_centavos': 2000,
          'total_centavos': 1800,
        },
        // Ainda não enviada: sem total nem data de conclusão.
        {
          'id': 'v2',
          'status': 'concluida',
          'created_at': em(25),
          'desconto_centavos': 100,
        },
        {
          'id': 'v3',
          'status': 'cancelada',
          'concluida_em': em(25),
          'total_centavos': 999
        },
      ],
      itensVenda: [
        {
          'id': 'i1',
          'venda_id': 'v1',
          'quantidade': 2,
          'valor_total_centavos': 2000
        },
        {
          'id': 'i2',
          'venda_id': 'v2',
          'quantidade': 1.5,
          'preco_unitario_centavos': 400
        },
      ],
      devolucoes: [
        {'id': 'd1', 'data': '2026-12-25'}
      ],
      itensDevolucao: [
        {'devolucao_id': 'd1', 'venda_item_id': 'i1', 'quantidade': 1}
      ],
    );
    expect(r.hoje, 10000 + 500 - 900);
    expect(r.ontem, 500 + 1800);
    expect(r.quantidadeHoje, 2);
    expect(r.valores.length, 7);
    expect(r.valores.first, 0);
  });

  test('recebimentos e pagamentos contam só o que foi baixado no dia', () {
    final rec = recebimentosDiarios(agora, [
      {
        'status': 'recebido',
        'data_recebimento': '2026-12-25',
        'valor_centavos': 300
      },
      {'status': 'recebido', 'valor_centavos': 50}, // ainda não enviado
      {
        'status': 'pendente',
        'data_prevista': '2026-12-25',
        'valor_centavos': 999
      },
      {
        'status': 'estornado',
        'data_recebimento': '2026-12-25',
        'valor_centavos': 999
      },
    ]);
    expect(rec.hoje, 350);
    final pag = pagamentosDiarios(DateTime(2027, 1, 1), [
      {'status': 'pago', 'data_pagamento': '2026-12-31', 'valor_centavos': 70},
      {'status': 'cancelado', 'valor_centavos': 999},
    ]);
    expect((pag.hoje, pag.ontem), (0, 70));
  });

  testWidgets('cartão do dia cabe em tela estreita, nos dois temas',
      (tester) async {
    for (final b in Brightness.values) {
      await tester.pumpWidget(MaterialApp(
        theme: construirTema(b),
        home: Scaffold(
          body: SizedBox(
            width: 220,
            child: CartaoDoDia(
              titulo: 'Faturamento do dia',
              explicacao: 'OS concluídas e vendas',
              icone: Icons.trending_up,
              resumo: recebimentosDiarios(agora, [
                {'status': 'recebido', 'valor_centavos': 123456789},
                {
                  'status': 'recebido',
                  'data_recebimento': '2026-12-24',
                  'valor_centavos': 1
                },
              ]),
            ),
          ),
        ),
      ));
      await tester.pumpAndSettle();
      expect(find.text('R\$ 1.234.567,89'), findsOneWidget);
      expect(find.text('Ontem: R\$ 0,01'), findsOneWidget);
      expect(find.text('hoje'), findsOneWidget);
      expect(
          find.byTooltip('sex, 25/12/2026: R\$ 1.234.567,89'), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
  });
}
