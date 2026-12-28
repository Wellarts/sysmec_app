import 'package:material_ui/material_ui.dart';

/// Texto de um botão do seletor: fica sempre em uma linha e encolhe se faltar
/// espaço (celular pequeno ou letra grande), em vez de quebrar a palavra.
class RotuloSeletor extends StatelessWidget {
  const RotuloSeletor(this.texto, {super.key});

  final String texto;

  @override
  Widget build(BuildContext context) => FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(texto, maxLines: 1, softWrap: false),
      );
}

/// Seletor com um botão ao lado. Sem espaço para os dois, o botão desce.
class SeletorComAcao extends StatelessWidget {
  const SeletorComAcao({super.key, required this.seletor, required this.acao});

  final Widget seletor;
  final Widget acao;

  @override
  Widget build(BuildContext context) {
    // Compara com a largura "sentida": letra 2x maior precisa do dobro.
    final escala = MediaQuery.textScalerOf(context).scale(14) / 14;
    return LayoutBuilder(builder: (context, restricoes) {
      if (restricoes.maxWidth / escala < 480) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [seletor, const SizedBox(height: 8), acao],
        );
      }
      return Row(
        children: [Expanded(child: seletor), const SizedBox(width: 8), acao],
      );
    });
  }
}
