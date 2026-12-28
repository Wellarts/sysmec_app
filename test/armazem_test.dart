import 'dart:convert';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sysmec/core/data/armazem.dart';
import 'package:sysmec/core/database/app_database.dart';
import 'package:sysmec/core/util/json.dart';

void main() {
  late AppDatabase db;
  late Armazem armazem;
  var mudancas = 0;

  setUp(() {
    mudancas = 0;
    db = AppDatabase.forTesting(NativeDatabase.memory());
    armazem = Armazem(db, aoMudar: () => mudancas++);
  });

  tearDown(() => db.close());

  Future<List<ItemOutbox>> fila() =>
      (db.select(db.syncOutbox)..orderBy([(o) => OrderingTerm.asc(o.id)]))
          .get();

  test('inserir grava local, gera id e enfileira um insert', () async {
    final id = await armazem
        .inserir('veiculos', {'oficina_id': 'of1', 'modelo': 'Gol'});

    final registro = await armazem.obter('veiculos', id);
    expect(registro?['modelo'], 'Gol');
    expect(registro?['id'], id);

    final itens = await fila();
    expect(itens, hasLength(1));
    expect(itens.single.tabela, 'veiculos');
    expect(itens.single.operacao, 'insert');
    expect(itens.single.status, 'pendente');
    expect(mudancas, 1);
  });

  test('atualizar mescla no registro local e enfileira só as alterações',
      () async {
    final id = await armazem.inserir(
        'veiculos', {'oficina_id': 'of1', 'modelo': 'Gol', 'cor': 'Prata'});
    await armazem.atualizar('veiculos', id, {'modelo': 'Uno'});

    final registro = await armazem.obter('veiculos', id);
    expect(registro?['modelo'], 'Uno');
    expect(registro?['cor'], 'Prata');

    final itens = await fila();
    expect(itens.last.operacao, 'update');
    expect(jsonDecode(itens.last.payload), {'modelo': 'Uno'});
  });

  test('formulário envia só o que mudou, e nada se nada mudou', () async {
    final antes = {'modelo': 'Gol', 'cor': 'Prata', 'ano': 2015};
    expect(camposAlterados(antes, {'modelo': 'Gol', 'cor': null, 'ano': 2016}),
        {'cor': null, 'ano': 2016});

    final id =
        await armazem.inserir('veiculos', {'oficina_id': 'of1', ...antes});
    await armazem.atualizar('veiculos', id, camposAlterados(antes, antes));
    expect(await fila(), hasLength(1));
  });

  test('excluir é lógico: some das listas e envia deleted_at', () async {
    final id =
        await armazem.inserir('pecas', {'oficina_id': 'of1', 'nome': 'Filtro'});
    await armazem.excluir('pecas', id);

    expect(await armazem.observar('pecas').first, isEmpty);
    expect(await armazem.obter('pecas', id), isNotNull);
    expect((await fila()).last.payload, contains('deleted_at'));
  });

  test('emLote sincroniza uma única vez e mantém a ordem das operações',
      () async {
    await armazem.emLote(() async {
      final venda = await armazem
          .inserir('vendas', {'oficina_id': 'of1', 'status': 'aberta'});
      await armazem.inserir('venda_itens',
          {'oficina_id': 'of1', 'venda_id': venda, 'quantidade': 2});
      await armazem.atualizar('vendas', venda, {'status': 'concluida'});
    });

    expect(mudancas, 1);
    final itens = await fila();
    expect(itens.map((i) => '${i.tabela}:${i.operacao}').toList(), [
      'vendas:insert',
      'venda_itens:insert',
      'vendas:update',
    ]);
  });

  test('executar grava tudo local e enfileira uma única chamada', () async {
    await armazem.executar('registrar_venda', {
      'p_venda': {'id': 'v1'}
    }, registros: [
      ('vendas', {'id': 'v1', 'status': 'concluida'}),
      ('venda_itens', {'id': 'i1', 'venda_id': 'v1'}),
      ('recebimentos', {'id': 'r1', 'venda_id': 'v1'}),
    ]);

    expect((await armazem.obter('vendas', 'v1'))?['status'], 'concluida');
    expect(await armazem.obter('venda_itens', 'i1'), isNotNull);
    expect(await armazem.obter('recebimentos', 'r1'), isNotNull);
    expect(mudancas, 1);

    final item = (await fila()).single;
    expect(item.tabela, 'vendas');
    expect(item.registroId, 'v1');
    expect(item.operacao, 'rpc');
    expect(jsonDecode(item.payload), {
      'funcao': 'registrar_venda',
      'params': {
        'p_venda': {'id': 'v1'}
      },
      'registros': [
        ['vendas', 'v1'],
        ['venda_itens', 'i1'],
        ['recebimentos', 'r1'],
      ],
    });
  });

  test('atualizarLocal não enfileira nada', () async {
    final id = await armazem
        .inserir('parametros', {'oficina_id': 'of1', 'valor': 'a'});
    final antes = (await fila()).length;
    await armazem.atualizarLocal('parametros', id, {'valor': 'b'});

    expect((await armazem.obter('parametros', id))?['valor'], 'b');
    expect((await fila()).length, antes);
  });

  test('registros de tabelas diferentes não se misturam', () async {
    await armazem.inserir('pecas', {'oficina_id': 'of1', 'nome': 'Filtro'});
    await armazem.inserir('veiculos', {'oficina_id': 'of1', 'modelo': 'Gol'});

    expect(await armazem.observar('pecas').first, hasLength(1));
    expect(await armazem.observar('veiculos').first, hasLength(1));
    expect(await armazem.observar('vendas').first, isEmpty);
  });

  test('mudar de função descarta as cópias locais e mantém a fila', () async {
    final perfil = {'id': 'u1', 'oficina_id': 'o1', 'funcao': 'admin'};
    await db.atualizarPerfil(perfil);
    await db.gravarRegistro('comissoes', {'id': 'c1'});
    await db.into(db.syncEstado).insert(SyncEstadoCompanion.insert(
        chave: 'cursor:comissoes', valor: '2026-12-25T00:00:00Z'));
    await db.into(db.syncOutbox).insert(SyncOutboxCompanion.insert(
        tabela: 'pecas', registroId: 'p1', operacao: 'update', payload: '{}'));

    await db.atualizarPerfil({...perfil, 'nome': 'Outro nome'});
    expect(await db.select(db.registros).get(), hasLength(1));

    await db.atualizarPerfil({...perfil, 'funcao': 'atendente'});
    expect(await db.select(db.registros).get(), isEmpty);
    expect(
        (await db.select(db.syncEstado).get()).map((e) => e.chave), ['perfil']);
    expect(await db.select(db.syncOutbox).get(), hasLength(1));
    expect(await db.lerPerfilCache(), contains('atendente'));
  });
}
