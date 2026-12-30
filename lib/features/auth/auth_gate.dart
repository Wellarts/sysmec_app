import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show SignOutReason;

import '../../core/providers.dart';
import '../home/home_page.dart';
import 'acesso_desativado_page.dart';
import 'auth_providers.dart';
import 'cadastro_situacao.dart';
import 'login_page.dart';
import 'onboarding_page.dart';
import 'sair.dart';

/// Decide a tela inicial: login, onboarding (sem oficina) ou a tela principal.
class AuthGate extends ConsumerWidget {
  const AuthGate({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.listen(authStateProvider, (_, agora) {
      final motivo = agora.valueOrNull?.signOutReason;
      if (motivo != null && motivo != SignOutReason.userInitiated) {
        ref.read(sessaoEncerradaProvider.notifier).state = true;
        ref.read(databaseProvider).limparSeOficinaExcluida();
      }
    });
    // Saiu da conta com outra tela aberta: fecha tudo, senão a tela de entrada
    // fica escondida atrás dela.
    ref.listen(usuarioIdProvider, (antes, agora) {
      if (antes != null && agora == null && !ref.read(trocandoSenhaProvider)) {
        Navigator.of(context).popUntil((rota) => rota.isFirst);
      }
    });

    final sessao = ref.watch(sessionProvider);
    if (sessao == null || ref.watch(trocandoSenhaProvider)) {
      return const LoginPage();
    }

    // Desativado com outra tela aberta: fecha tudo, senão o aviso fica escondido.
    ref.listen(perfilProvider, (_, agora) {
      if (agora.error is AcessoDesativado) {
        Navigator.of(context).popUntil((rota) => rota.isFirst);
      }
    });

    return ref.watch(perfilProvider).when(
          loading: () =>
              const Scaffold(body: Center(child: CircularProgressIndicator())),
          error: (erro, _) => erro is AcessoDesativado
              ? AcessoDesativadoPage(situacao: erro)
              : Scaffold(
                  body: Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Text(
                              'Não foi possível carregar o seu perfil.\nVerifique a internet e tente de novo.',
                              textAlign: TextAlign.center),
                          const SizedBox(height: 16),
                          FilledButton(
                            onPressed: () => ref.invalidate(perfilProvider),
                            child: const Text('Tentar de novo'),
                          ),
                          TextButton(
                              onPressed: () => sair(context, ref),
                              child: const Text('Sair')),
                        ],
                      ),
                    ),
                  ),
                ),
          data: (perfil) => perfil == null
              ? const OnboardingPage()
              : HomePage(perfil: perfil),
        );
  }
}
