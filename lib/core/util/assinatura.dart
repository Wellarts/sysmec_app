import 'json.dart';

enum SituacaoAssinatura { teste, emDia, atrasada, suspensa }

/// Assinatura da oficina, como o servidor manda. As datas são dias inteiros.
class Assinatura {
  const Assinatura({
    required this.planoId,
    required this.anual,
    required this.teste,
    required this.validaAte,
    required this.suspensaEm,
  });

  final String planoId;
  final bool anual;
  final bool teste;

  /// Último dia pago (ou do teste), inclusive.
  final DateTime validaAte;

  /// Primeiro dia em que a oficina só consulta.
  final DateTime suspensaEm;

  /// null se faltar alguma data.
  static Assinatura? ler(Json? j) {
    final validaAte = DateTime.tryParse(j?['valida_ate'] as String? ?? '');
    final suspensaEm = DateTime.tryParse(j?['suspensa_em'] as String? ?? '');
    if (j == null || validaAte == null || suspensaEm == null) return null;
    return Assinatura(
      planoId: j.str('plano_id'),
      anual: j.str('ciclo') == 'anual',
      teste: j.flag('teste'),
      validaAte: validaAte,
      suspensaEm: suspensaEm,
    );
  }

  SituacaoAssinatura situacao(DateTime hoje) {
    if (diasEntre(hoje, suspensaEm) <= 0) return SituacaoAssinatura.suspensa;
    if (diasEntre(hoje, validaAte) < 0) return SituacaoAssinatura.atrasada;
    return teste ? SituacaoAssinatura.teste : SituacaoAssinatura.emDia;
  }
}

/// Dias de calendário de [de] até [ate], sem contar as horas.
int diasEntre(DateTime de, DateTime ate) =>
    DateTime.utc(ate.year, ate.month, ate.day)
        .difference(DateTime.utc(de.year, de.month, de.day))
        .inDays;

/// A gravação foi recusada no aparelho: a oficina está só em consulta.
class AssinaturaSuspensa implements Exception {
  const AssinaturaSuspensa();

  static const mensagem =
      'A assinatura da oficina está suspensa. Nada foi salvo: por enquanto, '
      'só é possível consultar.';

  @override
  String toString() => mensagem;
}

/// Aviso do topo do app. null = nada a avisar. A suspensão aparece para todos;
/// os prazos, só para o administrador ([admin]), que é quem resolve.
String? avisoAssinatura(Assinatura? a, DateTime hoje, {required bool admin}) {
  if (a == null) return null;
  switch (a.situacao(hoje)) {
    case SituacaoAssinatura.suspensa:
      return a.teste
          ? 'O período de teste terminou. O app está só para consulta.'
          : 'Assinatura suspensa. O app está só para consulta.';
    case SituacaoAssinatura.atrasada when admin:
      final dias = diasEntre(hoje, a.suspensaEm);
      return 'Assinatura vencida. O app fica só para consulta '
          '${dias == 1 ? 'amanhã' : 'em $dias dias'}.';
    case SituacaoAssinatura.teste when admin:
      final dias = diasEntre(hoje, a.validaAte);
      if (dias > 5) return null;
      return switch (dias) {
        0 => 'O período de teste termina hoje.',
        1 => 'O período de teste termina amanhã.',
        _ => 'O período de teste termina em $dias dias.',
      };
    default:
      return null;
  }
}
