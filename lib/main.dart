import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'app/app.dart';
import 'app/tema_modo.dart';
import 'core/config/env.dart';
import 'core/util/assinatura.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  Env.validar();
  // As telas não tratam esta recusa uma a uma: o aviso sai daqui.
  WidgetsBinding.instance.platformDispatcher.onError = (erro, _) {
    if (erro is! AssinaturaSuspensa) return false;
    mensageiroApp.currentState
      ?..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(content: Text(AssinaturaSuspensa.mensagem)));
    return true;
  };
  await Supabase.initialize(
      url: Env.supabaseUrl, publishableKey: Env.supabaseKey);
  final prefs = await SharedPreferences.getInstance();
  runApp(ProviderScope(
    overrides: [prefsProvider.overrideWithValue(prefs)],
    child: const SysMecApp(),
  ));
}
