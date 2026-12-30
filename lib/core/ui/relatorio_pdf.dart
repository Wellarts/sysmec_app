import 'dart:typed_data';

import 'package:pdf/widgets.dart' as pw;

import '../data/consultas.dart';
import '../util/formatos.dart';
import '../util/json.dart';
import '../util/lucro.dart';
import '../util/relatorio.dart';
import 'estilo_pdf.dart';

/// Gera o PDF (A4) do relatório: resumo, categorias, contas e lançamentos.
Future<Uint8List> gerarPdfRelatorio(
    RelatorioFinanceiro r, Json? oficina,
    {Uint8List? logo}) {
  final cab = dadosOficina(oficina);
  pw.Widget categorias(List<TotalCategoria> lista, int total) => tabelaPdf([
        ['Categoria', 'Lançamentos', 'Valor'],
        for (final c in lista)
          [c.nome, '${c.quantidade}', formatarMoeda(c.centavos)],
        [
          'Total',
          '${lista.fold<int>(0, (s, c) => s + c.quantidade)}',
          formatarMoeda(total)
        ],
      ], larguras: const [5, 2, 2.5], valores: const {1, 2}, total: true);

  return montarPdf(
    oficina: (
      nome: cab.nome,
      documento: cab.documento,
      telefone: cab.telefone,
      endereco: cab.endereco
    ),
    logo: logo,
    titulo: 'Relatório financeiro',
    detalhes: [
      'Período: ${r.periodo}',
      'Gerado em ${formatarDataHora(DateTime.now())}',
    ],
    corpo: [
        quadroPdf([
          ('Entradas', formatarMoeda(r.entradas)),
          ('Saídas', formatarMoeda(r.saidas)),
          ('Resultado', formatarMoeda(r.resultado)),
        ], destaque: true),
        if (r.entradasPorCategoria.isNotEmpty) ...[
          tituloPdf('Entradas por categoria'),
          categorias(r.entradasPorCategoria, r.entradas),
        ],
        if (r.saidasPorCategoria.isNotEmpty) ...[
          tituloPdf('Saídas por categoria'),
          categorias(r.saidasPorCategoria, r.saidas),
        ],
        tituloPdf('Por conta'),
        tabelaPdf([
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
                style: estiloApoioPdf),
          ),
        tituloPdf('Lançamentos'),
        if (r.vazio)
          pw.Text('Sem lançamentos no período.')
        else
          tabelaPdf([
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
  );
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
    RelatorioLucro r, String periodo, Json? oficina,
    {Uint8List? logo}) {
  final cab = dadosOficina(oficina);
  List<String> valores(GrupoLucro g) => [
        for (final v in [g.faturamento, g.custo, g.comissao, g.taxa, g.lucro])
          formatarMoeda(v),
        g.margem == null ? '-' : formatarPercentual(g.margem!),
      ];
  final documentos = r.visao == VisaoLucro.documentos;
  // Num ranking, o total de todos não é a soma das linhas mostradas.
  final rotuloTotal = r.visao.limite == null ? 'Total' : 'Total de todos';
  return montarPdf(
    oficina: (
      nome: cab.nome,
      documento: cab.documento,
      telefone: cab.telefone,
      endereco: cab.endereco
    ),
    logo: logo,
    deitado: true,
    titulo: r.visao.titulo,
    detalhes: [
      'Período: $periodo',
      'Em ordem de ${r.ordem.rotulo.toLowerCase()}',
      'Gerado em ${formatarDataHora(DateTime.now())}',
    ],
    corpo: [
        tabelaPdf([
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
          pw.Text(textoFora(r)!, style: estiloApoioPdf),
        if (r.total.semCusto) pw.Text('* $avisoSemCusto', style: estiloApoioPdf),
        pw.Text(explicacaoLucro, style: estiloApoioPdf),
    ],
  );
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
