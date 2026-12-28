import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../features/auth/auth_gate.dart';
import 'tema.dart';
import 'tema_modo.dart';

class SysMecApp extends ConsumerWidget {
  const SysMecApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return MaterialApp(
      title: 'SysMec',
      debugShowCheckedModeBanner: false,
      theme: construirTema(Brightness.light),
      darkTheme: construirTema(Brightness.dark),
      themeMode: ref.watch(temaModoProvider),
      locale: const Locale('pt', 'BR'),
      supportedLocales: const [Locale('pt', 'BR')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      // No Android o app ocupa a tela toda: sem isto, a barra de botões do
      // celular cobre o fim das páginas (ex.: o botão Salvar).
      builder: (context, pagina) => ColoredBox(
        color: Theme.of(context).scaffoldBackgroundColor,
        child: SafeArea(top: false, child: pagina!),
      ),
      home: const AuthGate(),
    );
  }
}
