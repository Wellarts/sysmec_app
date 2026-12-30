import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:sysmec/app/tema.dart';
import 'package:sysmec/core/providers.dart';
import 'package:sysmec/features/auth/cadastro_page.dart';
import 'package:sysmec/features/auth/login_page.dart';

Future<void> abrir(WidgetTester t, Widget tela, Size tamanho,
    {double letra = 1}) async {
  t.view.physicalSize = tamanho;
  t.view.devicePixelRatio = 1;
  t.platformDispatcher.textScaleFactorTestValue = letra;
  addTearDown(t.view.reset);
  addTearDown(t.platformDispatcher.clearAllTestValues);
  await t.pumpWidget(ProviderScope(
    overrides: [
      supabaseProvider.overrideWithValue(SupabaseClient(
          'http://teste.local', 'chave',
          authOptions: const AuthClientOptions(autoRefreshToken: false))),
    ],
    child: MaterialApp(theme: construirTema(Brightness.light), home: tela),
  ));
  await t.pumpAndSettle();
}

void main() {
  const windows = TargetPlatformVariant({TargetPlatform.windows});
  const android = TargetPlatformVariant({TargetPlatform.android});

  for (final letra in [1.0, 1.3]) {
    testWidgets('no computador o cartão é retangular (letra $letra)',
        (t) async {
      await abrir(t, const LoginPage(), const Size(1280, 680), letra: letra);
      final cartao = t.getRect(find.byType(Card));
      expect(cartao.width, 1040);
      expect(cartao.width / cartao.height, greaterThan(1.5));
      expect(t.getCenter(find.text('SysMec')).dx,
          lessThan(t.getTopLeft(find.text('Bem-vindo de volta')).dx));
      expect(t.takeException(), isNull);
    }, variant: windows);
  }

  testWidgets('em tela Full HD o cartão cresce', (t) async {
    await abrir(t, const LoginPage(), const Size(1920, 1010));
    expect(t.getSize(find.byType(Card)).width, closeTo(1248, 1));
    expect(t.takeException(), isNull);
  }, variant: windows);

  testWidgets('o cadastro cabe no cartão largo e rola até o botão', (t) async {
    await abrir(t, const CadastroPage(), const Size(1280, 680));
    expect(t.getSize(find.byType(Card)).width, 1040);
    await t.ensureVisible(find.text('Criar conta e oficina'));
    expect(t.takeException(), isNull);
  }, variant: windows);

  testWidgets('mudar o tamanho da janela mantém o que foi digitado', (t) async {
    await abrir(t, const LoginPage(), const Size(1280, 680));
    await t.enterText(find.byType(TextFormField).first, 'ana@exemplo.com');
    t.view.physicalSize = const Size(700, 680);
    await t.pumpAndSettle();
    expect(t.getSize(find.byType(Card)).width, 440);
    expect(find.text('ana@exemplo.com'), findsOneWidget);
    expect(t.takeException(), isNull);
  }, variant: windows);

  for (final tamanho in const [Size(360, 740), Size(960, 440)]) {
    testWidgets('no celular nada muda ($tamanho)', (t) async {
      await abrir(t, const LoginPage(), tamanho);
      final cartao = t.getRect(find.byType(Card));
      expect(cartao.width, tamanho.width < 480 ? 320 : 440);
      expect(t.getBottomLeft(find.text('SysMec')).dy, lessThan(cartao.top));
      expect(t.takeException(), isNull);
    }, variant: android);
  }
}
