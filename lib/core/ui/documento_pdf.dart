import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:url_launcher/url_launcher.dart';

import '../util/calculos.dart';
import '../util/documentos.dart';
import '../util/formatos.dart';
import 'campos.dart';

/// Gera o PDF (A4) de um comprovante ou orçamento.
Future<Uint8List> gerarPdf(DocumentoComercial d) async {
  final doc = pw.Document();

  pw.Widget celula(String texto,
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

  doc.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.all(32),
      build: (ctx) => [
        pw.Text(d.oficina,
            style: pw.TextStyle(fontSize: 18, fontWeight: pw.FontWeight.bold)),
        if (d.documentoOficina != null)
          pw.Text(d.documentoOficina!, style: const pw.TextStyle(fontSize: 10)),
        if (d.telefoneOficina != null)
          pw.Text(d.telefoneOficina!, style: const pw.TextStyle(fontSize: 10)),
        if (d.enderecoOficina != null)
          pw.Text(d.enderecoOficina!, style: const pw.TextStyle(fontSize: 10)),
        pw.Divider(),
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
                celula('Descrição', negrito: true),
                celula('Qtd', negrito: true, alinhamento: pw.TextAlign.right),
                celula('Unitário',
                    negrito: true, alinhamento: pw.TextAlign.right),
                celula('Total', negrito: true, alinhamento: pw.TextAlign.right),
              ],
            ),
            for (final l in d.linhas)
              pw.TableRow(
                children: [
                  celula(l.descricao),
                  celula(formatarQuantidade(l.quantidade),
                      alinhamento: pw.TextAlign.right),
                  celula(formatarMoeda(l.unitarioCentavos),
                      alinhamento: pw.TextAlign.right),
                  celula(formatarMoeda(l.totalCentavos),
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
          onPressed: () async {
            try {
              await Printing.layoutPdf(
                name: documento.nomeArquivo,
                onLayout: (_) => gerarPdf(documento),
              );
            } catch (_) {
              if (context.mounted)
                avisar(context, 'Não foi possível imprimir. Confira a impressora e tente de novo.');
            }
          },
          icon: const Icon(Icons.print_outlined),
          label: const Text('Imprimir'),
        ),
        FilledButton.tonalIcon(
          onPressed: () async {
            try {
              await Printing.sharePdf(
                bytes: await gerarPdf(documento),
                filename: documento.nomeArquivo,
              );
            } catch (_) {
              if (context.mounted)
                avisar(context, 'Não foi possível gerar ou compartilhar o PDF. Tente de novo.');
            }
          },
          icon: const Icon(Icons.picture_as_pdf_outlined),
          label: const Text('PDF'),
        ),
        FilledButton.icon(
          onPressed: () async {
            final ok = await abrirWhatsapp(
                telefone: telefoneCliente, texto: documento.textoWhatsapp());
            if (!ok && context.mounted)
              avisar(context, 'Não foi possível abrir o WhatsApp.');
          },
          icon: const Icon(Icons.send),
          label: const Text('WhatsApp'),
        ),
      ],
    );
  }
}
