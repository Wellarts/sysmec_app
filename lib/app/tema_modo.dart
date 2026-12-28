import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../core/ui/seletor.dart';

const _chave = 'tema_modo';

/// Preferências do aparelho; é preenchido em `main` antes de abrir o app.
final prefsProvider = Provider<SharedPreferences>(
    (ref) => throw UnimplementedError('prefsProvider não foi preenchido'));

/// Tema escolhido: claro, escuro ou automático (segue o sistema).
/// A escolha fica guardada no aparelho e não é apagada ao sair da conta.
final temaModoProvider =
    NotifierProvider<TemaModoNotifier, ThemeMode>(TemaModoNotifier.new);

class TemaModoNotifier extends Notifier<ThemeMode> {
  @override
  ThemeMode build() {
    final salvo = ref.read(prefsProvider).getString(_chave);
    return ThemeMode.values
        .firstWhere((m) => m.name == salvo, orElse: () => ThemeMode.system);
  }

  Future<void> definir(ThemeMode modo) async {
    state = modo;
    await ref.read(prefsProvider).setString(_chave, modo.name);
  }
}

/// Abre a escolha de tema (automático, claro ou escuro).
Future<void> escolherTema(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (_) => const _FolhaTema(),
  );
}

class _FolhaTema extends ConsumerWidget {
  const _FolhaTema();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final atual = ref.watch(temaModoProvider);
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Aparência', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 16),
            SegmentedButton<ThemeMode>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(
                    value: ThemeMode.system,
                    icon: Icon(Icons.brightness_auto_outlined),
                    label: RotuloSeletor('Automático')),
                ButtonSegment(
                    value: ThemeMode.light,
                    icon: Icon(Icons.light_mode_outlined),
                    label: RotuloSeletor('Claro')),
                ButtonSegment(
                    value: ThemeMode.dark,
                    icon: Icon(Icons.dark_mode_outlined),
                    label: RotuloSeletor('Escuro')),
              ],
              selected: {atual},
              onSelectionChanged: (v) =>
                  ref.read(temaModoProvider.notifier).definir(v.first),
            ),
            const SizedBox(height: 8),
            Text('Automático segue o tema do aparelho.',
                style: Theme.of(context).textTheme.bodySmall),
          ],
        ),
      ),
    );
  }
}

/// Rótulo curto do tema atual, para listas.
String rotuloTema(ThemeMode modo) => switch (modo) {
      ThemeMode.system => 'Automático',
      ThemeMode.light => 'Claro',
      ThemeMode.dark => 'Escuro',
    };
