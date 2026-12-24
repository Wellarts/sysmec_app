import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'app/app.dart';
import 'core/config/env.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  Env.validar();
  await Supabase.initialize(
      url: Env.supabaseUrl, publishableKey: Env.supabaseKey);
  runApp(const ProviderScope(child: SysMecApp()));
}
