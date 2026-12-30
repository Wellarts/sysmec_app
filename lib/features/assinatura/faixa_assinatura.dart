import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/data/armazem.dart';
import '../../core/util/assinatura.dart';
import '../auth/perfil.dart';

/// Assinatura guardada no aparelho. null enquanto não chegou do servidor.
Assinatura? lerAssinatura(WidgetRef ref) =>
    Assinatura.ler(lerTabela(ref, 'assinaturas').firstOrNull);

/// Faixa no topo do app com o aviso de prazo ou de suspensão.
class FaixaAssinatura extends ConsumerWidget {
  const FaixaAssinatura({super.key, required this.perfil, this.aoTocar});

  final Perfil perfil;

  /// Abre a tela de assinatura (só o administrador tem).
  final VoidCallback? aoTocar;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final assinatura = lerAssinatura(ref);
    final hoje = DateTime.now();
    final admin = perfil.funcao == Funcao.admin;
    final aviso = avisoAssinatura(assinatura, hoje, admin: admin);
    if (aviso == null) return const SizedBox.shrink();
    final suspensa =
        assinatura!.situacao(hoje) == SituacaoAssinatura.suspensa;
    final cores = Theme.of(context).colorScheme;
    final letra =
        suspensa ? cores.onErrorContainer : cores.onTertiaryContainer;
    return Material(
      color: suspensa ? cores.errorContainer : cores.tertiaryContainer,
      child: InkWell(
        onTap: aoTocar,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: Row(
            children: [
              Icon(suspensa ? Icons.lock_outline : Icons.schedule,
                  size: 20, color: letra),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                    admin ? aviso : '$aviso Fale com o administrador.',
                    style: TextStyle(color: letra)),
              ),
              if (aoTocar != null) Icon(Icons.chevron_right, color: letra),
            ],
          ),
        ),
      ),
    );
  }
}
