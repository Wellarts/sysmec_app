import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/providers.dart';
import '../../core/util/erros.dart';
import '../auth/senha_regras.dart';

/// Administrador define uma nova senha para um usuário da oficina.
/// Usa a função `admin_definir_senha` do servidor (exige internet).
Future<void> definirSenhaDeUsuario(
  BuildContext context,
  WidgetRef ref, {
  required String usuarioId,
  required String nome,
}) async {
  final cliente = ref.read(supabaseProvider);
  final messenger = ScaffoldMessenger.of(context);
  final form = GlobalKey<FormState>();
  final nova = TextEditingController();
  final confirma = TextEditingController();
  var visivel = false;
  var salvando = false;
  String? erro;

  final ok = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) => StatefulBuilder(builder: (ctx, setSt) {
      Future<void> salvar() async {
        if (!form.currentState!.validate()) return;
        setSt(() {
          salvando = true;
          erro = null;
        });
        try {
          await cliente.rpc('admin_definir_senha',
              params: {'p_usuario': usuarioId, 'p_nova': nova.text});
          if (ctx.mounted) Navigator.pop(ctx, true);
        } catch (e) {
          setSt(() {
            salvando = false;
            erro = e is PostgrestException
                ? mensagemServidor(e)
                : 'Não foi possível conectar. Verifique a internet.';
          });
        }
      }

      return AlertDialog(
        title: Text('Nova senha de $nome'),
        content: SizedBox(
          width: 380,
          child: Form(
            autovalidateMode: AutovalidateMode.onUserInteractionIfError,
            key: form,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextFormField(
                  controller: nova,
                  obscureText: !visivel,
                  autofocus: true,
                  textInputAction: TextInputAction.next,
                  decoration: InputDecoration(
                    labelText: 'Nova senha',
                    helperText: 'Mínimo de $senhaMinima caracteres',
                    suffixIcon: IconButton(
                      icon: Icon(visivel
                          ? Icons.visibility_off_outlined
                          : Icons.visibility_outlined),
                      onPressed: () => setSt(() => visivel = !visivel),
                    ),
                  ),
                  validator: validarNovaSenha,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: confirma,
                  obscureText: !visivel,
                  decoration:
                      const InputDecoration(labelText: 'Repita a nova senha'),
                  validator: (v) => validarConfirmacao(v, nova.text),
                  onFieldSubmitted: (_) => salvando ? null : salvar(),
                ),
                if (erro != null) ...[
                  const SizedBox(height: 12),
                  Text(erro!,
                      style: TextStyle(color: Theme.of(ctx).colorScheme.error)),
                ],
                const SizedBox(height: 12),
                Text(
                  'O usuário será desconectado dos aparelhos e entrará com a nova senha.',
                  style: Theme.of(ctx).textTheme.bodySmall,
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
              onPressed: salvando ? null : () => Navigator.pop(ctx, false),
              child: const Text('Cancelar')),
          FilledButton(
            onPressed: salvando ? null : salvar,
            child: salvando
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2))
                : const Text('Alterar senha'),
          ),
        ],
      );
    }),
  );

  if (ok == true) {
    messenger.showSnackBar(
        SnackBar(content: Text('Senha de $nome alterada.')));
  }
}
