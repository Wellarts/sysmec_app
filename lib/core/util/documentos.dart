import 'calculos.dart';
import 'formatos.dart';

String _nomePdf(String texto) {
  final base = texto
      .replaceAll('ç', 'c')
      .replaceAll(RegExp(r'[^A-Za-z0-9]+'), '_')
      .replaceAll(RegExp(r'_$'), '');
  return '$base.pdf';
}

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
    this.logoOficina,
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
    this.laudo,
    this.validade,
    this.aviso = 'Documento sem valor fiscal.',
  });

  final String titulo;
  final String oficina;
  final String? documentoOficina;
  final String? telefoneOficina;
  final String? enderecoOficina;

  /// Caminho da logo no espaço de fotos.
  final String? logoOficina;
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

  /// Laudo do mecânico. Sai só no PDF.
  final String? laudo;

  /// Último dia em que o preço do orçamento vale.
  final DateTime? validade;
  final String aviso;

  String get nomeArquivo => _nomePdf('$titulo $identificador');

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

class ItemRecibo {
  const ItemRecibo({
    required this.descricao,
    required this.data,
    required this.calculo,
    required this.valorCentavos,
  });

  final String descricao;
  final String data;

  /// Como se chegou ao valor, ex.: "10% de R$ 200,00".
  final String calculo;
  final int valorCentavos;
}

/// Recibo do pagamento de comissões de um período fechado.
class ReciboComissao {
  const ReciboComissao({
    required this.oficina,
    this.documentoOficina,
    this.telefoneOficina,
    this.enderecoOficina,
    this.logoOficina,
    required this.beneficiario,
    required this.inicio,
    required this.fim,
    required this.pagoEm,
    required this.itens,
    required this.totalCentavos,
  });

  final String oficina;
  final String? documentoOficina;
  final String? telefoneOficina;
  final String? enderecoOficina;

  /// Caminho da logo no espaço de fotos.
  final String? logoOficina;
  final String beneficiario;
  final String inicio;
  final String fim;
  final String pagoEm;
  final List<ItemRecibo> itens;
  final int totalCentavos;

  /// Falso enquanto as comissões do fechamento não terminaram de sincronizar.
  bool get completo =>
      itens.isNotEmpty &&
      itens.fold<int>(0, (s, i) => s + i.valorCentavos) == totalCentavos;

  String get nomeArquivo => _nomePdf('Recibo de comissao $inicio a $fim');
}
