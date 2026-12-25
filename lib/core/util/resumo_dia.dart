import 'formatos.dart';
import 'json.dart';

/// Valores de uma medida nos últimos dias. O último valor é o de hoje.
class ResumoDiario {
  ResumoDiario(DateTime hoje, {int dias = 7})
      : dias = [
          for (var i = dias - 1; i >= 0; i--)
            DateTime(hoje.year, hoje.month, hoje.day - i)
        ],
        valores = List.filled(dias, 0);

  final List<DateTime> dias;
  final List<int> valores;

  /// Quantos lançamentos somaram no dia de hoje.
  int quantidadeHoje = 0;

  int get hoje => valores.last;
  int get ontem => valores[valores.length - 2];

  void _somar(DateTime quando, int centavos, {bool contar = true}) {
    final d = quando.toLocal();
    final i = dias.indexOf(DateTime(d.year, d.month, d.day));
    if (i < 0) return;
    valores[i] += centavos;
    if (contar && i == dias.length - 1) quantidadeHoje++;
  }
}

/// Faturamento: OS concluídas e vendas de balcão, menos as devoluções,
/// no dia em que aconteceram (mesmo que o cliente ainda não tenha pagado).
/// O que ainda não chegou ao servidor não tem data de conclusão: conta hoje.
ResumoDiario faturamentoDiario({
  required DateTime agora,
  required List<Json> ordens,
  required List<Json> vendas,
  required List<Json> itensVenda,
  required List<Json> devolucoes,
  required List<Json> itensDevolucao,
}) {
  final r = ResumoDiario(agora);
  for (final o in ordens) {
    final s = o.str('status');
    if (s != 'concluida' && s != 'entregue') continue;
    r._somar(o.data('concluida_em') ?? agora, o.inteiro('total_centavos'));
  }

  int valorItem(Json i) => i.strN('valor_total_centavos') != null
      ? i.inteiro('valor_total_centavos')
      : (i.decimal('quantidade') * i.inteiro('preco_unitario_centavos'))
              .round() -
          i.inteiro('desconto_centavos');
  final concluidas = <String, Json>{};
  for (final v in vendas) {
    if (v.str('status') != 'concluida') continue;
    concluidas[v.str('id')] = v;
    final total = v.strN('total_centavos') != null
        ? v.inteiro('total_centavos')
        : itensVenda
                .where((i) => i.str('venda_id') == v.str('id'))
                .fold<int>(0, (s, i) => s + valorItem(i)) -
            v.inteiro('desconto_centavos');
    r._somar(v.data('concluida_em') ?? v.data('created_at') ?? agora, total);
  }

  final itens = porId(itensVenda);
  final porDevolucao = porId(devolucoes);
  for (final d in itensDevolucao) {
    final item = itens[d.str('venda_item_id')];
    final devolucao = porDevolucao[d.str('devolucao_id')];
    final venda = concluidas[item?.str('venda_id')];
    if (item == null || devolucao == null || venda == null) continue;
    // Devolve na proporção do que foi pago, como o servidor faz.
    final subtotal = venda.inteiro('subtotal_centavos');
    final fator = subtotal > 0 ? venda.inteiro('total_centavos') / subtotal : 1;
    final quantidade = item.decimal('quantidade');
    if (quantidade <= 0) continue;
    final valor =
        valorItem(item) * d.decimal('quantidade') / quantidade * fator;
    r._somar(devolucao.data('data') ?? agora, -valor.round(), contar: false);
  }
  return r;
}

/// Dinheiro que entrou por dia: OS, vendas e avulsos já recebidos.
ResumoDiario recebimentosDiarios(DateTime agora, List<Json> recebimentos) =>
    _porData(agora, recebimentos, 'recebido', 'data_recebimento');

/// Contas pagas por dia.
ResumoDiario pagamentosDiarios(DateTime agora, List<Json> pagamentos) =>
    _porData(agora, pagamentos, 'pago', 'data_pagamento');

ResumoDiario _porData(
    DateTime agora, List<Json> lista, String status, String campo) {
  final r = ResumoDiario(agora);
  for (final j in lista) {
    if (j.str('status') != status) continue;
    r._somar(j.data(campo) ?? agora, j.inteiro('valor_centavos'));
  }
  return r;
}

const _semana = ['seg', 'ter', 'qua', 'qui', 'sex', 'sáb', 'dom'];

String diaDaSemana(DateTime d) => _semana[d.weekday - 1];

/// "sex, 25/12/2026: R$ 10,00"
String descricaoDoDia(DateTime dia, int centavos) =>
    '${diaDaSemana(dia)}, ${formatarData(dia)}: ${formatarMoeda(centavos)}';
