import '../util/json.dart';
import 'consultas.dart';

/// Uma OS ou venda do cliente, com o que falta pagar.
typedef MovimentoCliente = ({Json registro, int total, int falta});

/// Tudo o que o cliente já fez na oficina, do mais recente para o mais antigo.
class HistoricoCliente {
  const HistoricoCliente({
    required this.veiculos,
    required this.ordens,
    required this.vendas,
    required this.avulsosPendentes,
  });

  final List<Json> veiculos;
  final List<MovimentoCliente> ordens;
  final List<MovimentoCliente> vendas;
  final List<Json> avulsosPendentes;

  int get saldo =>
      ordens.fold<int>(0, (s, o) => s + o.falta) +
      vendas.fold<int>(0, (s, v) => s + v.falta) +
      avulsosPendentes.fold<int>(0, (s, r) => s + r.inteiro('valor_centavos'));
}

/// Monta o histórico de [clienteId]. Uma OS concluída ou entregue deve o total
/// menos o que já foi recebido; nas outras, e nas vendas, só conta o que foi
/// lançado como "a receber" (orçamento ainda não é dívida).
HistoricoCliente historicoDoCliente(
  String clienteId, {
  required List<Json> veiculos,
  required List<Json> ordens,
  required List<Json> itensOs,
  required List<Json> vendas,
  required List<Json> itensVenda,
  required List<Json> recebimentos,
}) {
  bool ativo(Json j) => j['deleted_at'] == null;
  bool dele(Json j) => ativo(j) && j.strN('cliente_id') == clienteId;
  int soma(String campo, String id, String status) => recebimentos
      .where(
          (r) => ativo(r) && r.strN(campo) == id && r.str('status') == status)
      .fold(0, (s, r) => s + r.inteiro('valor_centavos'));
  // Sem data = acabou de ser criado aqui e ainda não foi enviado.
  int recentes(Json a, Json b) {
    final agora = DateTime.now();
    return (b.data('created_at') ?? agora)
        .compareTo(a.data('created_at') ?? agora);
  }

  MovimentoCliente daOs(Json os) {
    final id = os.str('id');
    final total =
        totaisOs(os, itensOs.where((i) => i.str('os_id') == id).toList()).total;
    final pronta = const {'concluida', 'entregue'}.contains(os.str('status'));
    final falta = pronta
        ? total - soma('os_id', id, 'recebido')
        : soma('os_id', id, 'pendente');
    return (registro: os, total: total, falta: falta < 0 ? 0 : falta);
  }

  MovimentoCliente daVenda(Json v) {
    final id = v.str('id');
    return (
      registro: v,
      total: totaisVenda(
              v, itensVenda.where((i) => i.str('venda_id') == id).toList())
          .total,
      falta: soma('venda_id', id, 'pendente'),
    );
  }

  return HistoricoCliente(
    veiculos: veiculos.where(dele).toList()
      ..sort((a, b) => rotuloVeiculo(a).compareTo(rotuloVeiculo(b))),
    ordens: (ordens.where(dele).toList()..sort(recentes)).map(daOs).toList(),
    vendas: (vendas.where(dele).toList()..sort(recentes)).map(daVenda).toList(),
    avulsosPendentes: recebimentos
        .where((r) => dele(r) && r.str('status') == 'pendente')
        .toList()
      ..sort((a, b) => (a.strN('data_prevista') ?? '9999')
          .compareTo(b.strN('data_prevista') ?? '9999')),
  );
}
