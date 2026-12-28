import 'package:material_ui/material_ui.dart';

/// Logo do SysMec (engrenagem com raio). Azul no tema claro e dourado no escuro.
class LogoSysMec extends StatelessWidget {
  const LogoSysMec({super.key, this.tamanho = 72});

  final double tamanho;

  @override
  Widget build(BuildContext context) {
    final escuro = Theme.of(context).brightness == Brightness.dark;
    return Image.asset(
      escuro
          ? 'assets/logo/sysmec_icone_dourado.png'
          : 'assets/logo/sysmec_icone.png',
      width: tamanho,
      height: tamanho,
      filterQuality: FilterQuality.high,
      semanticLabel: 'SysMec',
    );
  }
}
