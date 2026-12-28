import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/data/armazem.dart';
import '../../core/data/fotos.dart';
import '../../core/ui/campos.dart';
import '../../core/ui/foto.dart';
import '../../core/util/comprimir_foto.dart';
import '../../core/util/json.dart';
import '../auth/perfil.dart';

/// Anexa a foto do comprovante a um pagamento, ou abre a que já existe.
class BotaoComprovante extends ConsumerWidget {
  const BotaoComprovante(
      {super.key, required this.perfil, required this.pagamento});

  final Perfil perfil;
  final Json pagamento;

  Future<void> _anexar(BuildContext context, WidgetRef ref) async {
    final armazem = ref.read(armazemProvider);
    final id = pagamento.str('id');
    final bytes = await pedirFoto(context, ref,
        titulo: 'Foto do comprovante', tamanho: fotoComprovante);
    if (bytes == null) return;
    final caminho = novoCaminhoFoto(armazem,
        oficinaId: perfil.oficinaId, pasta: 'pagamentos', donoId: id);
    await armazem.emLote(() async {
      await armazem.anexarFoto('pagamentos', id, caminho, bytes);
      await armazem.atualizar('pagamentos', id, {'foto': caminho});
    });
    if (context.mounted) avisar(context, 'Comprovante anexado.');
  }

  Future<void> _remover(BuildContext context, WidgetRef ref) async {
    final armazem = ref.read(armazemProvider);
    final ok = await confirmar(context,
        titulo: 'Tirar o comprovante?',
        mensagem: 'O pagamento continua registrado, sem a foto.',
        confirmacao: 'Tirar');
    if (!ok) return;
    await armazem.atualizar('pagamentos', pagamento.str('id'), {'foto': null});
    if (context.mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final foto = pagamento.strN('foto');
    if (foto == null) {
      return TextButton.icon(
        onPressed: () => _anexar(context, ref),
        icon: const Icon(Icons.add_a_photo_outlined),
        label: const Text('Anexar comprovante'),
      );
    }
    return TextButton.icon(
      onPressed: () => abrirFoto(context,
          caminho: foto,
          titulo: pagamento.strN('descricao') ?? 'Comprovante',
          acoes: (ctx) => [
                IconButton(
                  icon: const Icon(Icons.delete_outline),
                  tooltip: 'Tirar o comprovante',
                  onPressed: () => _remover(ctx, ref),
                ),
              ]),
      icon: const Icon(Icons.receipt_long_outlined),
      label: const Text('Ver comprovante'),
    );
  }
}
