import 'package:flutter_test/flutter_test.dart';
import 'package:sysmec/core/util/calculos.dart';

void main() {
  final quando = DateTime.utc(2026, 12, 28, 2, 30);

  test('a data vai junto com a mudança de situação da OS', () {
    for (final s in ['aprovada', 'concluida', 'entregue', 'cancelada']) {
      expect(mudancaDeSituacaoOs(s, quando.toLocal()),
          {'status': s, '${s}_em': '2026-12-28T02:30:00.000Z'});
    }
  });

  test('situações sem data própria enviam só a situação', () {
    for (final s in ['em_andamento', 'aguardando_peca']) {
      expect(mudancaDeSituacaoOs(s, quando), {'status': s});
    }
  });
}
