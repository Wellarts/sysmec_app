import 'calculos.dart';
import 'formatos.dart';

class LinhaDoc {
  const LinhaDoc({
    required this.descricao,
    required this.quantidade,
    required this.unitarioCentavos,
    required this.totalCentavos,
  });

  final String descricao;
  final double quantidade;
  final int unitarioCentavos;
  final int totalCentavos;
}

class PagamentoDoc {
  const PagamentoDoc(this.forma, this.valorCentavos, [this.situacao]);

  final String forma;
  final int valorCentavos;
  final String? situacao;
}

/// Dados de um comprovante de venda ou de um orçamento de OS.
class DocumentoComercial {
  const DocumentoComercial({
    required this.titulo,
    required this.oficina,
    this.documentoOficina,
    this.telefoneOficina,
    this.enderecoOficina,
    required this.identificador,
    required this.data,
    this.cliente,
    this.veiculo,
    this.vendedor,
    required this.linhas,
    required this.subtotalCentavos,
    required this.descontoCentavos,
    required this.totalCentavos,
    this.pagamentos = const [],
    this.observacao,
    this.validade,
    this.aviso = 'Documento sem valor fiscal.',
  });

  final String titulo;
  final String oficina;
  final String? documentoOficina;
  final String? telefoneOficina;
  final String? enderecoOficina;
  final String identificador;
  final DateTime data;
  final String? cliente;
  final String? veiculo;
  final String? vendedor;
  final List<LinhaDoc> linhas;
  final int subtotalCentavos;
  final int descontoCentavos;
  final int totalCentavos;
  final List<PagamentoDoc> pagamentos;
  final String? observacao;

  /// Último dia em que o preço do orçamento vale.
  final DateTime? validade;
  final String aviso;

  String get nomeArquivo {
    final base = '$titulo $identificador'
        .replaceAll('ç', 'c')
        .replaceAll(RegExp(r'[^A-Za-z0-9]+'), '_')
        .replaceAll(RegExp(r'_$'), '');
    return '$base.pdf';
  }

  /// Texto para enviar pelo WhatsApp (formatação *negrito* do próprio aplicativo).
  String textoWhatsapp() {
    final b = StringBuffer();
    b.writeln('*$oficina*');
    b.writeln('*$titulo* $identificador');
    b.writeln('Data: ${formatarDataHora(data)}');
    if (cliente != null) b.writeln('Cliente: $cliente');
    if (veiculo != null) b.writeln('Veículo: $veiculo');
    b.writeln();
    for (final l in linhas) {
      b.writeln(
          '- ${formatarQuantidade(l.quantidade)} x ${l.descricao}: ${formatarMoeda(l.totalCentavos)}');
    }
    b.writeln();
    if (descontoCentavos > 0) {
      b.writeln('Subtotal: ${formatarMoeda(subtotalCentavos)}');
      b.writeln('Desconto: ${formatarMoeda(descontoCentavos)}');
    }
    b.writeln('*Total: ${formatarMoeda(totalCentavos)}*');
    if (pagamentos.isNotEmpty) {
      b.writeln();
      for (final p in pagamentos) {
        final situacao = p.situacao == null ? '' : ' (${p.situacao})';
        b.writeln(
            '${rotulosForma[p.forma] ?? p.forma}: ${formatarMoeda(p.valorCentavos)}$situacao');
      }
    }
    if (observacao != null && observacao!.isNotEmpty) {
      b.writeln();
      b.writeln(observacao);
    }
    if (validade != null) {
      b.writeln();
      b.writeln('Orçamento válido até ${formatarData(validade!)}.');
    }
    b.writeln();
    b.write(aviso);
    return b.toString();
  }
}
