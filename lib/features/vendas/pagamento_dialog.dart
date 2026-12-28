import 'package:material_ui/material_ui.dart';

import '../../app/tema.dart';
import '../../core/data/contas.dart';
import '../../core/ui/conta.dart';
import '../../core/util/calculos.dart';
import '../../core/util/formatos.dart';
import '../../core/util/json.dart';

/// Pergunta quanto será pago em [forma] e em qual conta entra. O valor já vem
/// com o que falta: confirmar recebe tudo, e um valor menor divide o pagamento.
/// Devolve null se a pessoa desistiu.
Future<({int valor, String? conta})?> pedirPagamento(
  BuildContext context, {
  required String forma,
  required int restante,
  required List<Json> contas,
}) {
  return showDialog<({int valor, String? conta})>(
    context: context,
    builder: (_) =>
        _PagamentoDialog(forma: forma, restante: restante, contas: contas),
  );
}

class _PagamentoDialog extends StatefulWidget {
  const _PagamentoDialog(
      {required this.forma, required this.restante, required this.contas});

  final String forma;
  final int restante;

  /// Contas ativas.
  final List<Json> contas;

  @override
  State<_PagamentoDialog> createState() => _PagamentoDialogState();
}

class _PagamentoDialogState extends State<_PagamentoDialog> {
  late final TextEditingController _valor;
  late String? _conta = widget.forma == 'fiado'
      ? null
      : contaPadrao(widget.contas, widget.forma);
  String? _erro;

  @override
  void initState() {
    super.initState();
    final texto = formatarMoeda(widget.restante).replaceFirst('R\$ ', '');
    // Já selecionado: para dividir, basta digitar por cima.
    _valor = TextEditingController.fromValue(TextEditingValue(
      text: texto,
      selection: TextSelection(baseOffset: 0, extentOffset: texto.length),
    ));
  }

  @override
  void dispose() {
    _valor.dispose();
    super.dispose();
  }

  void _confirmar() {
    final valor = lerMoeda(_valor.text);
    if (valor == null || valor <= 0) {
      return setState(() => _erro = 'Informe um valor maior que zero');
    }
    if (valor > widget.restante) {
      return setState(
          () => _erro = 'Faltam só ${formatarMoeda(widget.restante)}');
    }
    Navigator.pop(context, (valor: valor, conta: _conta));
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('Receber em ${rotulosForma[widget.forma]}'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Faltam ${formatarMoeda(widget.restante)}. '
                'Para dividir, informe só uma parte.'),
            const SizedBox(height: 16),
            TextField(
              controller: _valor,
              autofocus: true,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration:
                  decoracaoCampo(context, 'Valor', icone: Icons.attach_money)
                      .copyWith(errorText: _erro),
              onChanged: (_) {
                if (_erro != null) setState(() => _erro = null);
              },
              // E não onSubmitted, que tiraria o cursor do campo ao recusar o valor.
              onEditingComplete: _confirmar,
            ),
            if (widget.forma != 'fiado' && widget.contas.length > 1) ...[
              const SizedBox(height: 12),
              CampoConta(
                contas: widget.contas,
                valor: _conta,
                rotulo: 'Entra em qual conta?',
                aoEscolher: (v) => setState(() => _conta = v),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancelar')),
        FilledButton(onPressed: _confirmar, child: const Text('Adicionar')),
      ],
    );
  }
}
