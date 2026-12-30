// Gera as imagens das telas para o site e para a Microsoft Store, a partir das
// telas reais do app com dados fictícios. Não usa internet nem o Supabase.
//
//   flutter test tool/capturas_test.dart
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:sysmec/app/tema.dart';
import 'package:sysmec/app/tema_modo.dart';
import 'package:sysmec/core/data/armazem.dart';
import 'package:sysmec/core/database/app_database.dart';
import 'package:sysmec/core/providers.dart';
import 'package:sysmec/core/sync/sync_engine.dart';
import 'package:sysmec/core/sync/sync_providers.dart';
import 'package:sysmec/core/util/formatos.dart';
import 'package:sysmec/features/auth/perfil.dart';
import 'package:sysmec/features/home/home_page.dart';

const _perfil =
    Perfil(id: 'u1', oficinaId: 'of', nome: 'Helena Duarte', funcao: Funcao.admin);
final _tela = GlobalKey();

DateTime _dia(int atras) {
  final h = DateTime.now();
  return DateTime(h.year, h.month, h.day - atras, 9 + atras % 7);
}

Future<void> _fontes() async {
  final manifesto =
      jsonDecode(await rootBundle.loadString('FontManifest.json')) as List;
  for (final f in manifesto) {
    final fonte = FontLoader(f['family'] as String);
    for (final a in f['fonts'] as List) {
      fonte.addFont(rootBundle.load(a['asset'] as String));
    }
    await fonte.load();
  }
}

Future<void> _dados(AppDatabase db) async {
  Future<void> g(String tabela, Map<String, dynamic> d) =>
      db.gravarRegistro(tabela, d);
  await g('oficinas', {'id': 'of', 'nome': 'Oficina Exemplo'});
  await g('usuarios', {'id': 'u1', 'nome': 'Helena Duarte', 'ativo': true});
  await g('assinaturas', {
    'id': 'a',
    'oficina_id': 'of',
    'plano_id': 'profissional',
    'ciclo': 'anual',
    'teste': false,
    'valida_ate': dataSql(_dia(-300)),
    'suspensa_em': dataSql(_dia(-308)),
  });
  await g('mecanicos', {'id': 'm1', 'nome': 'Rafael Lima', 'ativo': true});
  await g('mecanicos', {'id': 'm2', 'nome': 'Bianca Souza', 'ativo': true});
  await g('contas_financeiras',
      {'id': 'cx', 'nome': 'Caixa', 'tipo': 'caixa', 'ativa': true});
  await g('contas_financeiras',
      {'id': 'bk', 'nome': 'Banco', 'tipo': 'banco', 'ativa': true});

  for (final (id, nome, codigo, preco, estoque, minimo) in const [
    ('p1', 'Pastilha de freio dianteira', 'PAS-001', 12000, 12, 4),
    ('p2', 'Óleo 5W30 sintético 1 L', 'OLE-530', 4800, 36, 12),
    ('p3', 'Filtro de óleo', 'FIL-010', 3500, 18, 6),
    ('p4', 'Kit relação para moto', 'KIT-125', 18900, 2, 3),
    ('p5', 'Câmara de ar aro 29', 'CAM-029', 2900, 15, 5),
    ('p6', 'Vela de ignição', 'VEL-007', 2500, 24, 8),
    ('p7', 'Bateria 60 Ah', 'BAT-060', 48900, 3, 2),
    ('p8', 'Corrente de bicicleta 9V', 'COR-009', 8900, 7, 3),
  ]) {
    await g('pecas', {
      'id': id,
      'nome': nome,
      'codigo': codigo,
      'sku': codigo,
      'unidade': 'un',
      'preco_venda_centavos': preco,
      'estoque_atual': estoque,
      'estoque_reservado': 0,
      'estoque_minimo': minimo,
      'ativo': true,
      'ativa': true,
    });
  }

  for (final (i, cliente, tipo, marca, modelo, placa, status, servico, mao, peca)
      in const [
    (1, 'Marcos Almeida', 'carro', 'Fiat', 'Argo', 'EXE1A23', 'em_andamento', 'Troca das pastilhas de freio', 15000, 'p1'),
    (2, 'Júlia Ferraz', 'moto', 'Honda', 'CG 160', 'EXE2B34', 'aguardando_peca', 'Troca da relação', 9000, 'p4'),
    (3, 'Otávio Nunes', 'bicicleta', 'Caloi', 'Elite', null, 'orcamento', 'Revisão geral', 12000, 'p5'),
    (4, 'Renata Prado', 'carro', 'Chevrolet', 'Onix', 'EXE4D56', 'aprovada', 'Troca de óleo e filtro', 6000, 'p3'),
    (5, 'Diego Martins', 'carro', 'Volkswagen', 'Gol', 'EXE5E67', 'concluida', 'Troca da bateria', 5000, 'p7'),
    (6, 'Lívia Rocha', 'eletrico', 'Exemplo', 'Scooter E1', null, 'entregue', 'Regulagem dos freios', 8000, 'p6'),
    (7, 'Paulo Teles', 'carro', 'Toyota', 'Corolla', 'EXE7G89', 'entregue', 'Alinhamento e balanceamento', 18000, 'p2'),
    (8, 'Sara Brito', 'bicicleta', 'Sense', 'One', null, 'entregue', 'Troca da corrente', 5000, 'p8'),
  ]) {
    await db.into(db.clientes).insert(ClientesCompanion.insert(
        id: 'c$i',
        oficinaId: 'of',
        nome: cliente,
        telefone: Value('(87) 90000-000$i'),
        whatsapp: Value('(87) 90000-000$i')));
    await g('veiculos', {
      'id': 'v$i',
      'cliente_id': 'c$i',
      'tipo': tipo,
      'marca': marca,
      'modelo': modelo,
      'identificador': placa,
    });
    final criada = _dia(i ~/ 2).toUtc().toIso8601String();
    final pronta = status == 'concluida' || status == 'entregue';
    final precoPeca = (await db.obterRegistro('pecas', peca))!;
    final total = mao + (precoPeca['preco_venda_centavos'] as int);
    await g('ordens_servico', {
      'id': 'o$i',
      'numero': 49 - i,
      'cliente_id': 'c$i',
      'veiculo_id': 'v$i',
      'mecanico_responsavel_id': i.isOdd ? 'm1' : 'm2',
      'status': status,
      'defeito_relatado': i == 1 ? 'Barulho ao frear' : servico,
      'laudo': i == 1 ? 'Pastilhas dianteiras gastas. Discos em bom estado.' : null,
      'medidor_entrada': tipo == 'bicicleta' ? null : 45200,
      'desconto_centavos': 0,
      'total_centavos': total,
      'created_at': criada,
      'concluida_em': pronta ? _dia(i - 5).toUtc().toIso8601String() : null,
    });
    await g('os_itens', {
      'id': 's$i',
      'os_id': 'o$i',
      'tipo': 'servico',
      'descricao': servico,
      'quantidade': 1,
      'valor_unitario_centavos': mao,
      'desconto_centavos': 0,
      'mecanico_id': i.isOdd ? 'm1' : 'm2',
    });
    await g('os_itens', {
      'id': 'q$i',
      'os_id': 'o$i',
      'tipo': 'peca',
      'peca_id': peca,
      'descricao': precoPeca['nome'],
      'quantidade': 1,
      'valor_unitario_centavos': precoPeca['preco_venda_centavos'],
      'desconto_centavos': 0,
    });
  }

  for (final (i, dias, hora, minutos, cliente, servico, status, lembrado) in const [
    (1, 0, 8, 60, 4, 'Troca de óleo e filtro', 'concluido', true),
    (2, 0, 10, 90, 1, 'Revisão dos freios', 'agendado', true),
    (3, 0, 14, 60, 2, 'Ajuste da relação', 'agendado', true),
    (4, 0, 16, 120, 7, 'Alinhamento e balanceamento', 'agendado', false),
    (5, 1, 8, 60, 5, 'Teste da bateria', 'agendado', true),
    (6, 1, 9, 120, 3, 'Revisão geral', 'agendado', false),
    (7, 1, 14, 60, 8, 'Regulagem do câmbio', 'agendado', false),
  ]) {
    final h = DateTime.now();
    await g('agendamentos', {
      'id': 'g$i',
      'oficina_id': 'of',
      'cliente_id': 'c$cliente',
      'veiculo_id': 'v$cliente',
      'mecanico_id': cliente.isOdd ? 'm1' : 'm2',
      'inicio': DateTime(h.year, h.month, h.day + dias, hora)
          .toUtc()
          .toIso8601String(),
      'duracao_minutos': minutos,
      'servico': servico,
      'status': status,
      'lembrete_em': lembrado
          ? DateTime(h.year, h.month, h.day + dias - 1, 9)
              .toUtc()
              .toIso8601String()
          : null,
    });
  }

  var n = 0;
  Future<void> lanc(int atras, String tipo, String categoria, int valor,
      String descricao, String conta) async {
    final id = 'l${n++}';
    final dia = dataSql(_dia(atras));
    final entrada = tipo == 'entrada';
    await g('lancamentos', {
      'id': id,
      'conta_id': conta,
      'tipo': tipo,
      'categoria': categoria,
      'valor_centavos': valor,
      'descricao': descricao,
      'origem': entrada ? 'recebimento' : 'pagamento',
      'data_prevista': dia,
      'data_realizada': dia,
      'created_at': _dia(atras).toUtc().toIso8601String(),
    });
    await g(entrada ? 'recebimentos' : 'pagamentos', {
      'id': id,
      'status': entrada ? 'recebido' : 'pago',
      'descricao': descricao,
      'forma': 'pix',
      'conta_id': conta,
      'valor_centavos': valor,
      entrada ? 'data_recebimento' : 'data_pagamento': dia,
    });
  }

  for (final (atras, tipo, categoria, valor, descricao, conta) in const [
    (0, 'entrada', 'servicos', 53900, 'OS #44 · Diego Martins', 'bk'),
    (0, 'entrada', 'vendas_balcao', 9600, 'Venda de balcão', 'cx'),
    (0, 'saida', 'Fornecedores', 28000, 'Compra de peças', 'bk'),
    (1, 'entrada', 'servicos', 10500, 'OS #43 · Lívia Rocha', 'bk'),
    (1, 'entrada', 'vendas_balcao', 23700, 'Venda de balcão', 'cx'),
    (2, 'entrada', 'servicos', 22800, 'OS #42 · Paulo Teles', 'bk'),
    (2, 'saida', 'Energia', 18750, 'Conta de energia', 'bk'),
    (3, 'entrada', 'servicos', 13900, 'OS #41 · Sara Brito', 'cx'),
    (4, 'entrada', 'servicos', 64500, 'OS #40 · Marcos Almeida', 'bk'),
    (5, 'entrada', 'vendas_balcao', 18900, 'Venda de balcão', 'bk'),
    (6, 'entrada', 'servicos', 41200, 'OS #39 · Renata Prado', 'bk'),
  ]) {
    await lanc(atras, tipo, categoria, valor, descricao, conta);
  }
}

void main() {
  testWidgets('capturas', (t) async {
    debugDisableShadows = false;
    SharedPreferences.setMockInitialValues({});
    late AppDatabase db;
    late SharedPreferences prefs;
    await t.runAsync(() async {
      await _fontes();
      prefs = await SharedPreferences.getInstance();
    });
    db = AppDatabase.forTesting(NativeDatabase.memory());
    await _dados(db);
    final servidor = SupabaseClient('http://teste.local', 'chave',
        authOptions: const AuthClientOptions(autoRefreshToken: false));

    Future<void> abrir(Size tamanho, double escala, Brightness tema) async {
      t.view.devicePixelRatio = escala;
      t.view.physicalSize = tamanho * escala;
      // Desmonta a tela anterior: a chave global manteria a página aberta.
      await t.pumpWidget(const SizedBox());
      await t.pumpWidget(ProviderScope(
        key: UniqueKey(),
        overrides: [
          prefsProvider.overrideWithValue(prefs),
          databaseProvider.overrideWithValue(db),
          supabaseProvider.overrideWithValue(servidor),
          syncEngineProvider.overrideWithValue(SyncEngine(db, servidor)),
          armazemProvider.overrideWithValue(Armazem(db, aoMudar: () {})),
        ],
        child: RepaintBoundary(
          key: _tela,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: construirTema(tema),
            locale: const Locale('pt', 'BR'),
            supportedLocales: const [Locale('pt', 'BR')],
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            home: const HomePage(perfil: _perfil),
          ),
        ),
      ));
      await t.pumpAndSettle();
    }

    Future<void> salvar(String arquivo) async {
      await t.pumpAndSettle();
      final limite =
          _tela.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      await t.runAsync(() async {
        final img = await limite.toImage(pixelRatio: t.view.devicePixelRatio);
        final png = await img.toByteData(format: ui.ImageByteFormat.png);
        File(arquivo)
          ..parent.createSync(recursive: true)
          ..writeAsBytesSync(png!.buffer.asUint8List());
      });
    }

    Future<void> modulo(String nome, {required bool celular}) async {
      var alvo = find.text(nome);
      if (celular) {
        t.state<ScaffoldState>(find.byType(Scaffold).first).openDrawer();
        await t.pumpAndSettle();
        // Só na gaveta: a tela inicial tem um atalho com o mesmo nome. Os
        // últimos itens dela só existem depois de rolar.
        final gaveta = find.byType(NavigationDrawer);
        alvo = find.descendant(of: gaveta, matching: find.text(nome));
        await t.scrollUntilVisible(alvo, 120,
            scrollable: find
                .descendant(of: gaveta, matching: find.byType(Scrollable))
                .first);
      }
      await t.ensureVisible(alvo.first);
      await t.tap(alvo.first);
      await t.pumpAndSettle();
    }

    const celular = Size(390, 800);
    const computador = Size(1280, 800);

    await abrir(celular, 2, Brightness.light);
    await salvar('build/capturas/celular_inicio.png');
    await modulo('Ordens de serviço', celular: true);
    await salvar('build/capturas/celular_os.png');
    await t.tap(find.textContaining('Marcos Almeida'));
    await salvar('build/capturas/celular_os_detalhe.png');

    await abrir(celular, 2, Brightness.light);
    await modulo('Caixa', celular: true);
    await salvar('build/capturas/celular_caixa.png');

    await abrir(celular, 2, Brightness.light);
    await modulo('Peças e estoque', celular: true);
    await salvar('build/capturas/celular_pecas.png');

    // Agenda: o dia, o agendamento, os lembretes e um agendamento novo.
    await abrir(celular, 2, Brightness.light);
    await modulo('Agenda', celular: true);
    await salvar('build/capturas/celular_agenda.png');
    await t.tap(find.textContaining('Marcos Almeida'));
    await salvar('build/capturas/celular_agenda_detalhe.png');
    await t.tap(find.byType(BackButton));
    await t.pumpAndSettle();
    await t.tap(find.textContaining('Lembretes de amanhã'));
    await salvar('build/capturas/celular_agenda_lembretes.png');
    await t.tap(find.byType(BackButton));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Próximo dia'));
    await t.pumpAndSettle();
    await t.tap(find.text('Agendar'));
    await t.pumpAndSettle();
    for (final (campo, opcao) in const [
      ('Cliente', 'Renata Prado'),
      ('Veículo', 'Chevrolet Onix (EXE4D56)'),
      ('Mecânico (opcional)', 'Bianca Souza'),
    ]) {
      await t.tap(find.text(campo));
      await t.pumpAndSettle();
      await t.tap(find.text(opcao).last);
      await t.pumpAndSettle();
    }
    await t.enterText(
        find.widgetWithText(TextFormField, 'Serviço'), 'Troca das pastilhas');
    FocusManager.instance.primaryFocus?.unfocus();
    await salvar('build/capturas/celular_agenda_novo.png');

    await abrir(celular, 2, Brightness.light);
    await modulo('Excluir conta', celular: true);
    await salvar('build/capturas/celular_excluir.png');

    for (final (tema, sufixo) in [
      (Brightness.light, ''),
      (Brightness.dark, '_escuro'),
    ]) {
      await abrir(computador, 1.5, tema);
      await salvar('build/capturas/computador_inicio$sufixo.png');
      for (final (nome, arquivo) in const [
        ('Ordens de serviço', 'os'),
        ('Agenda', 'agenda'),
        ('Peças e estoque', 'pecas'),
        ('Caixa', 'caixa'),
        ('Relatórios', 'relatorios'),
      ]) {
        await modulo(nome, celular: false);
        await salvar('build/capturas/computador_$arquivo$sufixo.png');
      }
    }

    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 5));
    await db.close();
    t.view.reset();
    debugDisableShadows = true;
  }, variant: const TargetPlatformVariant({TargetPlatform.windows}));
}
