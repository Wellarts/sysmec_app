import 'package:drift/native.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:sysmec/app/tema_modo.dart';
import 'package:sysmec/core/data/armazem.dart';
import 'package:sysmec/core/database/app_database.dart';
import 'package:sysmec/core/providers.dart';
import 'package:sysmec/core/sync/sync_engine.dart';
import 'package:sysmec/core/sync/sync_providers.dart';
import 'package:sysmec/core/util/assinatura.dart';
import 'package:sysmec/core/util/formatos.dart';
import 'package:sysmec/features/assinatura/assinatura_page.dart';
import 'package:sysmec/features/assinatura/cobranca.dart';
import 'package:sysmec/features/auth/perfil.dart';
import 'package:sysmec/features/clientes/clientes_repository.dart';
import 'package:sysmec/features/home/home_page.dart';

/// Assinatura que vence daqui a [dias], como o servidor manda.
Map<String, dynamic> _linha(int dias, {bool teste = false}) {
  final hoje = DateTime.now();
  DateTime em(int d) => DateTime(hoje.year, hoje.month, hoje.day + d);
  return {
    'id': 'a1',
    'oficina_id': 'of',
    'plano_id': 'essencial',
    'ciclo': 'mensal',
    'teste': teste,
    'valida_ate': dataSql(em(dias)),
    'suspensa_em': dataSql(em(dias + (teste ? 1 : 8))),
  };
}

void main() {
  late AppDatabase db;
  setUp(() => db = AppDatabase.forTesting(NativeDatabase.memory()));

  group('prazos', () {
    String? aviso(int dias, {bool teste = false, bool admin = true}) =>
        avisoAssinatura(Assinatura.ler(_linha(dias, teste: teste)),
            DateTime.now().copyWith(hour: 23, minute: 59),
            admin: admin);
    SituacaoAssinatura situacao(int dias, {bool teste = false}) =>
        Assinatura.ler(_linha(dias, teste: teste))!.situacao(DateTime.now());

    tearDown(() => db.close());

    test('a situação muda no mesmo dia que no servidor', () {
      expect(situacao(0), SituacaoAssinatura.emDia);
      expect(situacao(-1), SituacaoAssinatura.atrasada);
      expect(situacao(-7), SituacaoAssinatura.atrasada);
      expect(situacao(-8), SituacaoAssinatura.suspensa);
      expect(situacao(0, teste: true), SituacaoAssinatura.teste);
      expect(situacao(-1, teste: true), SituacaoAssinatura.suspensa);
    });

    test('prazo só para o admin; suspensão para todos', () {
      expect(aviso(3), isNull);
      expect(aviso(6, teste: true), isNull);
      expect(aviso(5, teste: true), contains('em 5 dias'));
      expect(aviso(0, teste: true), contains('termina hoje'));
      expect(aviso(-1), contains('em 7 dias'));
      expect(aviso(-7), contains('amanhã'));
      expect(aviso(-7, admin: false), isNull);
      expect(aviso(-8, admin: false), contains('só para consulta'));
      expect(avisoAssinatura(null, DateTime.now(), admin: true), isNull);
    });
  });

  group('gravação com a assinatura suspensa', () {
    late Armazem armazem;
    setUp(() => armazem = Armazem(db, aoMudar: () {}));
    tearDown(() => db.close());

    test('não salva nada, nem no aparelho nem na fila', () async {
      await db.gravarRegistro('assinaturas', _linha(-8));
      await expectLater(armazem.inserir('veiculos', {'id': 'v1'}),
          throwsA(isA<AssinaturaSuspensa>()));
      await expectLater(
          armazem.executar('registrar_venda', {}, registros: [
            ('vendas', {'id': 've1'})
          ]),
          throwsA(isA<AssinaturaSuspensa>()));
      await expectLater(
          ClientesRepository(db, aoMudar: () {})
              .salvar(oficinaId: 'of', nome: 'Ana'),
          throwsA(isA<AssinaturaSuspensa>()));
      expect(await armazem.obter('veiculos', 'v1'), isNull);
      expect(await armazem.obter('vendas', 've1'), isNull);
      expect(await db.select(db.clientes).get(), isEmpty);
      expect(await db.select(db.syncOutbox).get(), isEmpty);
    });

    test('ainda deixa desativar um usuário', () async {
      await db.gravarRegistro('assinaturas', _linha(-8));
      await armazem.atualizar('usuarios', 'u2', {'ativo': false});
      expect(await db.select(db.syncOutbox).get(), hasLength(1));
    });

    test('na tolerância, ou sem dados da assinatura, grava', () async {
      await armazem.inserir('veiculos', {'id': 'v1'});
      await db.gravarRegistro('assinaturas', _linha(-7));
      await armazem.inserir('veiculos', {'id': 'v2'});
      expect(await db.select(db.syncOutbox).get(), hasLength(2));
    });
  });

  group('telas', () {
    Future<void> abrir(WidgetTester t, Map<String, dynamic>? assinatura,
        {Funcao funcao = Funcao.admin,
        Size tamanho = const Size(1200, 1400),
        Object? cobranca = 'sem internet'}) async {
      t.view.physicalSize = tamanho;
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      if (assinatura != null) {
        await db.gravarRegistro('assinaturas', assinatura);
      }
      for (final (i, nome, max, mes, ano) in const [
        (1, 'Essencial', 2, 6990, 69900),
        (2, 'Profissional', 5, 11990, 119900),
      ]) {
        await db.gravarRegistro('planos', {
          'id': nome.toLowerCase(),
          'nome': nome,
          'ordem': i,
          'max_usuarios': max,
          'mensal_centavos': mes,
          'anual_centavos': ano,
        });
      }
      await db.gravarRegistro(
          'usuarios', {'id': 'u', 'nome': 'Ana', 'ativo': true});
      final cliente = SupabaseClient('http://teste.local', 'chave',
          authOptions: const AuthClientOptions(autoRefreshToken: false));
      await t.pumpWidget(ProviderScope(
        overrides: [
          prefsProvider.overrideWithValue(prefs),
          databaseProvider.overrideWithValue(db),
          supabaseProvider.overrideWithValue(cliente),
          syncEngineProvider.overrideWithValue(SyncEngine(db, cliente)),
          armazemProvider.overrideWithValue(Armazem(db, aoMudar: () {})),
          cobrancaProvider.overrideWith((ref) async => cobranca is String
              ? throw Exception(cobranca)
              : cobranca as Map<String, dynamic>?),
        ],
        child: MaterialApp(
          home: HomePage(
              perfil: Perfil(
                  id: 'u', oficinaId: 'of', nome: 'Ana', funcao: funcao)),
        ),
      ));
      await t.pumpAndSettle();
    }

    Future<void> fechar(WidgetTester t) async {
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 5));
      await db.close();
    }

    testWidgets('a faixa leva o admin à tela, com preços no computador',
        (t) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      await abrir(t, _linha(-2));
      await t.tap(find.textContaining('Assinatura vencida'));
      await t.pumpAndSettle();
      expect(find.text('Vencida'), findsOneWidget);
      expect(find.text('1 de 2 usuários ativos.'), findsOneWidget);
      expect(find.text(r'R$ 69,90 por mês'), findsOneWidget);
      expect(find.text(r'ou R$ 1.199,00 por ano'), findsOneWidget);
      expect(find.text('Contratar'), findsNothing, reason: 'sem internet');
      expect(t.takeException(), isNull);
      await fechar(t);
      debugDefaultTargetPlatformOverride = null;
    });

    const renovacao = {
      'plano_id': 'profissional',
      'ciclo': 'mensal',
      'valor_centavos': 11990,
      'cobranca': {
        'situacao': 'aguardando',
        'valor_centavos': 11990,
        'vencimento': '2027-01-20',
        'link': 'https://asaas.test/i/1',
      },
    };

    testWidgets('contratar no computador: escolhe o período e exige o documento',
        (t) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      await abrir(t, _linha(-2), cobranca: null);
      await t.tap(find.textContaining('Assinatura vencida'));
      await t.pumpAndSettle();
      expect(find.text('Renovação automática'), findsNothing);
      await t.tap(find.text('Contratar').last);
      await t.pumpAndSettle();
      expect(find.text(r'R$ 119,90 por mês.'), findsOneWidget);
      await t.tap(find.text('Anual'));
      await t.pumpAndSettle();
      expect(find.text(r'R$ 1.199,00 por ano.'), findsOneWidget);
      await t.enterText(find.byType(TextFormField).last, '11111111111');
      await t.tap(find.text('Ir para o pagamento'));
      await t.pumpAndSettle();
      expect(find.text('CPF inválido'), findsOneWidget);
      expect(t.takeException(), isNull);
      await fechar(t);
      debugDefaultTargetPlatformOverride = null;
    });

    testWidgets('renovação contratada: paga no computador', (t) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      await abrir(t, _linha(-2), cobranca: renovacao);
      await t.tap(find.textContaining('Assinatura vencida'));
      await t.pumpAndSettle();
      expect(find.text(r'Plano Profissional mensal, R$ 119,90.'), findsOneWidget);
      expect(find.textContaining('vence em 20/01/2027'), findsOneWidget);
      expect(find.text('Pagar'), findsOneWidget);
      expect(find.text('Mudar'), findsNWidgets(2));
      await fechar(t);
      debugDefaultTargetPlatformOverride = null;
    });

    test('preço e pagamento só somem na versão das lojas de celular', () {
      for (final p in [TargetPlatform.android, TargetPlatform.iOS]) {
        expect(mostraPrecos(p), isTrue);
        expect(mostraPrecos(p, loja: true), isFalse);
      }
      expect(mostraPrecos(TargetPlatform.windows, loja: true), isTrue);
    });

    testWidgets('contratar no celular cabe na tela', (t) async {
      await abrir(t, _linha(-8),
          tamanho: const Size(360, 640), cobranca: null);
      await t.tap(find.textContaining('Assinatura suspensa'));
      await t.pumpAndSettle();
      await t.scrollUntilVisible(find.text('Contratar').first, 200,
          scrollable: find.byType(Scrollable).first);
      await t.ensureVisible(find.text('Contratar').first);
      await t.pumpAndSettle();
      await t.tap(find.text('Contratar').first);
      await t.pumpAndSettle();
      expect(find.text(r'R$ 69,90 por mês.'), findsOneWidget);
      expect(find.text('Ir para o pagamento').hitTestable(), findsOneWidget);
      expect(t.takeException(), isNull);
      await fechar(t);
    });

    for (final tamanho in const [Size(360, 740), Size(1100, 700)]) {
      testWidgets('menu: política de privacidade ($tamanho)', (t) async {
        final abertos = <String>[];
        const canal = MethodChannel('plugins.flutter.io/url_launcher');
        t.binding.defaultBinaryMessenger.setMockMethodCallHandler(canal,
            (c) async {
          abertos.add((c.arguments as Map)['url'] as String);
          return true;
        });
        addTearDown(() => t.binding.defaultBinaryMessenger
            .setMockMethodCallHandler(canal, null));
        // A fonte dos testes é bem mais larga que a real e não cabe na gaveta.
        t.platformDispatcher.textScaleFactorTestValue = 0.6;
        addTearDown(t.platformDispatcher.clearAllTestValues);
        await abrir(t, _linha(30), tamanho: tamanho);
        final link = find.text(
            tamanho.width < 840 ? 'Política de privacidade' : 'Privacidade');
        if (tamanho.width < 840) {
          await t.tap(find.text('Menu'));
          await t.pumpAndSettle();
          await t.scrollUntilVisible(link, 200,
              scrollable: find.descendant(
                  of: find.byType(NavigationDrawer),
                  matching: find.byType(Scrollable)));
        }
        await t.tap(link);
        await t.pumpAndSettle();
        expect(abertos,
            ['https://sysmec.wsys-app.com.br/site/privacidade.html']);
        expect(t.takeException(), isNull);
        await fechar(t);
      });
    }

    testWidgets('renovação no celular: abre a página de pagamento', (t) async {
      final abertos = <String>[];
      const canal = MethodChannel('plugins.flutter.io/url_launcher');
      t.binding.defaultBinaryMessenger.setMockMethodCallHandler(canal,
          (c) async {
        abertos.add((c.arguments as Map)['url'] as String);
        return true;
      });
      addTearDown(() => t.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(canal, null));
      await abrir(t, _linha(-8),
          tamanho: const Size(360, 800), cobranca: renovacao);
      await t.tap(find.textContaining('Assinatura suspensa'));
      await t.pumpAndSettle();
      expect(find.text('Cancelar renovação'), findsOneWidget);
      expect(find.text(r'Plano Profissional mensal, R$ 119,90.'), findsOneWidget);
      await t.tap(find.text('Pagar'));
      await t.pumpAndSettle();
      expect(abertos, ['https://asaas.test/i/1']);
      expect(t.takeException(), isNull);
      await fechar(t);
    });

    testWidgets('no celular, sem internet: preços e contato, sem contratar', (t) async {
      await abrir(t, _linha(-8), tamanho: const Size(360, 800));
      await t.tap(find.textContaining('Assinatura suspensa'));
      await t.pumpAndSettle();
      expect(find.text('Suspensa'), findsOneWidget);
      expect(find.text(r'R$ 69,90 por mês'), findsOneWidget);
      expect(find.text('Contratar'), findsNothing);

      String? copiado;
      t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform, (c) async {
        if (c.method == 'Clipboard.setData') {
          copiado = (c.arguments as Map)['text'] as String;
        }
        return null;
      });
      addTearDown(() => t.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null));
      await t.scrollUntilVisible(find.byTooltip('Copiar e-mail'), 200,
          scrollable: find.byType(Scrollable).first);
      await t.tap(find.byTooltip('Copiar e-mail'));
      await t.pumpAndSettle();
      expect(copiado, 'sysmecapp@gmail.com');
      // Sem programa de e-mail (como aqui, no teste), o botão copia o endereço.
      copiado = null;
      await t.tap(find.text('sysmecapp@gmail.com'));
      // A recusa vem de fora do relógio simulado do teste.
      await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 300)));
      await t.pumpAndSettle();
      expect(copiado, 'sysmecapp@gmail.com');
      expect(t.takeException(), isNull);
      await fechar(t);
    });

    testWidgets('o mecânico só vê a suspensão, sem a tela', (t) async {
      await abrir(t, _linha(-8), funcao: Funcao.mecanico);
      expect(find.textContaining('Fale com o administrador'), findsOneWidget);
      expect(find.text('Assinatura'), findsNothing);
      await fechar(t);
    });

    testWidgets('sem dados da assinatura o app abre normal', (t) async {
      await abrir(t, null);
      expect(find.textContaining('consulta'), findsNothing);
      await t.tap(find.text('Assinatura').first);
      await t.pumpAndSettle();
      expect(find.textContaining('ainda não chegaram'), findsOneWidget);
      await fechar(t);
    });
  });
}
