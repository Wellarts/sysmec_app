import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:url_launcher/url_launcher.dart';

import '../data/fotos.dart';
import '../util/calculos.dart';
import '../util/documentos.dart';
import '../util/formatos.dart';
import 'campos.dart';
import 'estilo_pdf.dart';

/// Gera o PDF (A4) de um comprovante ou orçamento.
Future<Uint8List> gerarPdf(DocumentoComercial d, {Uint8List? logo}) {
  return montarPdf(
    oficina: (
      nome: d.oficina,
      documento: d.documentoOficina,
      telefone: d.telefoneOficina,
      endereco: d.enderecoOficina
    ),
    logo: logo,
    titulo: d.titulo,
    identificador: d.identificador,
    detalhes: [
      formatarDataHora(d.data),
      if (d.validade != null) 'Válido até ${formatarData(d.validade!)}',
    ],
    nota: d.aviso,
    corpo: [
      quadroPdf([
        if (d.cliente != null) ('Cliente', d.cliente!),
        if (d.veiculo != null) ('Veículo', d.veiculo!),
        if (d.vendedor != null) ('Atendente', d.vendedor!),
      ]),
      pw.SizedBox(height: 14),
      tabelaPdf([
        ['Descrição', 'Qtd', 'Unitário', 'Total'],
        for (final l in d.linhas)
          [
            l.descricao,
            formatarQuantidade(l.quantidade),
            formatarMoeda(l.unitarioCentavos),
            formatarMoeda(l.totalCentavos),
          ],
      ], larguras: const [5, 1.2, 2, 2], valores: const {1, 2, 3}),
      pw.SizedBox(height: 14),
      pw.Row(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Expanded(
            child: d.pagamentos.isEmpty
                ? pw.SizedBox()
                : pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      pw.Text('Pagamento',
                          style: pw.TextStyle(
                              color: corPdf, fontWeight: pw.FontWeight.bold)),
                      pw.SizedBox(height: 4),
                      for (final p in d.pagamentos)
                        pw.Padding(
                          padding: const pw.EdgeInsets.only(bottom: 3),
                          child: linhaValorPdf(
                              '${rotulosForma[p.forma] ?? p.forma}'
                              '${p.situacao == null ? '' : ' (${p.situacao})'}',
                              formatarMoeda(p.valorCentavos)),
                        ),
                    ],
                  ),
          ),
          pw.SizedBox(width: 40),
          pw.SizedBox(
            width: 230,
            child: pw.Column(children: [
              if (d.descontoCentavos > 0)
                pw.Padding(
                  padding: const pw.EdgeInsets.fromLTRB(12, 0, 12, 8),
                  child: pw.Column(children: [
                    linhaValorPdf(
                        'Subtotal', formatarMoeda(d.subtotalCentavos)),
                    pw.SizedBox(height: 4),
                    linhaValorPdf(
                        'Desconto', formatarMoeda(-d.descontoCentavos)),
                  ]),
                ),
              totalPdf(formatarMoeda(d.totalCentavos)),
            ]),
          ),
        ],
      ),
      if (d.observacao != null && d.observacao!.isNotEmpty) ...[
        tituloPdf('Observações'),
        pw.Text(d.observacao!),
      ],
      if (d.laudo != null && d.laudo!.isNotEmpty) ...[
        tituloPdf('Laudo'),
        // Um laudo longo continua na página seguinte.
        pw.Text(d.laudo!, overflow: pw.TextOverflow.span),
      ],
      if (d.validade != null) ...[
        pw.SizedBox(height: 14),
        pw.Text('Orçamento válido até ${formatarData(d.validade!)}.',
            style: pw.TextStyle(fontWeight: pw.FontWeight.bold)),
      ],
    ],
  );
}

/// Gera o PDF (A4) do recibo de comissões, com espaço para a assinatura.
Future<Uint8List> gerarPdfRecibo(ReciboComissao r, {Uint8List? logo}) {
  return montarPdf(
    oficina: (
      nome: r.oficina,
      documento: r.documentoOficina,
      telefone: r.telefoneOficina,
      endereco: r.enderecoOficina
    ),
    logo: logo,
    titulo: 'Recibo de comissão',
    corpo: [
      quadroPdf([
        ('Beneficiário', r.beneficiario),
        ('Período', '${r.inicio} a ${r.fim}'),
        ('Pago em', r.pagoEm),
      ]),
      pw.SizedBox(height: 14),
      tabelaPdf([
        ['Origem', 'Data', 'Cálculo', 'Comissão'],
        for (final i in r.itens)
          [i.descricao, i.data, i.calculo, formatarMoeda(i.valorCentavos)],
      ], larguras: const [3, 1.6, 3.4, 2], valores: const {3}),
      pw.SizedBox(height: 14),
      pw.Align(
        alignment: pw.Alignment.centerRight,
        child: pw.SizedBox(
            width: 230, child: totalPdf(formatarMoeda(r.totalCentavos))),
      ),
      pw.SizedBox(height: 20),
      pw.Text('Recebi de ${r.oficina} o valor de '
          '${formatarMoeda(r.totalCentavos)}, referente às comissões acima.'),
      pw.SizedBox(height: 48),
      pw.Container(width: 240, height: 0.5, color: PdfColors.black),
      pw.SizedBox(height: 4),
      pw.Text(r.beneficiario),
    ],
  );
}

/// Abre a impressão do PDF; avisa se não der.
Future<void> imprimirPdf(BuildContext context, String nome,
    Future<Uint8List> Function() gerar) async {
  try {
    await Printing.layoutPdf(name: nome, onLayout: (_) => gerar());
  } catch (_) {
    if (context.mounted) {
      avisar(context,
          'Não foi possível imprimir. Confira a impressora e tente de novo.');
    }
  }
}

/// Compartilha ou salva o PDF; avisa se não der.
Future<void> compartilharPdf(BuildContext context, String nome,
    Future<Uint8List> Function() gerar) async {
  try {
    await Printing.sharePdf(bytes: await gerar(), filename: nome);
  } catch (_) {
    if (context.mounted) {
      avisar(context,
          'Não foi possível gerar ou compartilhar o PDF. Tente de novo.');
    }
  }
}

/// Abre o WhatsApp com a mensagem pronta. Sem telefone, o usuário escolhe o contato.
Future<bool> abrirWhatsapp({String? telefone, required String texto}) {
  var numero = (telefone ?? '').replaceAll(RegExp(r'\D'), '');
  if (numero.length == 10 || numero.length == 11) numero = '55$numero';
  final base = numero.isEmpty ? 'https://wa.me/' : 'https://wa.me/$numero';
  return launchUrl(
    Uri.parse('$base?text=${Uri.encodeComponent(texto)}'),
    mode: LaunchMode.externalApplication,
  );
}

/// Botões padrão de um documento: imprimir, compartilhar o PDF e enviar por WhatsApp.
class BotoesDocumento extends ConsumerWidget {
  const BotoesDocumento(
      {super.key, required this.documento, this.telefoneCliente});

  final DocumentoComercial documento;
  final String? telefoneCliente;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    Future<Uint8List> pdf() async => gerarPdf(documento,
        logo: await carregarLogo(ref, documento.logoOficina));
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        FilledButton.tonalIcon(
          onPressed: () => imprimirPdf(context, documento.nomeArquivo, pdf),
          icon: const Icon(Icons.print_outlined),
          label: const Text('Imprimir'),
        ),
        FilledButton.tonalIcon(
          onPressed: () => compartilharPdf(context, documento.nomeArquivo, pdf),
          icon: const Icon(Icons.picture_as_pdf_outlined),
          label: const Text('PDF'),
        ),
        FilledButton.icon(
          onPressed: () async {
            final ok = await abrirWhatsapp(
                telefone: telefoneCliente, texto: documento.textoWhatsapp());
            if (!ok && context.mounted) {
              avisar(context, 'Não foi possível abrir o WhatsApp.');
            }
          },
          icon: const Icon(Icons.send),
          label: const Text('WhatsApp'),
        ),
      ],
    );
  }
}
