import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../data/consultas.dart';
import '../util/formatos.dart';
import '../util/json.dart';
import '../util/lucro.dart';
import '../util/relatorio.dart';
import 'documento_pdf.dart';

/// Tabela com a primeira linha de títulos, repetida em cada página. As colunas
/// de [valores] ficam à direita; a última linha sai em negrito se [total].
pw.Widget _tabela(List<List<String>> linhas,
    {required List<double> larguras,
    required Set<int> valores,
    bool total = false}) {
  return pw.Table(
    border: pw.TableBorder.all(color: PdfColors.grey400, width: 0.5),
    columnWidths: {
      for (final (i, l) in larguras.indexed) i: pw.FlexColumnWidth(l)
    },
    children: [
      for (final (n, linha) in linhas.indexed)
        pw.TableRow(
          repeat: n == 0,
          decoration:
              n == 0 ? const pw.BoxDecoration(color: PdfColors.grey200) : null,
          children: [
            for (final (i, texto) in linha.indexed)
              celulaPdf(texto,
                  negrito: n == 0 || (total && n == linhas.length - 1),
                  alinhamento: valores.contains(i)
                      ? pw.TextAlign.right
                      : pw.TextAlign.left),
          ],
        ),
    ],
  );
}

/// Gera o PDF (A4) do relatório: resumo, categorias, contas e lançamentos.
Future<Uint8List> gerarPdfRelatorio(
    RelatorioFinanceiro r, Json? oficina) async {
  final doc = pw.Document();
  final cab = dadosOficina(oficina);
  pw.Widget titulo(String texto) => pw.Padding(
        padding: const pw.EdgeInsets.only(top: 14, bottom: 6),
        child: pw.Text(texto,
            style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold)),
      );
  pw.Widget categorias(List<TotalCategoria> lista, int total) => _tabela([
        ['Categoria', 'Lançamentos', 'Valor'],
        for (final c in lista)
          [c.nome, '${c.quantidade}', formatarMoeda(c.centavos)],
        [
          'Total',
          '${lista.fold<int>(0, (s, c) => s + c.quantidade)}',
          formatarMoeda(total)
        ],
      ], larguras: const [5, 2, 2.5], valores: const {1, 2}, total: true);

  doc.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.all(32),
      maxPages: 1000,
      footer: (c) => pw.Align(
        alignment: pw.Alignment.centerRight,
        child: pw.Text('Página ${c.pageNumber} de ${c.pagesCount}',
            style: const pw.TextStyle(fontSize: 8)),
      ),
      build: (_) => [
        ...cabecalhoPdf(cab.nome, cab.documento, cab.telefone, cab.endereco),
        pw.Text('Relatório financeiro',
            style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold)),
        pw.Text('Período: ${r.periodo}',
            style: const pw.TextStyle(fontSize: 10)),
        pw.Text('Gerado em ${formatarDataHora(DateTime.now())}',
            style: const pw.TextStyle(fontSize: 10)),
        titulo('Resumo'),
        _tabela([
          ['Entradas', 'Saídas', 'Resultado'],
          [
            formatarMoeda(r.entradas),
            formatarMoeda(r.saidas),
            formatarMoeda(r.resultado)
          ],
        ], larguras: const [1, 1, 1], valores: const {0, 1, 2}),
        if (r.entradasPorCategoria.isNotEmpty) ...[
          titulo('Entradas por categoria'),
          categorias(r.entradasPorCategoria, r.entradas),
        ],
        if (r.saidasPorCategoria.isNotEmpty) ...[
          titulo('Saídas por categoria'),
          categorias(r.saidasPorCategoria, r.saidas),
        ],
        titulo('Por conta'),
        _tabela([
          ['Conta', 'Saldo antes', 'Entradas', 'Saídas', 'Saldo no fim'],
          for (final c in r.contas)
            [
              c.nome,
              formatarMoeda(c.saldoAnterior),
              formatarMoeda(c.entradas),
              formatarMoeda(c.saidas),
              formatarMoeda(c.saldoFinal)
            ],
        ], larguras: const [3, 2, 2, 2, 2], valores: const {1, 2, 3, 4}),
        if (r.transferido > 0)
          pw.Padding(
            padding: const pw.EdgeInsets.only(top: 4),
            child: pw.Text(
                'Inclui ${formatarMoeda(r.transferido)} transferidos entre contas, '
                'que não contam no resumo.',
                style: const pw.TextStyle(fontSize: 9)),
          ),
        titulo('Lançamentos'),
        if (r.vazio)
          pw.Text('Sem lançamentos no período.',
              style: const pw.TextStyle(fontSize: 10))
        else
          _tabela([
            ['Data', 'Descrição', 'Conta', 'Entrada', 'Saída'],
            for (final l in r.lancamentos)
              [
                formatarDataIso(l.strN('data_realizada')),
                descricaoLancamento(l),
                r.nomeConta(l),
                l.str('tipo') == 'entrada'
                    ? formatarMoeda(l.inteiro('valor_centavos'))
                    : '',
                l.str('tipo') == 'entrada'
                    ? ''
                    : formatarMoeda(l.inteiro('valor_centavos')),
              ],
          ], larguras: const [1.7, 4, 2.2, 2, 2], valores: const {3, 4}),
      ],
    ),
  );
  return doc.save();
}

/// Como o lucro é calculado. Vai na tela e no PDF.
const explicacaoLucro =
    'Lucro é o faturamento menos o custo das peças, as comissões já geradas e '
    'as taxas de cartão. Não desconta aluguel, salários e outras despesas. '
    'Conta o que foi concluído no período, mesmo que ainda não tenha sido '
    'pago, já sem as devoluções.';

const avisoSemCusto =
    'sem custo: há peça sem custo de compra registrado, e o lucro aparece '
    'maior do que é.';

/// Gera o PDF (A4 deitado) de um relatório de lucro.
Future<Uint8List> gerarPdfLucro(
    RelatorioLucro r, String periodo, Json? oficina) async {
  final doc = pw.Document();
  final cab = dadosOficina(oficina);
  List<String> valores(GrupoLucro g) => [
        for (final v in [g.faturamento, g.custo, g.comissao, g.taxa, g.lucro])
          formatarMoeda(v),
        g.margem == null ? '-' : formatarPercentual(g.margem!),
      ];
  final documentos = r.visao == VisaoLucro.documentos;
  // Num ranking, o total de todos não é a soma das linhas mostradas.
  final rotuloTotal = r.visao.limite == null ? 'Total' : 'Total de todos';
  const pequena = pw.TextStyle(fontSize: 9);
  doc.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a4.landscape,
      margin: const pw.EdgeInsets.all(32),
      maxPages: 1000,
      footer: (c) => pw.Align(
        alignment: pw.Alignment.centerRight,
        child: pw.Text('Página ${c.pageNumber} de ${c.pagesCount}',
            style: const pw.TextStyle(fontSize: 8)),
      ),
      build: (_) => [
        ...cabecalhoPdf(cab.nome, cab.documento, cab.telefone, cab.endereco),
        pw.Text(r.visao.titulo,
            style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold)),
        pw.Text(
            'Período: $periodo · em ordem de ${r.ordem.rotulo.toLowerCase()}',
            style: const pw.TextStyle(fontSize: 10)),
        pw.Text('Gerado em ${formatarDataHora(DateTime.now())}',
            style: const pw.TextStyle(fontSize: 10)),
        pw.SizedBox(height: 12),
        _tabela([
          colunasLucro(r.visao),
          for (final g in r.grupos)
            [
              if (documentos) formatarData(g.data!),
              '${g.nome}${g.semCusto ? ' *' : ''}',
              if (!documentos) contagemLucro(r.visao, g),
              ...valores(g),
            ],
          [
            if (documentos) '',
            rotuloTotal,
            if (!documentos) contagemLucro(r.visao, r.total),
            ...valores(r.total),
          ],
        ],
            larguras: documentos
                ? const [1.6, 4, 2, 2, 1.8, 1.8, 2, 1.4]
                : const [4, 1.6, 2, 2, 1.8, 1.8, 2, 1.4],
            valores: documentos
                ? const {2, 3, 4, 5, 6, 7}
                : const {1, 2, 3, 4, 5, 6, 7},
            total: true),
        pw.SizedBox(height: 8),
        if (r.fora != null)
          pw.Text(textoFora(r)!, style: pequena),
        if (r.total.semCusto) pw.Text('* $avisoSemCusto', style: pequena),
        pw.Text(explicacaoLucro, style: pequena),
      ],
    ),
  );
  return doc.save();
}

/// O que entra no total sem aparecer na lista, por não ter dono informado.
String? textoFora(RelatorioLucro r) {
  if (r.fora == null) return null;
  final falta = switch (r.visao) {
    VisaoLucro.clientes => 'cliente',
    VisaoLucro.mecanicos => 'mecânico',
    _ => 'atendente',
  };
  return 'Sem $falta informado: ${formatarMoeda(r.fora!.faturamento)} de '
      'faturamento e ${formatarMoeda(r.fora!.lucro)} de lucro, fora da lista '
      'e dentro do total.';
}
