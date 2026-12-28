import 'dart:convert';

import '../data/contas.dart';
import 'calculos.dart';
import 'formatos.dart';
import 'json.dart';
import 'lucro.dart';

/// Movimento de uma conta no período, com as transferências, como no extrato.
class ContaRelatorio {
  ContaRelatorio(this.nome);

  final String nome;

  /// Quanto havia antes do período, já com o saldo inicial da conta.
  int saldoAnterior = 0;
  int entradas = 0;
  int saidas = 0;

  int get saldoFinal => saldoAnterior + entradas - saidas;
}

class TotalCategoria {
  TotalCategoria(this.nome);

  final String nome;
  int centavos = 0;
  int quantidade = 0;
}

/// Relatório financeiro de um período, feito dos mesmos lançamentos do extrato
/// (Caixa, Fluxo de caixa): por isso os totais são sempre iguais aos de lá.
class RelatorioFinanceiro {
  RelatorioFinanceiro._(this.inicio, this.fim);

  final DateTime inicio;
  final DateTime fim;

  /// Sem as transferências: na soma das contas, elas se anulam.
  int entradas = 0;
  int saidas = 0;

  /// Quanto só mudou de uma conta para outra.
  int transferido = 0;

  /// Da maior para a menor.
  List<TotalCategoria> entradasPorCategoria = const [];
  List<TotalCategoria> saidasPorCategoria = const [];
  List<ContaRelatorio> contas = const [];

  /// Movimentos do período, do mais antigo ao mais novo, com transferências.
  final List<Json> lancamentos = [];
  Map<String, String> _nomesContas = const {};

  int get resultado => entradas - saidas;
  bool get vazio => lancamentos.isEmpty;

  String get periodo => periodoPorExtenso(inicio, fim);

  String nomeConta(Json l) => _nomesContas[l.str('conta_id')] ?? 'Conta';

  String nomeArquivo(String extensao) =>
      nomeArquivoPeriodo('Relatorio', inicio, fim, extensao);
}

String nomeArquivoPeriodo(
    String base, DateTime inicio, DateTime fim, String extensao) {
  final de = dataSql(inicio), ate = dataSql(fim);
  return '${base}_${de == ate ? de : '${de}_a_$ate'}.$extensao';
}

String periodoPorExtenso(DateTime inicio, DateTime fim) => inicio == fim
    ? formatarData(inicio)
    : '${formatarData(inicio)} a ${formatarData(fim)}';

String _nomeCategoria(Json l) =>
    rotuloCategoria(l.strN('categoria') ?? 'Sem categoria');

RelatorioFinanceiro montarRelatorio({
  required DateTime inicio,
  required DateTime fim,
  required List<Json> lancamentos,
  required List<Json> contas,
}) {
  final r = RelatorioFinanceiro._(inicio, fim);
  final de = dataSql(inicio), ate = dataSql(fim);
  final porConta = {
    for (final c in contasOrdenadas(contas))
      c.str('id'): ContaRelatorio(c.str('nome'))
  };
  r._nomesContas = {for (final e in porConta.entries) e.key: e.value.nome};
  final entradas = <String, TotalCategoria>{};
  final saidas = <String, TotalCategoria>{};

  for (final l in lancamentos) {
    final dia = l.strN('data_realizada');
    if (dia == null || dia.compareTo(ate) > 0) continue;
    final conta = porConta.putIfAbsent(
        l.str('conta_id'), () => ContaRelatorio('Conta'));
    final valor = l.inteiro('valor_centavos');
    final entrou = l.str('tipo') == 'entrada';

    // O saldo inicial não é movimento, mesmo com data dentro do período.
    if (l.str('origem') == origemSaldoInicial || dia.compareTo(de) < 0) {
      conta.saldoAnterior += entrou ? valor : -valor;
      continue;
    }
    r.lancamentos.add(l);
    if (entrou) {
      conta.entradas += valor;
    } else {
      conta.saidas += valor;
    }
    if (ehTransferencia(l)) {
      if (!entrou) r.transferido += valor;
      continue;
    }
    if (entrou) {
      r.entradas += valor;
    } else {
      r.saidas += valor;
    }
    final nome = _nomeCategoria(l);
    (entrou ? entradas : saidas).putIfAbsent(nome, () => TotalCategoria(nome))
      ..centavos += valor
      ..quantidade += 1;
  }

  List<TotalCategoria> maiores(Map<String, TotalCategoria> m) =>
      m.values.toList()..sort((a, b) => b.centavos.compareTo(a.centavos));
  r.entradasPorCategoria = maiores(entradas);
  r.saidasPorCategoria = maiores(saidas);
  r.contas = porConta.values.toList();
  r.lancamentos.sort((a, b) {
    final dia = a.str('data_realizada').compareTo(b.str('data_realizada'));
    return dia != 0
        ? dia
        : (a.strN('created_at') ?? '').compareTo(b.strN('created_at') ?? '');
  });
  return r;
}

/// Descrição do lançamento, ou a categoria quando não há.
String descricaoLancamento(Json l) =>
    l.strN('descricao') ?? _nomeCategoria(l);

String _celula(String texto) {
  // Texto que começa assim viraria fórmula ao abrir a planilha.
  final t = RegExp(r'^\s*[=+\-@]').hasMatch(texto) ? "'$texto" : texto;
  return RegExp('[;"\r\n]').hasMatch(t) ? '"${t.replaceAll('"', '""')}"' : t;
}

String _valor(int centavos) {
  final c = centavos.abs();
  return '${centavos < 0 ? '-' : ''}${c ~/ 100},'
      '${(c % 100).toString().padLeft(2, '0')}';
}

/// Ponto e vírgula, vírgula nos centavos e a marca do UTF-8: é o que o Excel
/// em português abre direto.
List<int> _planilha(List<String> linhas) =>
    utf8.encode('\uFEFF${linhas.join('\r\n')}\r\n');

/// Planilha com um lançamento por linha.
List<int> gerarPlanilha(RelatorioFinanceiro r) {
  return _planilha([
    'Data;Conta;Categoria;Descrição;Entrada;Saída',
    for (final l in r.lancamentos)
      [
        formatarDataIso(l.strN('data_realizada')),
        _celula(r.nomeConta(l)),
        _celula(_nomeCategoria(l)),
        _celula(descricaoLancamento(l)),
        l.str('tipo') == 'entrada' ? _valor(l.inteiro('valor_centavos')) : '',
        l.str('tipo') == 'entrada' ? '' : _valor(l.inteiro('valor_centavos')),
      ].join(';'),
  ]);
}

/// Planilha de um relatório de lucro, com uma linha por OS, pessoa ou peça.
List<int> gerarPlanilhaLucro(RelatorioLucro r) => _planilha([
      [
        ...colunasLucro(r.visao),
        'Sem custo',
      ].join(';'),
      for (final g in r.grupos)
        [
          if (g.data != null) formatarData(g.data!),
          _celula(g.nome),
          if (r.visao != VisaoLucro.documentos) contagemLucro(r.visao, g),
          for (final v in [g.faturamento, g.custo, g.comissao, g.taxa, g.lucro])
            _valor(v),
          g.margem == null ? '' : formatarQuantidade(g.margem!),
          g.semCusto ? 'sim' : '',
        ].join(';'),
    ]);

/// Títulos das colunas do PDF e da planilha.
List<String> colunasLucro(VisaoLucro visao) => [
      ...switch (visao) {
        VisaoLucro.documentos => const ['Data', 'OS ou venda'],
        VisaoLucro.clientes => const ['Cliente', 'OS e vendas'],
        VisaoLucro.mecanicos => const ['Mecânico', 'OS'],
        VisaoLucro.atendentes => const ['Atendente', 'OS e vendas'],
        VisaoLucro.pecas => const ['Peça', 'Quantidade'],
      },
      'Faturamento',
      'Custo das peças',
      'Comissões',
      'Taxas de cartão',
      'Lucro',
      'Margem %',
    ];

/// Quantidade vendida da peça, ou número de OS e vendas da pessoa.
String contagemLucro(VisaoLucro visao, GrupoLucro g) =>
    visao == VisaoLucro.pecas
        ? formatarQuantidade(g.quantidade)
        : '${g.documentos}';
