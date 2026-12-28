import 'package:flutter_test/flutter_test.dart';
import 'package:sysmec/core/data/historico_cliente.dart';
import 'package:sysmec/core/util/json.dart';

void main() {
  Json os(String id, String status, String data, {String cliente = 'c'}) => {
        'id': id,
        'cliente_id': cliente,
        'status': status,
        'created_at': data,
      };
  Json item(String osId, int valor) => {
        'os_id': osId,
        'tipo': 'servico',
        'quantidade': 1,
        'valor_unitario_centavos': valor,
      };
  Json rec(String campo, String id, int valor, String status) =>
      {campo: id, 'valor_centavos': valor, 'status': status};

  test('saldo soma OS prontas, fiado e avulsos, sem contar em dobro', () {
    final h = historicoDoCliente(
      'c',
      veiculos: [
        {'id': 'v1', 'cliente_id': 'c', 'tipo': 'carro'},
        {'id': 'v2', 'cliente_id': 'outro', 'tipo': 'carro'},
        {'id': 'v3', 'cliente_id': 'c', 'deleted_at': '2026-12-25'},
      ],
      ordens: [
        os('orc', 'orcamento', '2026-12-20T10:00:00Z'),
        os('conc', 'concluida', '2026-12-22T10:00:00Z'),
        os('pend', 'entregue', '2026-12-21T10:00:00Z'),
        os('canc', 'cancelada', '2026-12-19T10:00:00Z'),
        os('alheia', 'concluida', '2026-12-23T10:00:00Z', cliente: 'outro'),
      ],
      itensOs: [
        item('orc', 50000),
        item('conc', 36900),
        item('pend', 10000),
        item('canc', 20000),
        item('alheia', 99900),
      ],
      vendas: [
        {'id': 'f', 'cliente_id': 'c', 'status': 'concluida'},
      ],
      itensVenda: [
        {'venda_id': 'f', 'quantidade': 2, 'preco_unitario_centavos': 4500},
      ],
      recebimentos: [
        rec('os_id', 'conc', 6900, 'recebido'),
        rec('os_id', 'conc', 5000, 'estornado'),
        // Fiado da OS entregue: já faz parte do total que falta.
        rec('os_id', 'pend', 10000, 'pendente'),
        rec('venda_id', 'f', 9000, 'pendente'),
        rec('cliente_id', 'c', 3333, 'pendente'),
        rec('cliente_id', 'c', 7777, 'recebido'),
        rec('cliente_id', 'outro', 1111, 'pendente'),
      ],
    );
    expect(h.veiculos.map((v) => v['id']), ['v1']);
    expect(h.ordens.map((o) => o.registro['id']),
        ['conc', 'pend', 'orc', 'canc']);
    expect(h.ordens.map((o) => o.falta), [30000, 10000, 0, 0]);
    expect(h.vendas.single, (registro: h.vendas.single.registro, total: 9000, falta: 9000));
    expect(h.saldo, 30000 + 10000 + 9000 + 3333);
  });

  test('recebido a mais não vira saldo negativo', () {
    final h = historicoDoCliente('c',
        veiculos: const [],
        ordens: [os('a', 'concluida', '2026-12-22T10:00:00Z')],
        itensOs: [item('a', 1000)],
        vendas: const [],
        itensVenda: const [],
        recebimentos: [rec('os_id', 'a', 1500, 'recebido')]);
    expect(h.saldo, 0);
  });
}
