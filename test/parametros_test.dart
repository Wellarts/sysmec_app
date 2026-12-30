import 'package:flutter_test/flutter_test.dart';
import 'package:sysmec/core/data/consultas.dart';
import 'package:sysmec/core/ui/documento_pdf.dart';
import 'package:sysmec/core/util/formatos.dart';
import 'package:sysmec/core/util/json.dart';

Json _p(String chave, String valor) => {'chave': chave, 'valor': valor};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('formas de pagamento seguem o parâmetro e o fiado', () {
    const chave = 'financeiro.formas_pagamento_ativas';
    expect(formasAceitas([_p(chave, 'dinheiro, pix')]), ['dinheiro', 'pix']);
    expect(
        formasAceitas([
          _p(chave, 'credito'),
          _p('financeiro.permitir_fiado', 'true'),
        ]),
        ['credito', 'fiado']);
    // Sem parâmetro ou com valor estranho, não deixa a oficina sem receber.
    const todas = ['dinheiro', 'pix', 'debito', 'credito', 'boleto'];
    expect(formasAceitas([]), todas);
    expect(formasAceitas([_p(chave, 'xyz')]), todas);
  });

  test('medidor é exigido conforme o parâmetro, menos para bicicleta', () {
    final ligado = [_p('os.exigir_medidor_entrada', 'true')];
    expect(exigeMedidor(ligado, {'tipo': 'carro'}), isTrue);
    expect(exigeMedidor(ligado, null), isTrue);
    expect(exigeMedidor(ligado, {'tipo': 'bicicleta'}), isFalse);
    expect(exigeMedidor([_p('os.exigir_medidor_entrada', 'false')], null),
        isFalse);
    expect(exigeMedidor([], {'tipo': 'carro'}), isFalse);
  });

  test('medidor aceita ponto de milhar, vírgula e zero', () {
    expect(lerMedidor('45.000'), 45000);
    expect(lerMedidor('1.245.000,5'), 1245000.5);
    expect(lerMedidor('45000'), 45000);
    expect(lerMedidor('12.5'), 12.5);
    expect(lerMedidor('0'), 0);
    expect(lerMedidor('-1'), isNull);
    expect(lerMedidor('abc'), isNull);
  });

  test('validade do orçamento', () async {
    final os = <String, dynamic>{
      'id': 'abcdef12',
      'numero': 5,
      'status': 'orcamento',
      'created_at': DateTime(2026, 12, 28, 22).toUtc().toIso8601String(),
    };
    final p = [_p('os.validade_orcamento_dias', '7')];
    final v = validadeOrcamento(os, p)!;
    expect(v, DateTime(2027, 1, 4));
    expect(orcamentoVencido(v, agora: DateTime(2027, 1, 4, 23, 59)), isFalse);
    expect(orcamentoVencido(v, agora: DateTime(2027, 1, 5)), isTrue);
    expect(validadeOrcamento({...os, 'status': 'aprovada'}, p), isNull);
    expect(validadeOrcamento(os, [_p('os.validade_orcamento_dias', '0')]),
        isNull);

    final doc = documentoDaOs(
        os: os,
        itens: [],
        recebimentos: [],
        oficina: null,
        cliente: 'Ana',
        veiculo: null,
        validade: v);
    expect(doc.textoWhatsapp(), contains('Orçamento válido até 04/01/2027.'));
    expect(doc.nomeArquivo, 'Orcamento_5.pdf');
    expect(await gerarPdf(doc), isNotEmpty);
  });

  test('limite de desconto do atendente', () {
    final p = <Json>[
      {'chave': 'd', 'valor': '10'}
    ];
    String? aviso(int desconto, {bool admin = false}) =>
        avisoDesconto(p, 'd', admin: admin, bruto: 41000, desconto: desconto);
    expect(aviso(4100), isNull);
    expect(aviso(4101), contains('R\$ 41,00'));
    expect(aviso(4101, admin: true), isNull);
    expect(avisoDesconto([], 'd', admin: false, bruto: 1, desconto: 1), isNull);
  });
}
