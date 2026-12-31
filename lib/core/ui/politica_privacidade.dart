import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../config/env.dart';

/// Abre a política de privacidade no navegador. Sem navegador, copia o endereço.
Future<void> abrirPoliticaPrivacidade(BuildContext context) async {
  var abriu = false;
  try {
    abriu = await launchUrl(Uri.parse(Env.urlPrivacidade),
        mode: LaunchMode.externalApplication);
  } catch (_) {
    // Sem navegador: copia o endereço.
  }
  if (abriu) return;
  await Clipboard.setData(const ClipboardData(text: Env.urlPrivacidade));
  if (!context.mounted) return;
  ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
      content: Text('Não foi possível abrir o navegador. O endereço da '
          'política de privacidade foi copiado.')));
}

/// Link "Política de privacidade" para as telas de conta.
class LinkPrivacidade extends StatelessWidget {
  const LinkPrivacidade({super.key});

  @override
  Widget build(BuildContext context) => Center(
        child: TextButton(
          onPressed: () => abrirPoliticaPrivacidade(context),
          child: const Text('Política de privacidade'),
        ),
      );
}
