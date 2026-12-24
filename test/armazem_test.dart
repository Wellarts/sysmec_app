import 'dart:convert';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sysmec/core/data/armazem.dart';
import 'package:sysmec/core/database/app_database.dart';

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
}
