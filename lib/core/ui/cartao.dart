import 'package:material_ui/material_ui.dart';

/// Cartão padrão do app: cantos bem arredondados, sem sombra, com toque opcional.
class Cartao extends StatelessWidget {
  const Cartao({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.cor,
    this.onTap,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final Color? cor;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final esquema = Theme.of(context).colorScheme;
    final raio = BorderRadius.circular(20);
    return Material(
      color: cor ?? esquema.surfaceContainerLow,
      borderRadius: raio,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(padding: padding, child: child),
      ),
    );
  }
}
