import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:sysmec/core/database/app_database.dart';
import 'package:sysmec/core/providers.dart';
import 'package:sysmec/features/auth/acesso_desativado_page.dart';
import 'package:sysmec/features/auth/auth_providers.dart';

void main() {
  testWidgets('o administrador bloqueado vê o contato do SysMec', (t) async {
    t.view.physicalSize = const Size(360, 640);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    await t.pumpWidget(ProviderScope(
      overrides: [
        databaseProvider.overrideWithValue(db),
        supabaseProvider.overrideWithValue(SupabaseClient(
            'http://teste.local', 'chave',
            authOptions: const AuthClientOptions(autoRefreshToken: false))),
      ],
      child: const MaterialApp(
          home: AcessoDesativadoPage(
              situacao: AcessoDesativado(oficina: 'Oficina Alfa'))),
    ));
    await t.pumpAndSettle();
    expect(find.textContaining('sysmecapp@gmail.com'), findsOneWidget);
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 5));
    await db.close();
  });
}
