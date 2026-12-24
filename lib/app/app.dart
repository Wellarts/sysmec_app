import 'package:material_ui/material_ui.dart';

import '../features/auth/auth_gate.dart';
import 'tema.dart';

class SysMecApp extends StatelessWidget {
  const SysMecApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'SysMec',
      debugShowCheckedModeBanner: false,
      theme: construirTema(Brightness.light),
      darkTheme: construirTema(Brightness.dark),
      home: const AuthGate(),
    );
  }
}
