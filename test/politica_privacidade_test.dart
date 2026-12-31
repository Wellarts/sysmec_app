import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:sysmec/core/config/env.dart';
import 'package:sysmec/core/providers.dart';
import 'package:sysmec/features/auth/cadastro_page.dart';
import 'package:sysmec/features/conta/excluir_conta_page.dart';

void main() {
  for (final (nome, tela) in const [
    ('Criar conta', CadastroPage()),
    ('Excluir conta', ExcluirContaPage(perfil: null)),
  ]) {
    testWidgets('$nome tem o link da política; abre ou copia', (t) async {
      t.view.physicalSize = const Size(360, 1400);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      String? copiado;
      String? aberto;
      var temNavegador = true;
      const canal = MethodChannel('plugins.flutter.io/url_launcher');
      t.binding.defaultBinaryMessenger.setMockMethodCallHandler(canal,
          (c) async {
        if (temNavegador) aberto = (c.arguments as Map)['url'] as String;
        return temNavegador;
      });
      addTearDown(() => t.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(canal, null));
      t.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, (c) async {
        if (c.method == 'Clipboard.setData') {
          copiado = (c.arguments as Map)['text'] as String;
        }
        return null;
      });
      addTearDown(() => t.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null));

      await t.pumpWidget(ProviderScope(
        overrides: [
          supabaseProvider.overrideWithValue(SupabaseClient(
              'http://teste.local', 'chave',
              authOptions: const AuthClientOptions(autoRefreshToken: false))),
        ],
        child: MaterialApp(home: tela),
      ));
      await t.pumpAndSettle();
      await t.ensureVisible(find.text('Política de privacidade'));
      await t.tap(find.text('Política de privacidade'));
      await t.pumpAndSettle();
      expect(aberto, Env.urlPrivacidade);
      expect(copiado, isNull);

      temNavegador = false;
      await t.tap(find.text('Política de privacidade'));
      await t.pumpAndSettle();

      expect(copiado, Env.urlPrivacidade);
      expect(find.textContaining('foi copiado'), findsOneWidget);
      expect(t.takeException(), isNull);
    });
  }
}
