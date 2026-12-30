import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/data/armazem.dart';
import '../../core/util/exclusao.dart';
import '../auth/perfil.dart';

/// Faixa no topo do app enquanto há uma exclusão da oficina marcada.
class FaixaExclusao extends ConsumerWidget {
  const FaixaExclusao({super.key, required this.perfil, required this.aoTocar});

  final Perfil perfil;

  /// Abre a tela em que o administrador cancela.
  final VoidCallback aoTocar;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final em = exclusaoMarcada(lerTabela(ref, 'exclusoes_oficina'));
    if (em == null) return const SizedBox.shrink();
    final admin = perfil.funcao == Funcao.admin;
    final cores = Theme.of(context).colorScheme;
    final letra = cores.onErrorContainer;
    return Material(
      color: cores.errorContainer,
      child: InkWell(
        onTap: admin ? aoTocar : null,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: Row(
            children: [
              Icon(Icons.delete_forever_outlined, size: 20, color: letra),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                    '${avisoExclusao(em, DateTime.now())} '
                    '${admin ? 'Toque para ver ou cancelar.' : 'Dúvidas? Fale com o administrador.'}',
                    style: TextStyle(color: letra)),
              ),
              if (admin) Icon(Icons.chevron_right, color: letra),
            ],
          ),
        ),
      ),
    );
  }
}
