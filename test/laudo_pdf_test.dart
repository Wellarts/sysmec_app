import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sysmec/core/data/consultas.dart';
import 'package:sysmec/core/ui/documento_pdf.dart';
import 'package:sysmec/core/util/documentos.dart';

DocumentoComercial _os(String status, String? laudo) => documentoDaOs(
      os: {
        'id': 'os1',
        'numero': 48,
        'status': status,
        'created_at': '2026-12-30T13:00:00Z',
        'defeito_relatado': 'Barulho ao frear',
        'laudo': laudo,
      },
      itens: const [
        {
          'id': 'i1',
          'tipo': 'servico',
          'descricao': 'Troca das pastilhas de freio',
          'quantidade': 1,
          'valor_unitario_centavos': 15000,
        }
      ],
      recebimentos: const [],
      oficina: const {'nome': 'Oficina Teste'},
      cliente: 'Marcos',
      veiculo: 'Fiat Argo',
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('o laudo sai no PDF do orçamento e da ordem de serviço', () async {
    for (final status in ['orcamento', 'em_andamento', 'entregue']) {
      final com = _os(status, ' Pastilhas gastas.\nDisco com sulcos. ');
      expect(com.laudo, 'Pastilhas gastas.\nDisco com sulcos.');
      final pdf = await gerarPdf(com);
      expect(pdf.length, greaterThan((await gerarPdf(_os(status, null))).length));
      final destino = Platform.environment['PDF_LAUDO'];
      if (destino != null) File('$destino/$status.pdf').writeAsBytesSync(pdf);
    }
  });

  test('laudo em branco não muda o PDF', () async {
    final vazio = await gerarPdf(_os('orcamento', null));
    final branco = await gerarPdf(_os('orcamento', ' \n '));
    expect((branco.length - vazio.length).abs(), lessThan(20));
  });

  test('laudo maior que uma página não impede o PDF', () async {
    final pdf = await gerarPdf(_os('em_andamento',
        List.generate(150, (i) => 'Linha $i do laudo.').join('\n')));
    expect(pdf, isNotEmpty);
    final destino = Platform.environment['PDF_LAUDO'];
    if (destino != null) File('$destino/longo.pdf').writeAsBytesSync(pdf);
  });
}
