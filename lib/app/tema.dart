import 'package:flutter/material.dart';

const _azul = Color(0xFF1E64B4);
const _laranja = Color(0xFFE8871E);

/// Tema do SysMec: azul como cor principal e laranja como destaque.
/// Só usa temas de componentes estáveis em várias versões do Flutter; o estilo
/// dos cartões fica no widget [Cartao].
ThemeData construirTema(Brightness brilho) {
  final claro = brilho == Brightness.light;
  final base = ColorScheme.fromSeed(seedColor: _azul, brightness: brilho);
  final esquema = base.copyWith(
    tertiary: claro ? _laranja : const Color(0xFFFFB35C),
    onTertiary: claro ? Colors.white : const Color(0xFF3A2000),
    tertiaryContainer:
        claro ? const Color(0xFFFFE3C4) : const Color(0xFF5A3500),
    onTertiaryContainer:
        claro ? const Color(0xFF3A2000) : const Color(0xFFFFDDB8),
  );

  return ThemeData(
    useMaterial3: true,
    colorScheme: esquema,
    scaffoldBackgroundColor: esquema.surface,
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(0, 52),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
      ),
    ),
  );
}

/// Campo de texto arredondado e preenchido, no estilo da tela inicial.
InputDecoration decoracaoCampo(BuildContext context, String rotulo,
    {IconData? icone, String? dica}) {
  final esquema = Theme.of(context).colorScheme;
  return InputDecoration(
    labelText: rotulo,
    hintText: dica,
    prefixIcon: icone == null ? null : Icon(icone),
    filled: true,
    fillColor: esquema.surfaceContainerHighest.withAlpha(110),
    border: OutlineInputBorder(
      borderRadius: BorderRadius.circular(16),
      borderSide: BorderSide.none,
    ),
    focusedBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(16),
      borderSide: BorderSide(color: esquema.primary, width: 1.5),
    ),
  );
}
