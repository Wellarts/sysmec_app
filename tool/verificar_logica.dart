// Verificação da lógica pura (sem Flutter). Rode com:  dart run tool/verificar_logica.dart
import '../lib/core/util/calculos.dart';
import '../lib/core/util/documentos.dart';
import '../lib/core/util/formatos.dart';
import '../lib/core/util/json.dart';

var _falhas = 0;
var _total = 0;

void esperar(String descricao, Object? atual, Object? esperado) {
  _total++;
  final a = atual is List ? atual.join('|') : atual;
  final e = esperado is List ? esperado.join('|') : esperado;
  if (a != e) {
    _falhas++;
    print('FALHOU: $descricao -> obtido "$atual", esperado "$esperado"');
  }
}

void main() {
  // moeda
  esperar('moeda 0', formatarMoeda(0), 'R\$ 0,00');
  esperar('moeda 5', formatarMoeda(5), 'R\$ 0,05');
  esperar('moeda milhar', formatarMoeda(123456), 'R\$ 1.234,56');
  esperar('moeda milhão', formatarMoeda(123456789), 'R\$ 1.234.567,89');
  esperar('moeda negativa', formatarMoeda(-1050), '-R\$ 10,50');
  esperar('ler 12', lerMoeda('12'), 1200);
  esperar('ler 12,5', lerMoeda('12,5'), 1250);
  esperar('ler 12.5', lerMoeda('12.5'), 1250);
  esperar('ler 1.234,56', lerMoeda('1.234,56'), 123456);
  esperar('ler 1.234', lerMoeda('1.234'), 123400);
  esperar('ler R\$ 69,90', lerMoeda('R\$ 69,90'), 6990);
  esperar('ler vazio', lerMoeda(''), null);
  esperar('ler texto', lerMoeda('abc'), null);
  esperar('ler negativo', lerMoeda('-3'), null);

  // quantidade e percentual
  esperar('qtd 1,5', lerQuantidade('1,5'), 1.5);
  esperar('qtd zero', lerQuantidade('0'), null);
  esperar('fmt qtd 2', formatarQuantidade(2), '2');
  esperar('fmt qtd 2,5', formatarQuantidade(2.5), '2,5');
  esperar('fmt qtd 0,125', formatarQuantidade(0.125), '0,125');
  esperar('percentual 10,5', lerPercentual('10,5'), 10.5);
  esperar('percentual 101', lerPercentual('101'), null);
  esperar('fmt percentual', formatarPercentual(7.5), '7,5%');

  // datas
  esperar('data', formatarData(DateTime(2026, 12, 5)), '05/12/2026');
  esperar('data sql', dataSql(DateTime(2026, 1, 9)), '2026-01-09');
  esperar('data iso nula', formatarDataIso(null), '-');

  // totais de item (mesma conta do banco)
  esperar('item 2 x 10,00', totalItemCentavos(2, 1000, 0), 2000);
  esperar('item 1,5 x 33,33', totalItemCentavos(1.5, 3333, 0),
      5000); // 4999,5 -> 5000
  esperar('item com desconto', totalItemCentavos(3, 2500, 500), 7000);
  esperar('item 0,333 x 10,00', totalItemCentavos(0.333, 1000, 0), 333);

  // status da OS por função
  esperar('mecânico em andamento', proximosStatusOs('em_andamento', 'mecanico'),
      ['aguardando_peca', 'concluida']);
  esperar('atendente orçamento', proximosStatusOs('orcamento', 'atendente'),
      ['aprovada', 'cancelada']);
  esperar('mecânico orçamento', proximosStatusOs('orcamento', 'mecanico'),
      <String>[]);
  esperar('admin concluída', proximosStatusOs('concluida', 'admin'),
      ['entregue', 'cancelada']);
  esperar(
      'entregue sem saída', proximosStatusOs('entregue', 'admin'), <String>[]);
  esperar('editável', osEditavel('em_andamento'), true);
  esperar('não editável', osEditavel('concluida'), false);

  // código curto e json
  esperar('código curto', codigoCurto('a1b2c3d4-e5f6-7890-abcd-ef1234567890'),
      'A1B2C3');
  final j = <String, dynamic>{
    'n': 12,
    's': '7',
    'd': 2.5,
    'x': null,
    'b': true
  };
  esperar('json inteiro', j.inteiro('n'), 12);
  esperar('json inteiro de texto', j.inteiro('s'), 7);
  esperar('json decimal', j.decimal('d'), 2.5);
  esperar('json nulo', j.strN('x'), null);
  esperar('json flag', j.flag('b'), true);
  esperar('vazio para nulo', vazioParaNulo('  '), null);

  // texto do documento
  final doc = DocumentoComercial(
    titulo: 'Comprovante de venda',
    oficina: 'Oficina A',
    identificador: '#12',
    data: DateTime(2026, 12, 21, 10, 30),
    linhas: const [
      LinhaDoc(
          descricao: 'Filtro de óleo',
          quantidade: 2,
          unitarioCentavos: 4000,
          totalCentavos: 8000),
    ],
    subtotalCentavos: 8000,
    descontoCentavos: 500,
    totalCentavos: 7500,
    pagamentos: const [PagamentoDoc('pix', 7500)],
  );
  final texto = doc.textoWhatsapp();
  esperar('whatsapp traz total', texto.contains('*Total: R\$ 75,00*'), true);
  esperar('whatsapp traz desconto', texto.contains('Desconto: R\$ 5,00'), true);
  esperar('whatsapp traz item',
      texto.contains('- 2 x Filtro de óleo: R\$ 80,00'), true);
  esperar('whatsapp traz pagamento', texto.contains('Pix: R\$ 75,00'), true);
  esperar('whatsapp traz aviso', texto.endsWith('Documento sem valor fiscal.'),
      true);
  esperar('nome do arquivo', doc.nomeArquivo, 'Comprovante_de_venda_12.pdf');

  print('$_total verificações, $_falhas falha(s).');
  if (_falhas > 0) throw StateError('Há falhas na lógica.');
}
