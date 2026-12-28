import 'package:flutter_test/flutter_test.dart';
import 'package:sysmec/core/data/consultas.dart';

void main() {
  test('comprovante avisa cancelamento e devolução', () {
    expect(avisosComprovante('concluida', const []),
        (titulo: 'Comprovante de venda', observacao: null));
    expect(avisosComprovante('cancelada', const []).titulo,
        'Comprovante de venda cancelada');
    expect(
        avisosComprovante('concluida', const [
          (nome: 'Óleo', quantidade: 1.0),
          (nome: 'Filtro', quantidade: 2.0)
        ]).observacao,
        'Devolvido: 1 x Óleo, 2 x Filtro');
  });

  test('documento da OS cancelada e defeito identificado', () {
    final d = documentoDaOs(
        os: {
          'id': 'a',
          'numero': 5,
          'status': 'cancelada',
          'defeito_relatado': 'Luz acesa'
        },
        itens: const [],
        recebimentos: const [],
        oficina: null,
        cliente: null,
        veiculo: null);
    expect(d.titulo, 'Ordem de serviço cancelada');
    expect(d.observacao, 'Defeito relatado: Luz acesa');
  });

  test('acha placa repetida, menos a própria e as excluídas', () {
    final lista = [
      {'id': '1', 'identificador': 'tst-2b02'},
      {'id': '2', 'identificador': 'ABC1D23', 'deleted_at': '2026-12-25'},
      {'id': '3', 'identificador': null},
    ];
    expect(veiculoComIdentificador(lista, ' TST2B02 ')?['id'], '1');
    expect(veiculoComIdentificador(lista, 'TST2B02', exceto: '1'), isNull);
    expect(veiculoComIdentificador(lista, 'ABC1D23'), isNull);
    expect(veiculoComIdentificador(lista, ''), isNull);
  });
}
