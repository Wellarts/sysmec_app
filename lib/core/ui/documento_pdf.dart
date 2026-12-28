import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:url_launcher/url_launcher.dart';

import '../util/calculos.dart';
import '../util/documentos.dart';
import '../util/formatos.dart';
import 'campos.dart';

pw.Widget celulaPdf(String texto,
    {bool negrito = false, pw.TextAlign alinhamento = pw.TextAlign.left}) {
  return pw.Padding(
    padding: const pw.EdgeInsets.symmetric(vertical: 4, horizontal: 4),
    child: pw.Text(
      texto,
      textAlign: alinhamento,
      style: pw.TextStyle(
          fontSize: 10,
          fontWeight: negrito ? pw.FontWeight.bold : pw.FontWeight.normal),
    ),
  );
}

List<pw.Widget> cabecalhoPdf(
        String oficina, String? documento, String? telefone, String? endereco) =>
    [
      pw.Text(oficina,
          style: pw.TextStyle(fontSize: 18, fontWeight: pw.FontWeight.bold)),
      for (final linha in [documento, telefone, endereco])
        if (linha != null)
          pw.Text(linha, style: const pw.TextStyle(fontSize: 10)),
      pw.Divider(),
    ];

/// Gera o PDF (A4) de um comprovante ou orçamento.
Future<Uint8List> gerarPdf(DocumentoComercial d) async {
  final doc = pw.Document();

  doc.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.all(32),
      build: (ctx) => [
        ...cabecalhoPdf(d.oficina, d.documentoOficina, d.telefoneOficina,
            d.enderecoOficina),
        pw.Text('${d.titulo} ${d.identificador}',
            style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold)),
        pw.Text('Data: ${formatarDataHora(d.data)}',
            style: const pw.TextStyle(fontSize: 10)),
        if (d.cliente != null)
          pw.Text('Cliente: ${d.cliente}',
              style: const pw.TextStyle(fontSize: 10)),
        if (d.veiculo != null)
          pw.Text('Veículo: ${d.veiculo}',
              style: const pw.TextStyle(fontSize: 10)),
        if (d.vendedor != null)
          pw.Text('Atendente: ${d.vendedor}',
              style: const pw.TextStyle(fontSize: 10)),
        pw.SizedBox(height: 12),
        pw.Table(
          border: pw.TableBorder.all(color: PdfColors.grey400, width: 0.5),
          columnWidths: {
            0: const pw.FlexColumnWidth(5),
            1: const pw.FlexColumnWidth(1.4),
            2: const pw.FlexColumnWidth(2),
            3: const pw.FlexColumnWidth(2),
          },
          children: [
            pw.TableRow(
              decoration: const pw.BoxDecoration(color: PdfColors.grey200),
              children: [
                celulaPdf('Descrição', negrito: true),
                celulaPdf('Qtd', negrito: true, alinhamento: pw.TextAlign.right),
                celulaPdf('Unitário',
                    negrito: true, alinhamento: pw.TextAlign.right),
                celulaPdf('Total', negrito: true, alinhamento: pw.TextAlign.right),
              ],
            ),
            for (final l in d.linhas)
              pw.TableRow(
                children: [
                  celulaPdf(l.descricao),
                  celulaPdf(formatarQuantidade(l.quantidade),
                      alinhamento: pw.TextAlign.right),
                  celulaPdf(formatarMoeda(l.unitarioCentavos),
                      alinhamento: pw.TextAlign.right),
                  celulaPdf(formatarMoeda(l.totalCentavos),
                      alinhamento: pw.TextAlign.right),
                ],
              ),
          ],
        ),
        pw.SizedBox(height: 8),
        if (d.descontoCentavos > 0) ...[
          pw.Align(
            alignment: pw.Alignment.centerRight,
            child: pw.Text('Subtotal: ${formatarMoeda(d.subtotalCentavos)}',
                style: const pw.TextStyle(fontSize: 10)),
          ),
          pw.Align(
            alignment: pw.Alignment.centerRight,
            child: pw.Text('Desconto: ${formatarMoeda(d.descontoCentavos)}',
                style: const pw.TextStyle(fontSize: 10)),
          ),
        ],
        pw.Align(
          alignment: pw.Alignment.centerRight,
          child: pw.Text('Total: ${formatarMoeda(d.totalCentavos)}',
              style:
                  pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold)),
        ),
        if (d.pagamentos.isNotEmpty) ...[
          pw.SizedBox(height: 10),
          pw.Text('Pagamento',
              style:
                  pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold)),
          for (final p in d.pagamentos)
            pw.Text(
              '${rotulosForma[p.forma] ?? p.forma}: ${formatarMoeda(p.valorCentavos)}'
              '${p.situacao == null ? '' : ' (${p.situacao})'}',
              style: const pw.TextStyle(fontSize: 10),
            ),
        ],
        if (d.observacao != null && d.observacao!.isNotEmpty) ...[
          pw.SizedBox(height: 10),
          pw.Text(d.observacao!, style: const pw.TextStyle(fontSize: 10)),
        ],
        if (d.validade != null) ...[
          pw.SizedBox(height: 10),
          pw.Text('Orçamento válido até ${formatarData(d.validade!)}.',
              style:
                  pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold)),
        ],
        pw.SizedBox(height: 16),
        pw.Text(d.aviso,
            style: pw.TextStyle(fontSize: 9, fontStyle: pw.FontStyle.italic)),
      ],
    ),
  );
  return doc.save();
}

/// Gera o PDF (A4) do recibo de comissões, com espaço para a assinatura.
Future<Uint8List> gerarPdfRecibo(ReciboComissao r) async {
  final doc = pw.Document();
  const direita = pw.TextAlign.right;
  doc.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.all(32),
      build: (_) => [
        ...cabecalhoPdf(r.oficina, r.documentoOficina, r.telefoneOficina,
            r.enderecoOficina),
        pw.Text('Recibo de comissão',
            style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold)),
        for (final linha in [
          'Beneficiário: ${r.beneficiario}',
          'Período: ${r.inicio} a ${r.fim}',
          'Pago em: ${r.pagoEm}',
        ])
          pw.Text(linha, style: const pw.TextStyle(fontSize: 10)),
        pw.SizedBox(height: 12),
        pw.Table(
          border: pw.TableBorder.all(color: PdfColors.grey400, width: 0.5),
          columnWidths: {
            0: const pw.FlexColumnWidth(3),
            1: const pw.FlexColumnWidth(1.6),
            2: const pw.FlexColumnWidth(3.4),
            3: const pw.FlexColumnWidth(2),
          },
          children: [
            pw.TableRow(
              repeat: true,
              decoration: const pw.BoxDecoration(color: PdfColors.grey200),
              children: [
                celulaPdf('Origem', negrito: true),
                celulaPdf('Data', negrito: true),
                celulaPdf('Cálculo', negrito: true),
                celulaPdf('Comissão', negrito: true, alinhamento: direita),
              ],
            ),
            for (final i in r.itens)
              pw.TableRow(
                children: [
                  celulaPdf(i.descricao),
                  celulaPdf(i.data),
                  celulaPdf(i.calculo),
                  celulaPdf(formatarMoeda(i.valorCentavos),
                      alinhamento: direita),
                ],
              ),
          ],
        ),
        pw.SizedBox(height: 8),
        pw.Align(
          alignment: pw.Alignment.centerRight,
          child: pw.Text('Total: ${formatarMoeda(r.totalCentavos)}',
              style:
                  pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold)),
        ),
        pw.SizedBox(height: 16),
        pw.Text(
            'Recebi de ${r.oficina} o valor de ${formatarMoeda(r.totalCentavos)}, '
            'referente às comissões acima.',
            style: const pw.TextStyle(fontSize: 10)),
        pw.SizedBox(height: 48),
        pw.Container(width: 240, height: 0.5, color: PdfColors.black),
        pw.SizedBox(height: 4),
        pw.Text(r.beneficiario, style: const pw.TextStyle(fontSize: 10)),
      ],
    ),
  );
  return doc.save();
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
class BotoesDocumento extends StatelessWidget {
  const BotoesDocumento(
      {super.key, required this.documento, this.telefoneCliente});

  final DocumentoComercial documento;
  final String? telefoneCliente;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        FilledButton.tonalIcon(
          onPressed: () => imprimirPdf(
              context, documento.nomeArquivo, () => gerarPdf(documento)),
          icon: const Icon(Icons.print_outlined),
          label: const Text('Imprimir'),
        ),
        FilledButton.tonalIcon(
          onPressed: () => compartilharPdf(
              context, documento.nomeArquivo, () => gerarPdf(documento)),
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
