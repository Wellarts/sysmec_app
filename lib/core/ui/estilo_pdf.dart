import 'package:flutter/services.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

/// Aparência comum dos PDFs: letra, cores, cabeçalho, rodapé e tabelas.

const corPdf = PdfColor.fromInt(0xFF1E64B4);
const _corClara = PdfColor.fromInt(0xFFEEF4FB);
const _zebra = PdfColor.fromInt(0xFFF6F7F9);
const _linha = PdfColor.fromInt(0xFFDDE1E7);
const _texto = PdfColor.fromInt(0xFF111827);
const _apoio = PdfColor.fromInt(0xFF5B6472);

const estiloApoioPdf = pw.TextStyle(fontSize: 9, color: _apoio);

/// Oficina, no alto da primeira página.
typedef OficinaPdf = ({
  String nome,
  String? documento,
  String? telefone,
  String? endereco
});

Future<pw.ThemeData>? _tema;

/// A letra do app: a padrão do PDF não tem todos os sinais usados nos textos.
Future<pw.ThemeData> _carregarTema() async {
  final tema = pw.ThemeData.withFont(
    base: pw.Font.ttf(await rootBundle.load('assets/fonts/Inter-Regular.ttf')),
    bold: pw.Font.ttf(await rootBundle.load('assets/fonts/Inter-SemiBold.ttf')),
  );
  return tema.copyWith(
      defaultTextStyle: tema.defaultTextStyle
          .copyWith(fontSize: 10, lineSpacing: 1.5, color: _texto));
}

/// Monta um PDF A4 com o cabeçalho da oficina, [titulo] à direita com os
/// [detalhes] embaixo, e rodapé com [nota] e o número da página.
Future<Uint8List> montarPdf({
  required OficinaPdf oficina,
  required String titulo,
  String? identificador,
  List<String> detalhes = const [],
  Uint8List? logo,
  String? nota,
  bool deitado = false,
  required List<pw.Widget> corpo,
}) async {
  final doc = pw.Document(
      theme: await (_tema ??= _carregarTema()),
      title: [titulo, if (identificador != null) identificador].join(' '),
      author: oficina.nome,
      creator: 'SysMec');
  final imagem = logo == null ? null : pw.MemoryImage(logo);
  doc.addPage(
    pw.MultiPage(
      pageFormat:
          deitado ? PdfPageFormat.a4.landscape : PdfPageFormat.a4,
      margin: const pw.EdgeInsets.fromLTRB(36, 32, 36, 28),
      maxPages: 1000,
      header: (c) => c.pageNumber == 1
          ? _cabecalho(oficina, titulo, identificador, detalhes, imagem)
          : _continuacao(oficina.nome,
              [titulo, if (identificador != null) identificador].join(' ')),
      footer: (c) => _rodape(c, nota),
      build: (_) => corpo,
    ),
  );
  return doc.save();
}

pw.Widget _cabecalho(OficinaPdf oficina, String titulo, String? identificador,
    List<String> detalhes, pw.ImageProvider? logo) {
  final contato = [
    if (oficina.documento != null) oficina.documento!,
    if (oficina.telefone != null) oficina.telefone!,
  ].join('  ·  ');
  return pw.Container(
    margin: const pw.EdgeInsets.only(bottom: 16),
    padding: const pw.EdgeInsets.only(bottom: 14),
    decoration: const pw.BoxDecoration(
        border: pw.Border(bottom: pw.BorderSide(color: corPdf, width: 2))),
    child: pw.Row(
      crossAxisAlignment: pw.CrossAxisAlignment.center,
      children: [
        if (logo != null) ...[
          pw.ConstrainedBox(
            constraints: const pw.BoxConstraints(maxWidth: 120, maxHeight: 64),
            child: pw.Image(logo, fit: pw.BoxFit.contain),
          ),
          pw.SizedBox(width: 14),
        ],
        pw.Expanded(
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Text(oficina.nome,
                  style: pw.TextStyle(
                      fontSize: 16, fontWeight: pw.FontWeight.bold)),
              pw.SizedBox(height: 3),
              if (contato.isNotEmpty) pw.Text(contato, style: estiloApoioPdf),
              if (oficina.endereco != null)
                pw.Text(oficina.endereco!, style: estiloApoioPdf),
            ],
          ),
        ),
        pw.SizedBox(width: 16),
        pw.ConstrainedBox(
          constraints: const pw.BoxConstraints(maxWidth: 190),
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.end,
            children: [
              pw.Text(titulo,
                  textAlign: pw.TextAlign.right,
                  style: pw.TextStyle(
                      fontSize: identificador == null ? 14 : 11,
                      color: corPdf,
                      fontWeight: pw.FontWeight.bold)),
              if (identificador != null)
                pw.Text(identificador,
                    style: pw.TextStyle(
                        fontSize: 18, fontWeight: pw.FontWeight.bold)),
              pw.SizedBox(height: 3),
              for (final d in detalhes)
                pw.Text(d,
                    textAlign: pw.TextAlign.right, style: estiloApoioPdf),
            ],
          ),
        ),
      ],
    ),
  );
}

/// Da segunda página em diante, só o bastante para saber de que documento é.
pw.Widget _continuacao(String oficina, String titulo) => pw.Container(
      margin: const pw.EdgeInsets.only(bottom: 12),
      padding: const pw.EdgeInsets.only(bottom: 6),
      decoration: const pw.BoxDecoration(
          border: pw.Border(bottom: pw.BorderSide(color: corPdf))),
      child: pw.Row(children: [
        pw.Expanded(child: pw.Text(oficina, style: estiloApoioPdf)),
        pw.SizedBox(width: 12),
        pw.Text(titulo, style: estiloApoioPdf),
      ]),
    );

pw.Widget _rodape(pw.Context c, String? nota) => pw.Container(
      margin: const pw.EdgeInsets.only(top: 12),
      padding: const pw.EdgeInsets.only(top: 6),
      decoration: const pw.BoxDecoration(
          border: pw.Border(top: pw.BorderSide(color: _linha, width: 0.5))),
      child: pw.Row(children: [
        pw.Expanded(
            child: pw.Text(nota ?? '',
                style: const pw.TextStyle(fontSize: 8, color: _apoio))),
        pw.Text('Página ${c.pageNumber} de ${c.pagesCount}',
            style: const pw.TextStyle(fontSize: 8, color: _apoio)),
      ]),
    );

pw.Widget tituloPdf(String texto) => pw.Padding(
      padding: const pw.EdgeInsets.only(top: 16, bottom: 6),
      child: pw.Text(texto,
          style: pw.TextStyle(
              fontSize: 12, color: corPdf, fontWeight: pw.FontWeight.bold)),
    );

/// Quadro com rótulos pequenos e valores lado a lado. Sem [campos], não aparece.
pw.Widget quadroPdf(List<(String, String)> campos, {bool destaque = false}) {
  if (campos.isEmpty) return pw.SizedBox();
  return pw.Container(
    padding: const pw.EdgeInsets.symmetric(horizontal: 12, vertical: 9),
    decoration: const pw.BoxDecoration(
        color: _corClara,
        borderRadius: pw.BorderRadius.all(pw.Radius.circular(5))),
    child: pw.Row(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        for (final (i, (rotulo, valor)) in campos.indexed) ...[
          if (i > 0) pw.SizedBox(width: 14),
          pw.Expanded(
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Text(rotulo,
                    style: const pw.TextStyle(fontSize: 8, color: _apoio)),
                pw.SizedBox(height: 2),
                pw.Text(valor,
                    style: pw.TextStyle(
                        fontSize: destaque ? 14 : 10,
                        fontWeight: pw.FontWeight.bold)),
              ],
            ),
          ),
        ],
      ],
    ),
  );
}

/// Tabela com a primeira linha de títulos, repetida em cada página. As colunas
/// de [valores] ficam à direita; a última linha sai em destaque se [total].
pw.Widget tabelaPdf(List<List<String>> linhas,
    {required List<double> larguras,
    required Set<int> valores,
    bool total = false}) {
  final ultima = linhas.length - 1;
  return pw.Table(
    columnWidths: {
      for (final (i, l) in larguras.indexed) i: pw.FlexColumnWidth(l)
    },
    defaultVerticalAlignment: pw.TableCellVerticalAlignment.middle,
    children: [
      for (final (n, linha) in linhas.indexed)
        pw.TableRow(
          repeat: n == 0,
          decoration: pw.BoxDecoration(
            color: n == 0
                ? corPdf
                : total && n == ultima
                    ? _corClara
                    : n.isEven
                        ? _zebra
                        : null,
            border: n == 0
                ? null
                : const pw.Border(
                    bottom: pw.BorderSide(color: _linha, width: 0.5)),
          ),
          children: [
            for (final (i, texto) in linha.indexed)
              pw.Padding(
                padding:
                    const pw.EdgeInsets.symmetric(vertical: 5, horizontal: 6),
                child: pw.Text(
                  texto,
                  textAlign: valores.contains(i)
                      ? pw.TextAlign.right
                      : pw.TextAlign.left,
                  style: pw.TextStyle(
                      fontSize: 9,
                      color: n == 0 ? PdfColors.white : _texto,
                      fontWeight: n == 0 || (total && n == ultima)
                          ? pw.FontWeight.bold
                          : pw.FontWeight.normal),
                ),
              ),
          ],
        ),
    ],
  );
}

/// Faixa com o valor total, a maior informação do documento.
pw.Widget totalPdf(String valor) => pw.Container(
      padding: const pw.EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: const pw.BoxDecoration(
          color: corPdf,
          borderRadius: pw.BorderRadius.all(pw.Radius.circular(5))),
      child: linhaValorPdf('Total', valor,
          estilo: pw.TextStyle(
              fontSize: 14,
              color: PdfColors.white,
              fontWeight: pw.FontWeight.bold)),
    );

/// Rótulo à esquerda e valor à direita.
pw.Widget linhaValorPdf(String rotulo, String valor, {pw.TextStyle? estilo}) =>
    pw.Row(children: [
      pw.Expanded(child: pw.Text(rotulo, style: estilo)),
      pw.SizedBox(width: 10),
      pw.Text(valor, style: estilo),
    ]);
