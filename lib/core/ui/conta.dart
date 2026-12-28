import 'package:material_ui/material_ui.dart';

import '../data/contas.dart';
import '../util/json.dart';
import 'campos.dart';
import 'selecionar.dart';

/// Escolha da conta em que o dinheiro entra ou de onde sai.
/// Com uma conta só não há o que escolher, então o campo não aparece.
class CampoConta extends StatelessWidget {
  const CampoConta({
    super.key,
    required this.contas,
    required this.valor,
    required this.aoEscolher,
    this.rotulo = 'Conta',
  });

  /// Contas ativas.
  final List<Json> contas;
  final String? valor;
  final ValueChanged<String> aoEscolher;
  final String rotulo;

  @override
  Widget build(BuildContext context) {
    if (contas.length < 2) return const SizedBox.shrink();
    return CampoEscolha<String>(
      rotulo: rotulo,
      icone: Icons.account_balance_outlined,
      opcoes: [
        for (final c in contas)
          Opcao<String>(
              c.str('id'), c.str('nome'), rotulosTipoConta[c.str('tipo')])
      ],
      valor: valor,
      aoEscolher: aoEscolher,
    );
  }
}

/// Confirmação que também pergunta a conta. Devolve null se a pessoa desistiu;
/// a conta vem nula só enquanto as contas não chegaram ao aparelho.
Future<({String? conta})?> confirmarComConta(
  BuildContext context, {
  required String titulo,
  required String mensagem,
  required String confirmacao,
  required String rotuloConta,
  required List<Json> contas,
  required String? sugerida,
}) {
  var conta = sugerida;
  return showDialog<({String? conta})>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, mudar) => AlertDialog(
        title: Text(titulo),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(mensagem),
              if (contas.length > 1) const SizedBox(height: 16),
              CampoConta(
                contas: contas,
                valor: conta,
                rotulo: rotuloConta,
                aoEscolher: (v) => mudar(() => conta = v),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancelar')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, (conta: conta)),
              child: Text(confirmacao)),
        ],
      ),
    ),
  );
}
