import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../home/home_page.dart';
import 'auth_providers.dart';
import 'login_page.dart';
import 'onboarding_page.dart';
import 'sair.dart';

/// Decide a tela inicial: login, onboarding (sem oficina) ou a tela principal.
class AuthGate extends ConsumerWidget {
  const AuthGate({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sessao = ref.watch(sessionProvider);
    if (sessao == null) return const LoginPage();

    return ref.watch(perfilProvider).when(
          loading: () =>
              const Scaffold(body: Center(child: CircularProgressIndicator())),
          error: (erro, _) => Scaffold(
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
