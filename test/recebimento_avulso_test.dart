import 'package:flutter_test/flutter_test.dart';
import 'package:sysmec/core/util/calculos.dart';
import 'package:sysmec/features/auth/perfil.dart';
import 'package:sysmec/features/home/modulos.dart';

void main() {
  test('parcelas somam o valor total, com as sobras nas primeiras', () {
    expect(dividirParcelas(10000, 3), [3334, 3333, 3333]);
    expect(dividirParcelas(200, 3), [67, 67, 66]);
    expect(dividirParcelas(500, 1), [500]);
  });

  test('vencimento mensal respeita o fim do mês e a virada do ano', () {
    final d = DateTime(2026, 12, 31);
    expect(somarMeses(d, 0), d);
    expect(somarMeses(d, 1), DateTime(2027, 1, 31));
    expect(somarMeses(d, 2), DateTime(2027, 2, 28));
    expect(somarMeses(d, 12), DateTime(2027, 12, 31));
  });

  test('Pagamentos e Caixa são itens do menu só do administrador', () {
    List<String> menu(Funcao f) => modulosPara(f).map((m) => m.titulo).toList();
    expect(menu(Funcao.admin),
        containsAllInOrder(['Recebimentos', 'Pagamentos', 'Caixa']));
    expect(menu(Funcao.atendente), contains('Recebimentos'));
    expect(menu(Funcao.atendente), isNot(contains('Pagamentos')));
    expect(menu(Funcao.atendente), isNot(contains('Caixa')));
    expect(menu(Funcao.mecanico), isNot(contains('Recebimentos')));
  });
}
