import 'assinatura.dart' show diasEntre;
import 'formatos.dart';
import 'json.dart';

/// Data marcada para apagar a oficina. null = nenhum pedido valendo.
DateTime? exclusaoMarcada(List<Json> exclusoes) =>
    exclusoes.firstOrNull?.data('excluir_em')?.toLocal();

/// Aviso do topo do app, para todos da oficina.
String avisoExclusao(DateTime em, DateTime agora) {
  if (!em.isAfter(agora)) {
    return 'O prazo terminou: a oficina e todos os dados serão apagados a '
        'qualquer momento.';
  }
  final quando = switch (diasEntre(agora, em)) {
    0 => 'hoje',
    1 => 'amanhã',
    _ => 'em ${formatarData(em)}',
  };
  return 'A oficina e todos os dados serão apagados $quando, '
      'às ${formatarDataHora(em).split(' ').last}.';
}
