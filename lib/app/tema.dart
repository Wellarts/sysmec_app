import 'package:material_ui/material_ui.dart';

const _fonte = 'Inter';

/// Letra do app: tamanhos um pouco menores que os do Material e no máximo
/// seminegrito, para a tela não pesar.
const _letras = TextTheme(
  headlineLarge:
      TextStyle(fontSize: 28, fontWeight: FontWeight.w600, letterSpacing: -0.4),
  headlineMedium:
      TextStyle(fontSize: 24, fontWeight: FontWeight.w600, letterSpacing: -0.3),
  headlineSmall:
      TextStyle(fontSize: 21, fontWeight: FontWeight.w600, letterSpacing: -0.2),
  titleLarge:
      TextStyle(fontSize: 18, fontWeight: FontWeight.w600, letterSpacing: -0.1),
  titleMedium:
      TextStyle(fontSize: 15, fontWeight: FontWeight.w500, letterSpacing: 0),
  titleSmall:
      TextStyle(fontSize: 14, fontWeight: FontWeight.w500, letterSpacing: 0),
  bodyLarge: TextStyle(fontSize: 15, letterSpacing: 0),
  bodyMedium: TextStyle(fontSize: 14, letterSpacing: 0),
  bodySmall: TextStyle(fontSize: 12, letterSpacing: 0),
  labelLarge:
      TextStyle(fontSize: 14, fontWeight: FontWeight.w500, letterSpacing: 0),
  labelMedium: TextStyle(fontSize: 12, letterSpacing: 0),
  labelSmall: TextStyle(fontSize: 11, letterSpacing: 0),
);

/// Verde dos valores que entram: escuro no tema claro e claro no tema escuro.
Color corEntrada(Brightness brilho) => brilho == Brightness.dark
    ? const Color(0xFF86EFAC)
    : const Color(0xFF14532D);

const _azul = Color(0xFF1E64B4);
const _laranja = Color(0xFFE8871E);

/// Dourado do modo escuro (no lugar do azul).
const _dourado = Color(0xFFF0AC5C);

/// Fundo do modo escuro: preto do Filament v5 (Tailwind gray-950).
const _preto = Color(0xFF030712);

/// Tema do SysMec: azul como cor principal e laranja como destaque.
/// Só usa temas de componentes estáveis em várias versões do Flutter; o estilo
/// dos cartões fica no widget [Cartao].
ThemeData construirTema(Brightness brilho) {
  final claro = brilho == Brightness.light;
  final base = ColorScheme.fromSeed(
      seedColor: claro ? _azul : _dourado, brightness: brilho);
  final esquema = claro
      ? base.copyWith(
          tertiary: _laranja,
          onTertiary: Colors.white,
          tertiaryContainer: const Color(0xFFFFE3C4),
          onTertiaryContainer: const Color(0xFF3A2000),
          // Modo claro: fundo branco com detalhes em azul (sem tom azulado nas superfícies).
          surface: Colors.white,
          onSurface: const Color(0xFF111827),
          onSurfaceVariant: const Color(0xFF4B5563),
          surfaceTint: Colors.transparent,
          surfaceDim: const Color(0xFFE5E7EB),
          surfaceBright: Colors.white,
          surfaceContainerLowest: Colors.white,
          surfaceContainerLow: const Color(0xFFF6F7F9),
          surfaceContainer: const Color(0xFFF0F2F5),
          surfaceContainerHigh: const Color(0xFFEAECF0),
          surfaceContainerHighest: const Color(0xFFE5E7EB),
          outline: const Color(0xFF9CA3AF),
          outlineVariant: const Color(0xFFE5E7EB),
        )
      : base.copyWith(
          // Modo escuro: o que era azul passa a ser dourado; o azul vira apoio.
          primary: _dourado,
          onPrimary: const Color(0xFF2B1A00),
          primaryContainer: const Color(0xFF5C3F0E),
          onPrimaryContainer: const Color(0xFFFFDDB0),
          secondary: const Color(0xFFD9C3A0),
          tertiary: const Color(0xFF8FB8F0),
          onTertiary: const Color(0xFF00305F),
          tertiaryContainer: const Color(0xFF1F4A80),
          onTertiaryContainer: const Color(0xFFD3E4FF),
          // Fundo preto do modo escuro do Filament v5 (gray-950) e cartões (gray-900).
          surface: _preto,
          onSurface: const Color(0xFFF3F4F6),
          onSurfaceVariant: const Color(0xFF9CA3AF),
          surfaceTint: Colors.transparent,
          surfaceDim: _preto,
          surfaceBright: const Color(0xFF1E2939),
          surfaceContainerLowest: _preto,
          surfaceContainerLow: const Color(0xFF101828),
          surfaceContainer: const Color(0xFF141D2E),
          surfaceContainerHigh: const Color(0xFF1A2438),
          surfaceContainerHighest: const Color(0xFF1E2939),
          outline: const Color(0xFF6B7280),
          outlineVariant: const Color(0xFF1E2939),
        );

  return ThemeData(
    useMaterial3: true,
    fontFamily: _fonte,
    textTheme: _letras,
    colorScheme: esquema,
    scaffoldBackgroundColor: esquema.surface,
    canvasColor: esquema.surface,
    // Ícones: todos na cor principal (azul no tema claro, dourado no escuro).
    iconTheme: IconThemeData(color: esquema.primary),
    primaryIconTheme: IconThemeData(color: esquema.primary),
    appBarTheme: AppBarTheme(
      backgroundColor: esquema.surface,
      surfaceTintColor: Colors.transparent,
      iconTheme: IconThemeData(color: esquema.primary),
      actionsIconTheme: IconThemeData(color: esquema.primary),
    ),
    // Letra menor: as datas em português não cabem no tamanho padrão.
    datePickerTheme: const DatePickerThemeData(
      headerHeadlineStyle: TextStyle(fontFamily: _fonte, fontSize: 22),
      headerHelpStyle: TextStyle(fontFamily: _fonte, fontSize: 12),
    ),
    listTileTheme: ListTileThemeData(iconColor: esquema.primary),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(foregroundColor: esquema.primary),
    ),
    navigationBarTheme: NavigationBarThemeData(
      iconTheme: WidgetStatePropertyAll(IconThemeData(color: esquema.primary)),
    ),
    navigationRailTheme: NavigationRailThemeData(
      selectedIconTheme: IconThemeData(color: esquema.primary),
      unselectedIconTheme: IconThemeData(color: esquema.primary),
    ),
    navigationDrawerTheme: NavigationDrawerThemeData(
      iconTheme: WidgetStatePropertyAll(IconThemeData(color: esquema.primary)),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(0, 48),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        textStyle: _letras.labelLarge?.copyWith(fontFamily: _fonte),
      ),
    ),
    // Mesma altura e cantos do botão preenchido: os dois aparecem lado a lado.
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(0, 48),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        textStyle: _letras.labelLarge?.copyWith(fontFamily: _fonte),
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
    prefixIconColor: esquema.primary,
    suffixIconColor: esquema.primary,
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
