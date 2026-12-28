import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/ui/campos.dart';
import '../../core/ui/documento_pdf.dart';

/// Imprimir, compartilhar em PDF ou em planilha.
class BotoesExportar extends StatelessWidget {
  const BotoesExportar({
    super.key,
    required this.pdf,
    required this.nomePdf,
    required this.planilha,
    required this.nomePlanilha,
  });

  final Future<Uint8List> Function() pdf;
  final String nomePdf;

  /// null = nada a exportar.
  final List<int> Function()? planilha;
  final String nomePlanilha;

  Future<void> _compartilharPlanilha(BuildContext context) async {
    try {
      await SharePlus.instance.share(ShareParams(
        files: [
          XFile.fromData(Uint8List.fromList(planilha!()),
              mimeType: 'text/csv', name: nomePlanilha)
        ],
        fileNameOverrides: [nomePlanilha],
      ));
    } catch (_) {
      if (context.mounted) {
        avisar(context, 'Não foi possível exportar a planilha. Tente de novo.');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        FilledButton.tonalIcon(
          onPressed: () => imprimirPdf(context, nomePdf, pdf),
          icon: const Icon(Icons.print_outlined),
          label: const Text('Imprimir'),
        ),
        FilledButton.tonalIcon(
          onPressed: () => compartilharPdf(context, nomePdf, pdf),
          icon: const Icon(Icons.picture_as_pdf_outlined),
          label: const Text('PDF'),
        ),
        FilledButton.tonalIcon(
          onPressed:
              planilha == null ? null : () => _compartilharPlanilha(context),
          icon: const Icon(Icons.table_chart_outlined),
          label: const Text('Planilha'),
        ),
      ],
    );
  }
}

/// Rótulo à esquerda e valor à direita.
class LinhaValor extends StatelessWidget {
  const LinhaValor(this.rotulo, this.valor,
      {super.key, this.forte = false, this.cor});

  final String rotulo;
  final String valor;
  final bool forte;
  final Color? cor;

  @override
  Widget build(BuildContext context) {
    final estilo = Theme.of(context).textTheme.bodyMedium?.copyWith(
        fontWeight: forte ? FontWeight.w700 : null, color: cor);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Expanded(child: Text(rotulo, style: estilo)),
          const SizedBox(width: 12),
          Text(valor, style: estilo),
        ],
      ),
    );
  }
}
