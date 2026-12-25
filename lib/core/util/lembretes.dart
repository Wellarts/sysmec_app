import 'json.dart';

/// Um veículo que já passou do tempo ou do uso combinado para a revisão.
class RevisaoDevida {
  const RevisaoDevida({
    required this.veiculo,
    required this.ultimoServico,
    required this.porTempo,
    required this.rodou,
    required this.porUso,
  });

  final Json veiculo;
  final DateTime ultimoServico;
  final bool porTempo;

  /// Quanto rodou desde o último serviço, pelo último medidor anotado.
  final double? rodou;
  final bool porUso;
}

bool _concluida(Json os) =>
    os.str('status') == 'concluida' || os.str('status') == 'entregue';

DateTime? _fimDoServico(Json os) =>
    os.data('concluida_em') ?? os.data('entregue_em') ?? os.data('created_at');

/// Última OS concluída do veículo.
Json? ultimoServico(String veiculoId, List<Json> ordens) {
  Json? ultima;
  for (final o in ordens) {
    if (o.str('veiculo_id') != veiculoId || !_concluida(o)) continue;
    final fim = _fimDoServico(o);
    if (fim == null) continue;
    if (ultima == null || fim.isAfter(_fimDoServico(ultima)!)) ultima = o;
  }
  return ultima;
}

/// Quanto o veículo rodou do último serviço até [medidorAtual].
double? rodouDesde(Json? servico, double? medidorAtual) {
  if (servico?.strN('medidor_entrada') == null || medidorAtual == null) {
    return null;
  }
  final rodou = medidorAtual - servico!.decimal('medidor_entrada');
  return rodou < 0 ? null : rodou;
}

/// Veículos para lembrar da revisão, dos mais atrasados para os mais recentes.
/// Ficam de fora os que estão na oficina e os já avisados.
/// [dias] ou [uso] zero desliga aquele critério.
List<RevisaoDevida> revisoesDevidas({
  required List<Json> veiculos,
  required List<Json> ordens,
  required int dias,
  required double uso,
  DateTime? agora,
}) {
  final hoje = agora ?? DateTime.now();
  final porVeiculo = <String, List<Json>>{};
  for (final o in ordens) {
    porVeiculo.putIfAbsent(o.str('veiculo_id'), () => []).add(o);
  }
  final lista = <RevisaoDevida>[];
  for (final v in veiculos) {
    final doVeiculo = porVeiculo[v.str('id')] ?? const <Json>[];
    final servico = ultimoServico(v.str('id'), doVeiculo);
    if (servico == null) continue;
    final naOficina =
        doVeiculo.any((o) => !_concluida(o) && o.str('status') != 'cancelada');
    if (naOficina) continue;

    final fim = _fimDoServico(servico)!;
    final avisado = v.data('lembrete_revisao_em');
    if (avisado != null &&
        avisado.isAfter(fim) &&
        (dias <= 0 || hoje.difference(avisado).inDays < dias)) {
      continue;
    }

    final porTempo = dias > 0 && hoje.difference(fim).inDays >= dias;
    final rodou = rodouDesde(servico,
        v.strN('medidor_atual') == null ? null : v.decimal('medidor_atual'));
    final porUso = uso > 0 && rodou != null && rodou >= uso;
    if (porTempo || porUso) {
      lista.add(RevisaoDevida(
          veiculo: v,
          ultimoServico: fim,
          porTempo: porTempo,
          rodou: rodou,
          porUso: porUso));
    }
  }
  return lista..sort((a, b) => a.ultimoServico.compareTo(b.ultimoServico));
}
