import 'json.dart';

/// Um item de OS ou de venda concluída, com a sua parte de tudo o que é
/// descontado. Todos os relatórios de lucro somam estas linhas, cada um por um
/// lado (documento, cliente, mecânico, atendente ou peça).
class LinhaLucro {
  LinhaLucro({
    required this.ehOs,
    required this.documentoId,
    required this.documento,
    required this.data,
    required this.clienteId,
    required this.mecanicoId,
    required this.atendenteId,
    required this.pecaId,
    required this.ehPeca,
    required this.descricao,
    required this.quantidade,
  });

  final bool ehOs;
  final String documentoId;

  /// "OS 12" ou "Venda 7".
  final String documento;
  final DateTime data;
  final String? clienteId;
  final String? mecanicoId;
  final String? atendenteId;
  final String? pecaId;
  final bool ehPeca;
  final String descricao;

  /// Já sem o que foi devolvido.
  final double quantidade;

  /// Já com o desconto da OS ou da venda e sem as devoluções.
  int faturamento = 0;
  int custo = 0;
  int comissao = 0;
  int taxa = 0;

  int get lucro => faturamento - custo - comissao - taxa;

  /// Peça sem custo conhecido: o lucro dela aparece maior do que é.
  bool get semCusto => ehPeca && quantidade > 0 && custo == 0;
}

/// Divide [total] na proporção dos [pesos] sem perder nem criar centavos.
List<int> ratear(int total, List<num> pesos) {
  if (pesos.isEmpty) return const [];
  final soma = pesos.fold<num>(0, (s, p) => s + p);
  final usados = soma > 0 ? pesos : List<num>.filled(pesos.length, 1);
  final divisor = soma > 0 ? soma : pesos.length;
  num acumulado = 0;
  var dado = 0;
  return [
    for (final p in usados)
      () {
        acumulado += p;
        final ate = (total * acumulado / divisor).round();
        final parte = ate - dado;
        dado = ate;
        return parte;
      }()
  ];
}

/// Itens das OS concluídas ou entregues e das vendas concluídas no período,
/// pelo dia da conclusão. O que ainda não chegou ao servidor fica de fora: sem
/// a baixa de estoque não há custo.
List<LinhaLucro> linhasDeLucro({
  required DateTime inicio,
  required DateTime fim,
  required List<Json> ordens,
  required List<Json> itensOs,
  required List<Json> vendas,
  required List<Json> itensVenda,
  required List<Json> itensDevolucao,
  required List<Json> movimentos,
  required List<Json> comissoes,
  required List<Json> recebimentos,
  Map<String, Json> pecas = const {},
}) {
  final depois = DateTime(fim.year, fim.month, fim.day + 1);
  DateTime? noPeriodo(Json j) {
    final d = j.data('concluida_em')?.toLocal();
    return d == null || d.isBefore(inicio) || !d.isBefore(depois) ? null : d;
  }

  Map<String, List<Json>> agrupar(List<Json> lista, String campo) {
    final m = <String, List<Json>>{};
    for (final j in lista) {
      final id = j.strN(campo);
      if (id != null && j['deleted_at'] == null) (m[id] ??= []).add(j);
    }
    return m;
  }

  /// Reparte custo, comissão e taxa do documento entre as suas linhas.
  void descontar(List<LinhaLucro> linhas, List<String> itens, List<Json> movs,
      List<Json> coms, List<Json> recs) {
    // Saídas são negativas e devoluções, positivas: a soma é o que ficou fora.
    final custos = <String, int>{};
    for (final m in movs) {
      final p = m.str('peca_id');
      custos[p] = (custos[p] ?? 0) -
          (m.decimal('quantidade') * m.inteiro('custo_unitario_centavos'))
              .round();
    }
    for (final e in custos.entries) {
      final daPeca = linhas.where((l) => l.pecaId == e.key).toList();
      final partes = ratear(e.value, [for (final l in daPeca) l.quantidade]);
      for (final (i, l) in daPeca.indexed) {
        l.custo += partes[i];
      }
    }
    final pesos = [for (final l in linhas) l.faturamento];
    var comissaoGeral = 0;
    for (final c in coms) {
      final i = itens.indexOf(c.str('os_item_id'));
      if (i >= 0) {
        linhas[i].comissao += c.inteiro('valor_centavos');
      } else {
        comissaoGeral += c.inteiro('valor_centavos');
      }
    }
    final taxa = recs
        .where((r) => r.str('status') == 'recebido')
        .fold<int>(0, (s, r) => s + r.inteiro('taxa_centavos'));
    final comissoes = ratear(comissaoGeral, pesos);
    final taxas = ratear(taxa, pesos);
    for (final (i, l) in linhas.indexed) {
      l.comissao += comissoes[i];
      l.taxa += taxas[i];
    }
  }

  final resultado = <LinhaLucro>[];
  final comPorOs = agrupar(comissoes, 'os_id');
  final comPorVenda = agrupar(comissoes, 'venda_id');
  final movPorOs = agrupar(movimentos, 'os_id');
  final movPorVenda = agrupar(movimentos, 'venda_id');
  final recPorOs = agrupar(recebimentos, 'os_id');
  final recPorVenda = agrupar(recebimentos, 'venda_id');

  final itensPorOs = agrupar(itensOs, 'os_id');
  for (final os in ordens) {
    if (!const {'concluida', 'entregue'}.contains(os.str('status'))) continue;
    final dia = noPeriodo(os);
    final id = os.str('id');
    final itens = itensPorOs[id] ?? const <Json>[];
    if (dia == null || itens.isEmpty) continue;
    final valores = ratear(os.inteiro('total_centavos'),
        [for (final i in itens) i.inteiro('valor_total_centavos')]);
    final linhas = [
      for (final (n, i) in itens.indexed)
        LinhaLucro(
          ehOs: true,
          documentoId: id,
          documento: 'OS ${os.strN('numero') ?? ''}'.trim(),
          data: dia,
          clienteId: os.strN('cliente_id'),
          mecanicoId:
              i.strN('mecanico_id') ?? os.strN('mecanico_responsavel_id'),
          atendenteId: os.strN('criado_por'),
          pecaId: i.strN('peca_id'),
          ehPeca: i.str('tipo') == 'peca',
          descricao: i.str('descricao'),
          quantidade: i.decimal('quantidade'),
        )..faturamento = valores[n]
    ];
    descontar(linhas, [for (final i in itens) i.str('id')],
        movPorOs[id] ?? const [], comPorOs[id] ?? const [], recPorOs[id] ?? const []);
    resultado.addAll(linhas);
  }

  final itensPorVenda = agrupar(itensVenda, 'venda_id');
  final devolvidos = agrupar(itensDevolucao, 'venda_item_id');
  for (final v in vendas) {
    if (v.str('status') != 'concluida') continue;
    final dia = noPeriodo(v);
    final id = v.str('id');
    final itens = itensPorVenda[id] ?? const <Json>[];
    if (dia == null || itens.isEmpty) continue;
    final valores = ratear(v.inteiro('total_centavos'),
        [for (final i in itens) i.inteiro('valor_total_centavos')]);
    final linhas = [
      for (final (n, i) in itens.indexed)
        () {
          final vendida = i.decimal('quantidade');
          final voltou = (devolvidos[i.str('id')] ?? const <Json>[])
              .fold<double>(0, (s, d) => s + d.decimal('quantidade'));
          return LinhaLucro(
            ehOs: false,
            documentoId: id,
            documento: 'Venda ${v.strN('numero') ?? v.str('codigo_curto')}',
            data: dia,
            clienteId: v.strN('cliente_id'),
            mecanicoId: null,
            atendenteId: v.strN('vendedor_id'),
            pecaId: i.strN('peca_id'),
            ehPeca: true,
            descricao: pecas[i.str('peca_id')]?.str('nome') ?? 'Peça',
            quantidade: vendida - voltou,
          )..faturamento = valores[n] -
              (vendida > 0 ? (valores[n] * voltou / vendida).round() : 0);
        }()
    ];
    descontar(linhas, const [], movPorVenda[id] ?? const [],
        comPorVenda[id] ?? const [], recPorVenda[id] ?? const []);
    resultado.addAll(linhas);
  }
  return resultado;
}

/// Soma das linhas de um documento, uma pessoa ou uma peça.
class GrupoLucro {
  GrupoLucro(this.nome, {this.data});

  final String nome;

  /// Dia da conclusão, quando o grupo é uma OS ou venda.
  final DateTime? data;
  final Set<String> _documentos = {};
  double quantidade = 0;
  int faturamento = 0;
  int custo = 0;
  int comissao = 0;
  int taxa = 0;
  bool semCusto = false;

  int get documentos => _documentos.length;
  int get lucro => faturamento - custo - comissao - taxa;

  /// Quanto do faturamento sobra, em %. null sem faturamento.
  double? get margem =>
      faturamento > 0 ? (lucro * 1000 / faturamento).round() / 10 : null;

  void _somar(LinhaLucro l) {
    _documentos.add(l.documentoId);
    quantidade += l.quantidade;
    faturamento += l.faturamento;
    custo += l.custo;
    comissao += l.comissao;
    taxa += l.taxa;
    semCusto = semCusto || l.semCusto;
  }
}

GrupoLucro totalLucro(Iterable<LinhaLucro> linhas) =>
    linhas.fold(GrupoLucro('Total'), (g, l) => g.._somar(l));

enum OrdemLucro {
  faturamento('Faturamento'),
  lucro('Lucro'),
  margem('Margem');

  const OrdemLucro(this.rotulo);
  final String rotulo;
}

enum VisaoLucro {
  documentos('OS e vendas', 'Lucro por OS e venda'),
  clientes('Clientes', 'Clientes: os 10 maiores'),
  mecanicos('Mecânicos', 'Mecânicos: os 10 maiores'),
  atendentes('Atendentes', 'Atendentes: os 10 maiores'),
  pecas('Peças', 'Rentabilidade de peças');

  const VisaoLucro(this.aba, this.titulo);
  final String aba;
  final String titulo;

  int? get limite =>
      this == documentos || this == pecas ? null : 10;
}

class RelatorioLucro {
  const RelatorioLucro(this.visao, this.ordem, this.grupos, this.total,
      this.fora);

  final VisaoLucro visao;
  final OrdemLucro ordem;

  /// Do maior para o menor; só os 10 primeiros nos rankings.
  final List<GrupoLucro> grupos;

  /// Tudo o que esta visão considera, inclusive quem ficou depois do 10º.
  final GrupoLucro total;

  /// O que não tem cliente, mecânico ou atendente informado. null se nada.
  final GrupoLucro? fora;
}

RelatorioLucro agruparLucro(
  List<LinhaLucro> linhas,
  VisaoLucro visao,
  OrdemLucro ordem,
  String Function(String id) nome,
) {
  final grupos = <String, GrupoLucro>{};
  final semDono = <LinhaLucro>[];
  final consideradas = [
    for (final l in linhas)
      if (switch (visao) {
        VisaoLucro.mecanicos => l.ehOs, // venda de balcão não tem mecânico
        VisaoLucro.pecas => l.ehPeca,
        _ => true,
      })
        l
  ];
  for (final l in consideradas) {
    final chave = switch (visao) {
      VisaoLucro.documentos => l.documentoId,
      VisaoLucro.clientes => l.clienteId,
      VisaoLucro.mecanicos => l.mecanicoId,
      VisaoLucro.atendentes => l.atendenteId,
      // Peça digitada na OS, sem vir do estoque: junta pela descrição.
      VisaoLucro.pecas =>
        l.pecaId ?? 'avulsa:${l.descricao.trim().toLowerCase()}',
    };
    if (chave == null) {
      semDono.add(l);
      continue;
    }
    grupos.putIfAbsent(chave, () {
      return switch (visao) {
        VisaoLucro.documentos => GrupoLucro(
            [l.documento, if (l.clienteId != null) nome(l.clienteId!)]
                .join(' · '),
            data: l.data),
        VisaoLucro.pecas =>
          GrupoLucro(l.pecaId == null ? l.descricao : nome(l.pecaId!)),
        _ => GrupoLucro(nome(chave)),
      };
    })._somar(l);
  }
  num medida(GrupoLucro g) => switch (ordem) {
        OrdemLucro.faturamento => g.faturamento,
        OrdemLucro.lucro => g.lucro,
        OrdemLucro.margem => g.margem ?? double.negativeInfinity,
      };
  final lista = grupos.values
      // Venda toda devolvida, por exemplo: nada a mostrar.
      .where((g) => g.faturamento != 0 || g.lucro != 0)
      .toList()
    ..sort((a, b) {
      final c = medida(b).compareTo(medida(a));
      return c != 0 ? c : a.nome.compareTo(b.nome);
    });
  return RelatorioLucro(
    visao,
    ordem,
    visao.limite == null ? lista : lista.take(visao.limite!).toList(),
    totalLucro(consideradas),
    semDono.isEmpty ? null : totalLucro(semDono),
  );
}
