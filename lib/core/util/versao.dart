import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';

/// Ex.: "0.2.0 (2)" — vem do `version:` do pubspec.yaml.
final versaoAppProvider = FutureProvider<String>((ref) async {
  final info = await PackageInfo.fromPlatform();
  return info.buildNumber.isEmpty
      ? info.version
      : '${info.version} (${info.buildNumber})';
});

/// "Versão 0.2.0 (2)" em letra pequena.
class TextoVersao extends ConsumerWidget {
  const TextoVersao({super.key, this.cor, this.alinhamento = TextAlign.center});

  final Color? cor;
  final TextAlign alinhamento;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final versao = ref.watch(versaoAppProvider).valueOrNull;
    if (versao == null) return const SizedBox.shrink();
    return Text(
      'Versão $versao',
      textAlign: alinhamento,
      style: Theme.of(context).textTheme.bodySmall?.copyWith(
            color: cor ?? Theme.of(context).colorScheme.onSurfaceVariant,
          ),
    );
  }
}
