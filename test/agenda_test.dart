import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sysmec/core/data/armazem.dart';
import 'package:sysmec/core/database/app_database.dart';
import 'package:sysmec/core/providers.dart';
import 'package:sysmec/core/sync/status_sync.dart';
import 'package:sysmec/core/sync/sync_providers.dart';
import 'package:sysmec/core/util/agenda.dart';
import 'package:sysmec/core/util/json.dart';
import 'package:sysmec/core/util/revisao.dart';
import 'package:sysmec/features/agenda/agenda_dados.dart';
import 'package:sysmec/features/agenda/agenda_page.dart';
import 'package:sysmec/features/agenda/agendamento_form_page.dart';
import 'package:sysmec/features/agenda/agendamento_page.dart';
import 'package:sysmec/features/agenda/lembretes_page.dart';
import 'package:sysmec/features/auth/perfil.dart';
import 'package:sysmec/features/clientes/clientes_repository.dart';
import 'package:sysmec/features/home/modulos.dart';
import 'package:sysmec/features/ordens_servico/os_form_page.dart';

Json _ag(String id, DateTime inicio,
        {String status = 'agendado',
        String? mecanico = 'm1',
        int duracao = 60,
        String? lembrete}) =>
    {
      'id': id,
      'oficina_id': 'of',
      'cliente_id': 'c1',
      'veiculo_id': 'v1',
      'mecanico_id': mecanico,
      'inicio': inicio.toUtc().toIso8601String(),
      'duracao_minutos': duracao,
      'servico': 'Serviço $id',
      'observacao': 'Só da oficina',
      'status': status,
      'lembrete_em': lembrete,
    };

Perfil _perfil(Funcao f) =>
    Perfil(id: 'u1', oficinaId: 'of', nome: 'Ana', funcao: f);

void main() {
  group('regras', () {
    final dia = DateTime(2027, 1, 5);
    DateTime as(int h, [int m = 0]) => DateTime(2027, 1, 5, h, m);
    List<String> ids(List<Json> l) => [for (final a in l) a.str('id')];

    test('mostra só o dia pedido, por horário', () {
      final todos = [
        _ag('tarde', as(14)),
        _ag('cedo', as(8), status: 'cancelado'),
        _ag('noite', as(23, 59)),
        _ag('outro', DateTime(2027, 1, 6)),
      ];
      expect(ids(agendamentosDoDia(todos, dia)), ['cedo', 'tarde', 'noite']);
      expect(ids(agendadosPara(todos, dia)), ['tarde', 'noite']);
      expect(diaSeguinte(DateTime(2026, 12, 31, 15)), DateTime(2027));
    });

    test('conflito só com o mesmo mecânico e horário que se cruza', () {
      final todos = [
        _ag('a', as(9)),
        _ag('cancelado', as(9), status: 'cancelado'),
        _ag('outro', as(9), mecanico: 'm2'),
        _ag('sem', as(9), mecanico: null),
      ];
      List<String> c(DateTime inicio, int duracao,
              {String? mecanico = 'm1', String? exceto}) =>
          ids(conflitosDeHorario(todos,
              mecanicoId: mecanico,
              inicio: inicio,
              duracao: duracao,
              exceto: exceto));
      expect(c(as(9, 30), 30), ['a']);
      expect(c(as(8), 240), ['a']);
      expect(c(as(8), 60), isEmpty, reason: 'termina quando o outro começa');
      expect(c(as(10), 60), isEmpty);
      expect(c(as(9), 60, exceto: 'a'), isEmpty);
      expect(c(as(9), 60, mecanico: null), isEmpty);
    });

    test('lembretes de amanhã: só os de pé e ainda não avisados', () {
      final todos = [
        _ag('falta', as(9)),
        _ag('avisado', as(10), lembrete: '2027-01-04T12:00:00Z'),
        _ag('cancelado', as(11), status: 'cancelado'),
        _ag('hoje', DateTime(2027, 1, 4, 18)),
      ];
      expect(ids(lembretesPendentes(todos, DateTime(2027, 1, 4, 23))),
          ['falta']);
    });

    test('textos', () {
      expect([30, 60, 90, 480].map(rotuloDuracao),
          ['30 min', '1 h', '1 h 30 min', '8 h']);
      final agora = DateTime(2027, 1, 4, 20);
      expect(rotuloDia(agora, agora), 'Hoje, 04/01/2027');
      expect(rotuloDia(dia, agora), 'Amanhã, 05/01/2027');
      expect(rotuloDia(DateTime(2027, 1, 6), agora), 'quarta, 06/01/2027');
      expect(
          mensagemAgendamento(
              cliente: 'Marcos Lima',
              oficina: 'Oficina X',
              veiculo: 'Gol (ABC1D23)',
              inicio: as(9),
              servico: 'Troca de óleo'),
          'Olá, Marcos! Aqui é da Oficina X. Lembrando do seu horário em '
          '05/01/2027 às 09:00, para o veículo Gol (ABC1D23).\n'
          'Serviço: Troca de óleo.\n'
          'Podemos confirmar? Se precisar remarcar, é só avisar.');
    });

    test('todas as funções têm a Agenda, e ela sincroniza', () {
      for (final f in Funcao.values) {
        expect(modulosPara(f).map((m) => m.titulo), contains('Agenda'));
        expect(tabelasDaFuncao(f), contains('agendamentos'));
      }
      expect(rotulosTabela['agendamentos'], 'Agendamento');
    });

    test('o administrador entende a alteração de um usuário desativado', () {
      final linhas = resumoAlteracao({
        'operacao': 'insert',
        'dados': _ag('x', as(9)),
      }, const {'c1': 'Marcos', 'v1': 'Gol', 'm1': 'Rafael'});
      expect(
          linhas,
          containsAll([
            'Situação: Agendado',
            'Data e hora: 05/01/2027 09:00',
            'Cliente: Marcos',
          ]));
    });
  });

  group('telas', () {
    late AppDatabase db;
    late List<String> mensagens;
    late bool whatsappAbre;
    final h = DateTime.now();
    final hoje = DateTime(h.year, h.month, h.day, 9);
    final amanha = DateTime(h.year, h.month, h.day + 1, 9);

    Future<void> abrir(WidgetTester tester, Widget tela,
        {List<Json> agenda = const [], List<Json> parametros = const []}) async {
      mensagens = [];
      whatsappAbre = true;
      tester.view.physicalSize = const Size(900, 3000);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      db = AppDatabase.forTesting(NativeDatabase.memory());
      final armazem = Armazem(db, aoMudar: () {});
      await db.into(db.clientes).insert(ClientesCompanion.insert(
          id: 'c1', oficinaId: 'of', nome: 'Marcos Lima'));
      await db.gravarRegistro('oficinas', {'id': 'of', 'nome': 'Oficina X'});
      await db.gravarRegistro('veiculos', {
        'id': 'v1',
        'cliente_id': 'c1',
        'tipo': 'carro',
        'modelo': 'Gol'
      });
      await db.gravarRegistro('mecanicos',
          {'id': 'm1', 'nome': 'Rafael', 'ativo': true, 'usuario_id': 'u1'});
      await db.gravarRegistro(
          'mecanicos', {'id': 'm2', 'nome': 'Bianca', 'ativo': true});
      for (final a in agenda) {
        await db.gravarRegistro('agendamentos', a);
      }
      for (final p in parametros) {
        await db.gravarRegistro('parametros', p);
      }
      await tester.pumpWidget(ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          armazemProvider.overrideWithValue(armazem),
          clientesRepositoryProvider
              .overrideWithValue(ClientesRepository(db, aoMudar: () {})),
          whatsappProvider.overrideWithValue(
              ({String? telefone, required String texto}) async {
            mensagens.add(texto);
            return whatsappAbre;
          }),
        ],
        child: MaterialApp(
          locale: const Locale('pt', 'BR'),
          supportedLocales: const [Locale('pt', 'BR')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          home: tela,
        ),
      ));
      await tester.pumpAndSettle();
    }

    Future<void> fechar(WidgetTester tester) async {
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
      await db.close();
    }

    Future<List<(String, String, Json)>> fila() async => [
          for (final i in await db.select(db.syncOutbox).get())
            (i.tabela, i.operacao, jsonDecode(i.payload) as Json)
        ];

    Future<void> tocar(WidgetTester tester, String texto) async {
      await tester.tap(find.text(texto).last, warnIfMissed: false);
      await tester.pumpAndSettle();
    }

    testWidgets('agenda sem internet e mostra no dia certo', (tester) async {
      await abrir(tester, AgendaPage(perfil: _perfil(Funcao.atendente)));
      expect(find.text('Nenhum agendamento neste dia'), findsOneWidget);
      await tester.tap(find.byTooltip('Próximo dia'));
      await tester.pumpAndSettle();
      await tocar(tester, 'Agendar');
      await tocar(tester, 'Agendar'); // sem preencher
      expect(await fila(), isEmpty);
      await tocar(tester, 'Cliente');
      await tocar(tester, 'Marcos Lima');
      await tocar(tester, 'Veículo');
      await tocar(tester, 'Gol');
      await tester.enterText(
          find.widgetWithText(TextFormField, 'Serviço'), ' Revisão ');
      await tocar(tester, 'Agendar');

      final (tabela, operacao, dados) = (await fila()).single;
      expect((tabela, operacao), ('agendamentos', 'insert'));
      expect(dados['oficina_id'], 'of');
      expect(dados['servico'], 'Revisão');
      expect(dados['duracao_minutos'], 60);
      expect(DateTime.parse(dados['inicio'] as String).toLocal(),
          DateTime(amanha.year, amanha.month, amanha.day, 8));
      expect(find.text('08:00 às 09:00 · Marcos Lima'), findsOneWidget);
      expect(find.text('Lembretes de amanhã: 1 para enviar'), findsOneWidget);
      await fechar(tester);
    });

    testWidgets('mecânico só vê os dele e não altera', (tester) async {
      await abrir(tester, AgendaPage(perfil: _perfil(Funcao.mecanico)),
          agenda: [
            _ag('meu', hoje),
            _ag('alheio', hoje, mecanico: 'm2'),
            _ag('amanha', amanha),
          ]);
      expect(find.text('Serviço meu'), findsOneWidget);
      expect(find.text('Serviço alheio'), findsNothing);
      expect(find.text('Agendar'), findsNothing);
      expect(find.textContaining('Lembretes'), findsNothing);
      await tocar(tester, 'Serviço meu');
      expect(find.text('Só da oficina'), findsOneWidget);
      expect(find.byType(OutlinedButton), findsNothing);
      expect(find.byType(FilledButton), findsNothing);
      await fechar(tester);
    });

    Widget detalhe() => AgendamentoPage(
        perfil: _perfil(Funcao.admin), agendamentoId: 'a');

    testWidgets('um toque abre a OS e conclui o agendamento', (tester) async {
      await abrir(tester, detalhe(), agenda: [_ag('a', hoje)]);
      await tester.tap(find.text('Abrir OS'));
      await tester.tap(find.text('Abrir OS'), warnIfMissed: false);
      await tester.pumpAndSettle();
      final f = await fila();
      expect(f.map((i) => (i.$1, i.$2)),
          [('ordens_servico', 'insert'), ('agendamentos', 'update')]);
      final os = f.first.$3;
      expect((os['cliente_id'], os['veiculo_id'], os['mecanico_responsavel_id']),
          ('c1', 'v1', 'm1'));
      expect(os['defeito_relatado'], 'Serviço a',
          reason: 'a observação da oficina não vai para o cliente');
      expect((f.last.$3['status'], f.last.$3['os_id']), ('concluido', os['id']));
      await fechar(tester);
    });

    testWidgets('com medidor obrigatório, a OS passa pelo formulário',
        (tester) async {
      await abrir(tester, detalhe(), agenda: [
        _ag('a', hoje)
      ], parametros: [
        {'id': 'p', 'chave': 'os.exigir_medidor_entrada', 'valor': 'true'}
      ]);
      await tocar(tester, 'Abrir OS');
      expect(find.byType(OsFormPage), findsOneWidget);
      expect(await fila(), isEmpty);
      await tester.enterText(
          find.widgetWithText(TextFormField, 'Medidor na entrada (km ou horas)'),
          '45000');
      await tocar(tester, 'Abrir OS');
      final f = await fila();
      expect(f.map((i) => i.$1), ['ordens_servico', 'agendamentos']);
      expect(f.first.$3['medidor_entrada'], 45000);
      expect(f.last.$3['os_id'], f.first.$3['id']);
      await fechar(tester);
    });

    testWidgets('cancela com motivo e encerra as ações', (tester) async {
      await abrir(tester, detalhe(), agenda: [_ag('a', hoje)]);
      await tocar(tester, 'Cancelar agendamento');
      await tester.enterText(find.byType(TextField), 'Viajou');
      await tocar(tester, 'Cancelar agendamento');
      final dados = (await fila()).single.$3;
      expect((dados['status'], dados['motivo_cancelamento']),
          ('cancelado', 'Viajou'));
      expect(find.text('Viajou'), findsOneWidget);
      expect(find.text('Abrir OS'), findsNothing);
      await fechar(tester);
    });

    testWidgets('conclui sem OS', (tester) async {
      await abrir(tester, detalhe(), agenda: [_ag('a', hoje)]);
      await tocar(tester, 'Concluir sem OS');
      await tocar(tester, 'Concluir');
      final dados = (await fila()).single.$3;
      expect(dados['status'], 'concluido');
      expect(dados.containsKey('os_id'), isFalse);
      await fechar(tester);
    });

    testWidgets('remarcar envia só o horário e pede novo lembrete',
        (tester) async {
      final a = _ag('a', amanha, lembrete: '2027-01-04T12:00:00Z');
      // Como o servidor escreve a hora.
      a['inicio'] = (a['inicio'] as String).replaceFirst('.000Z', '+00:00');
      await abrir(tester,
          AgendamentoFormPage(perfil: _perfil(Funcao.admin), agendamento: a),
          agenda: [a]);
      await tocar(tester, 'Salvar');
      expect(await fila(), isEmpty, reason: 'nada mudou');
      await fechar(tester);

      await abrir(tester,
          AgendamentoFormPage(perfil: _perfil(Funcao.admin), agendamento: a),
          agenda: [a]);
      await tocar(tester, 'Hora');
      await tester.tap(find.byIcon(Icons.keyboard_outlined));
      await tester.pumpAndSettle();
      final campos = find.descendant(
          of: find.byType(Dialog), matching: find.byType(TextField));
      await tester.enterText(campos.first, '14');
      await tester.enterText(campos.last, '30');
      await tocar(tester, 'OK');
      await tocar(tester, 'Salvar');
      final dados = (await fila()).single.$3;
      expect(dados.keys.toSet(), {'inicio', 'lembrete_em'});
      expect(dados['lembrete_em'], isNull);
      expect(DateTime.parse(dados['inicio'] as String).toLocal(),
          DateTime(amanha.year, amanha.month, amanha.day, 14, 30));
      await fechar(tester);
    });

    testWidgets('horário ocupado avisa, mas deixa salvar', (tester) async {
      final a = _ag('a', amanha);
      await abrir(tester,
          AgendamentoFormPage(perfil: _perfil(Funcao.admin), agendamento: a),
          agenda: [a, _ag('b', amanha)]);
      expect(find.textContaining('já tem um serviço das 09:00 às 10:00'),
          findsOneWidget);
      await tester.enterText(
          find.widgetWithText(TextFormField, 'Serviço'), 'Freio');
      await tocar(tester, 'Salvar');
      expect(await fila(), isEmpty);
      await tocar(tester, 'Salvar mesmo assim');
      expect((await fila()).single.$3, {'servico': 'Freio'});
      await fechar(tester);
    });

    testWidgets('lembrete só fica marcado se o WhatsApp abriu', (tester) async {
      await abrir(tester, LembretesPage(perfil: _perfil(Funcao.atendente)),
          agenda: [_ag('a', amanha), _ag('hoje', hoje)]);
      whatsappAbre = false;
      await tocar(tester, 'Lembrar no WhatsApp');
      expect(await fila(), isEmpty);
      whatsappAbre = true;
      await tocar(tester, 'Lembrar no WhatsApp');
      expect(mensagens.last, startsWith('Olá, Marcos! Aqui é da Oficina X.'));
      expect((await fila()).single.$3.keys, ['lembrete_em']);
      expect(find.text('Cliente lembrado'), findsOneWidget);
      expect(find.text('Enviar de novo'), findsOneWidget);
      await fechar(tester);
    });
  });
}
