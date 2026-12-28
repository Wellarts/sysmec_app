import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sysmec/core/data/contas.dart';
import 'package:sysmec/core/sync/sync_providers.dart';
import 'package:sysmec/core/ui/conta.dart';
import 'package:sysmec/core/util/json.dart';
import 'package:sysmec/features/auth/perfil.dart';
import 'package:sysmec/features/home/modulos.dart';

Json conta(String id, String tipo, {bool ativa = true, String dia = '01'}) => {
      'id': id,
      'nome': 'Conta $id',
      'tipo': tipo,
      'ativa': ativa,
      'created_at': '2026-12-${dia}T00:00:00Z',
    };

void main() {
  final caixa = conta('cx', 'caixa');
  final banco = conta('bk', 'banco');
  final maquininha = conta('mq', 'maquininha');

  test('cada forma de pagamento sugere a sua conta', () {
    final todas = [maquininha, banco, caixa];
    expect(contaPadrao(todas, 'dinheiro'), 'cx');
    expect(contaPadrao(todas, 'pix'), 'bk');
    expect(contaPadrao(todas, 'boleto'), 'bk');
    expect(contaPadrao(todas, 'credito'), 'mq');
    expect(contaPadrao(todas, 'debito'), 'mq');
    expect(contaPadrao(todas, 'fiado'), 'cx');
    expect(contaPadrao(todas), 'cx');
  });

  test('sem a conta certa, usa a próxima; conta desativada não conta', () {
    expect(contaPadrao([caixa, banco], 'credito'), 'bk');
    expect(contaPadrao([caixa], 'pix'), 'cx');
    expect(
        contaPadrao([caixa, banco, conta('mq', 'maquininha', ativa: false)],
            'credito'),
        'bk');
    expect(contaPadrao([], 'pix'), isNull);
    expect(
        contaPadrao([
          caixa,
          conta('novo', 'banco', dia: '20'),
          conta('antigo', 'banco', dia: '02'),
        ], 'pix'),
        'antigo');
  });

  test('saldo soma entradas, desconta saídas e ignora o que não aconteceu', () {
    Json l(String conta, String tipo, int valor, {bool feito = true}) => {
          'conta_id': conta,
          'tipo': tipo,
          'valor_centavos': valor,
          if (feito) 'data_realizada': '2026-12-27',
        };
    expect(
        saldosPorConta([
          l('cx', 'entrada', 5000),
          l('cx', 'saida', 6000),
          l('bk', 'entrada', 100),
          l('bk', 'entrada', 900, feito: false),
        ], []),
        {'cx': -1000, 'bk': 100});
    // A transferência conta uma vez só, com ou sem os lançamentos do servidor.
    final transferencia = {
      'conta_origem_id': 'cx',
      'conta_destino_id': 'bk',
      'valor_centavos': 300,
    };
    for (final doServidor in [
      <Json>[],
      [
        {...l('cx', 'saida', 300), 'origem': 'transferencia_saida'},
        {...l('bk', 'entrada', 300), 'origem': 'transferencia_entrada'},
      ],
    ]) {
      expect(
          saldosPorConta(
              [l('cx', 'entrada', 1000), ...doServidor], [transferencia]),
          {'cx': 700, 'bk': 300});
    }
  });

  test('transferência sugere Caixa para Banco e nunca a mesma conta', () {
    final todas = contasOrdenadas([maquininha, banco, caixa]);
    expect(contasDaTransferencia(todas, null, null), ('cx', 'bk'));
    expect(contasDaTransferencia(todas, 'mq', null), ('mq', 'bk'));
    expect(contasDaTransferencia(todas, 'bk', null), ('bk', 'cx'));
    expect(contasDaTransferencia(todas, null, 'cx'), ('mq', 'cx'));
    expect(contasDaTransferencia([caixa], null, null), ('cx', null));
    expect(ehTransferencia({'origem': 'transferencia_saida'}), isTrue);
    expect(ehTransferencia({'origem': 'pagamento'}), isFalse);
  });

  test('a tela é só do administrador; o atendente recebe só os nomes', () {
    List<String> menu(Funcao f) => modulosPara(f).map((m) => m.titulo).toList();
    expect(menu(Funcao.admin), contains('Contas'));
    expect(menu(Funcao.atendente), isNot(contains('Contas')));
    expect(menu(Funcao.mecanico), isNot(contains('Contas')));
    final doAtendente = tabelasDaFuncao(Funcao.atendente);
    expect(doAtendente, contains('contas_financeiras'));
    expect(doAtendente, isNot(contains('lancamentos')));
    expect(doAtendente, isNot(contains('transferencias')));
    final doAdmin = tabelasDaFuncao(Funcao.admin);
    expect(doAdmin.toSet().length, doAdmin.length);
  });

  testWidgets('com uma conta só não pergunta; com duas, devolve a escolhida',
      (tester) async {
    late BuildContext contexto;
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(body: Builder(builder: (c) {
      contexto = c;
      return const SizedBox();
    }))));

    Future<({String? conta})?> abrir(List<Json> contas) =>
        confirmarComConta(contexto,
            titulo: 'Receber?',
            mensagem: 'R\$ 10,00',
            confirmacao: 'Receber',
            rotuloConta: 'Entra em qual conta?',
            contas: contas,
            sugerida: contaPadrao(contas, 'pix'));

    var resposta = abrir([caixa]);
    await tester.pumpAndSettle();
    expect(find.text('Entra em qual conta?'), findsNothing);
    await tester.tap(find.text('Receber'));
    await tester.pumpAndSettle();
    expect((await resposta)?.conta, 'cx');

    resposta = abrir([caixa, banco]);
    await tester.pumpAndSettle();
    expect(find.text('Conta bk'), findsOneWidget);
    await tester.tap(find.text('Conta bk'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Conta cx'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Receber'));
    await tester.pumpAndSettle();
    expect((await resposta)?.conta, 'cx');

    resposta = abrir([caixa, banco]);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancelar'));
    await tester.pumpAndSettle();
    expect(await resposta, isNull);
  });
}
