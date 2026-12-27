import '../util/busca.dart';
import '../util/json.dart';

const rotulosTipoConta = {
  'caixa': 'Caixa (dinheiro vivo)',
  'banco': 'Banco',
  'maquininha': 'Maquininha de cartão',
};

/// Origem do lançamento que guarda o saldo com que a conta começou.
const origemSaldoInicial = 'saldo_inicial';

/// Contas por tipo (caixa, banco, maquininha) e, dentro do tipo, por nome.
List<Json> contasOrdenadas(List<Json> contas) {
  final tipos = rotulosTipoConta.keys.toList();
  return [...contas]..sort((a, b) {
      final tipo = tipos
          .indexOf(a.str('tipo'))
          .compareTo(tipos.indexOf(b.str('tipo')));
      return tipo != 0
          ? tipo
          : normalizar(a.str('nome')).compareTo(normalizar(b.str('nome')));
    });
}

List<Json> contasAtivas(List<Json> contas) =>
    contasOrdenadas([for (final c in contas) if (c.flag('ativa')) c]);

/// Conta sugerida para a forma de pagamento, com a mesma regra do banco
/// (função conta_padrao). Sem forma (despesas), é o Caixa.
/// null = as contas ainda não chegaram; o servidor escolhe.
String? contaPadrao(List<Json> contas, [String? forma]) {
  final tipos = switch (forma) {
    'debito' || 'credito' => const ['maquininha', 'banco', 'caixa'],
    'pix' || 'boleto' => const ['banco', 'caixa'],
    _ => const ['caixa'],
  };
  String criada(Json c) => c.strN('created_at') ?? '9999';
  for (final tipo in tipos) {
    final doTipo = [
      for (final c in contas)
        if (c.flag('ativa') && c.str('tipo') == tipo) c
    ]..sort((a, b) => criada(a).compareTo(criada(b)));
    if (doTipo.isNotEmpty) return doTipo.first.str('id');
  }
  return null;
}

/// Quanto há em cada conta: tudo o que entrou menos tudo o que saiu.
///
/// As transferências entram pelo registro delas, e não pelos lançamentos que o
/// servidor cria depois: assim o saldo muda na hora, mesmo sem internet.
Map<String, int> saldosPorConta(
    List<Json> lancamentos, List<Json> transferencias) {
  final saldos = <String, int>{};
  void somar(String conta, int valor) =>
      saldos[conta] = (saldos[conta] ?? 0) + valor;
  for (final l in lancamentos) {
    if (l.strN('data_realizada') == null || ehTransferencia(l)) continue;
    final v = l.inteiro('valor_centavos');
    somar(l.str('conta_id'), l.str('tipo') == 'entrada' ? v : -v);
  }
  for (final t in transferencias) {
    final v = t.inteiro('valor_centavos');
    somar(t.str('conta_origem_id'), -v);
    somar(t.str('conta_destino_id'), v);
  }
  return saldos;
}

/// O lançamento é metade de uma transferência? O dinheiro só mudou de lugar:
/// na soma de todas as contas, não é entrada nem saída.
bool ehTransferencia(Json lancamento) =>
    lancamento.str('origem').startsWith('transferencia_');

/// Contas mostradas na transferência. Sem escolha, sugere do Caixa para o
/// Banco; a outra ponta nunca repete a conta escolhida.
(String?, String?) contasDaTransferencia(
    List<Json> ativas, String? origem, String? destino) {
  String? primeira(List<String> tipos, String? exceto) {
    for (final tipo in tipos) {
      for (final c in ativas) {
        if (c.str('tipo') == tipo && c.str('id') != exceto) return c.str('id');
      }
    }
    return null;
  }

  final de = origem ??
      primeira(const ['caixa', 'maquininha', 'banco'], destino);
  final para =
      destino ?? primeira(const ['banco', 'caixa', 'maquininha'], de);
  return (de, para);
}
