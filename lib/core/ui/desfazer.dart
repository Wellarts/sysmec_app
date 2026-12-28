import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../providers.dart';
import '../sync/sync_providers.dart';
import '../util/erros.dart';
import 'campos.dart';

/// Pede confirmação com um campo de motivo (opcional).
/// Devolve null se o usuário cancelou, ou o motivo ('' se não escreveu nada).
Future<String?> pedirMotivo(
  BuildContext context, {
  required String titulo,
  required String mensagem,
  String confirmacao = 'Desfazer',
}) {
  return showDialog<String>(
    context: context,
    builder: (_) => _DialogoMotivo(
        titulo: titulo, mensagem: mensagem, confirmacao: confirmacao),
  );
}

class _DialogoMotivo extends StatefulWidget {
  const _DialogoMotivo(
      {required this.titulo, required this.mensagem, required this.confirmacao});

  final String titulo;
  final String mensagem;
  final String confirmacao;

  @override
  State<_DialogoMotivo> createState() => _DialogoMotivoState();
}

class _DialogoMotivoState extends State<_DialogoMotivo> {
  final _motivo = TextEditingController();

  @override
  void dispose() {
    _motivo.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.titulo),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(widget.mensagem),
          const SizedBox(height: 16),
          TextField(
            controller: _motivo,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(
                labelText: 'Motivo (opcional)', border: OutlineInputBorder()),
          ),
        ],
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancelar')),
        FilledButton(
            onPressed: () => Navigator.pop(context, _motivo.text.trim()),
            child: Text(widget.confirmacao)),
      ],
    );
  }
}

/// Desfaz uma operação pelo servidor (somente administrador): confirma, pede o
/// motivo, chama a função e mostra o resultado. Exige internet.
Future<bool> desfazerOperacao(
  BuildContext context,
  WidgetRef ref, {
  required String titulo,
  required String mensagem,
  required String rpc,
  required Map<String, dynamic> params,
  required String sucesso,
  String confirmacao = 'Desfazer',
}) async {
  final motivo = await pedirMotivo(context,
      titulo: titulo, mensagem: mensagem, confirmacao: confirmacao);
  if (motivo == null || !context.mounted) return false;
  final motor = ref.read(syncEngineProvider);
  try {
    // garante que o servidor já recebeu o que foi feito neste aparelho
    await motor.sincronizar();
    await ref
        .read(supabaseProvider)
        .rpc(rpc, params: {...params, 'p_motivo': motivo});
    await motor.sincronizar();
    if (context.mounted) avisar(context, sucesso);
    return true;
  } on PostgrestException catch (e) {
    if (context.mounted) avisar(context, mensagemServidor(e));
  } catch (_) {
    if (context.mounted) {
      avisar(context, 'Sem conexão: desfazer precisa de internet.');
    }
  }
  return false;
}
