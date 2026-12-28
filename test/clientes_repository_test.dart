import 'dart:convert';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sysmec/core/database/app_database.dart';
import 'package:sysmec/features/clientes/clientes_repository.dart';

void main() {
  late AppDatabase db;
  late ClientesRepository repo;
  var mudancas = 0;

  setUp(() {
    mudancas = 0;
    db = AppDatabase.forTesting(NativeDatabase.memory());
    repo = ClientesRepository(db, aoMudar: () => mudancas++);
  });

  tearDown(() => db.close());

  test('salvar grava no banco local e enfileira um insert', () async {
    final id =
        await repo.salvar(oficinaId: 'of1', nome: '  Maria  ', telefone: ' ');

    final clientes = await db.select(db.clientes).get();
    expect(clientes, hasLength(1));
    expect(clientes.single.id, id);
    expect(clientes.single.nome, 'Maria');
    expect(clientes.single.telefone, isNull);

    final fila = await db.select(db.syncOutbox).get();
    expect(fila, hasLength(1));
    expect(fila.single.operacao, 'insert');
    expect(fila.single.registroId, id);
    expect(fila.single.status, 'pendente');
    expect(mudancas, 1);
  });

  test('editar enfileira um update e mantém um único registro local', () async {
    final id = await repo.salvar(oficinaId: 'of1', nome: 'Maria');
    await repo.salvar(id: id, oficinaId: 'of1', nome: 'Maria Souza');

    final clientes = await db.select(db.clientes).get();
    expect(clientes, hasLength(1));
    expect(clientes.single.nome, 'Maria Souza');

    final fila = await (db.select(db.syncOutbox)
          ..orderBy([(o) => OrderingTerm.asc(o.id)]))
        .get();
    expect(fila.map((i) => i.operacao).toList(), ['insert', 'update']);
  });

  test('editar envia só o que mudou desde que a ficha foi aberta', () async {
    final id =
        await repo.salvar(oficinaId: 'of1', nome: 'João', endereco: 'Rua A, 1');
    final aberta = await db.select(db.clientes).getSingle();
    // Com a ficha aberta, chega o WhatsApp preenchido em outro aparelho.
    await (db.update(db.clientes)..where((c) => c.id.equals(id)))
        .write(const ClientesCompanion(whatsapp: Value('(87) 90000-0099')));

    await repo.salvar(
        id: id,
        antes: aberta,
        oficinaId: 'of1',
        nome: 'João',
        endereco: 'Rua B, 2');

    final local = await db.select(db.clientes).getSingle();
    expect(local.endereco, 'Rua B, 2');
    expect(local.whatsapp, '(87) 90000-0099');
    final fila = await (db.select(db.syncOutbox)
          ..orderBy([(o) => OrderingTerm.asc(o.id)]))
        .get();
    expect(jsonDecode(fila.last.payload), {'endereco': 'Rua B, 2'});
  });

  test('apagar um campo é enviado, e salvar sem mudar nada não envia',
      () async {
    final id =
        await repo.salvar(oficinaId: 'of1', nome: 'João', endereco: 'Rua A, 1');
    await repo.salvar(id: id, oficinaId: 'of1', nome: 'João', endereco: '');
    await repo.salvar(id: id, oficinaId: 'of1', nome: 'João');

    final fila = await (db.select(db.syncOutbox)
          ..orderBy([(o) => OrderingTerm.asc(o.id)]))
        .get();
    expect(fila, hasLength(2));
    expect(jsonDecode(fila.last.payload), {'endereco': null});
  });

  test('busca ignora acentos e maiúsculas, e procura no telefone', () async {
    await repo.salvar(
        oficinaId: 'of1', nome: 'Antônio', telefone: '(87) 90000-0003');
    await repo.salvar(oficinaId: 'of1', nome: 'Helena');
    Future<List<String>> buscar(String t) async =>
        [for (final c in await repo.observar(t).first) c.nome];
    expect(await buscar('antonio'), ['Antônio']);
    expect(await buscar(' HELÊNA '), ['Helena']);
    expect(await buscar('0003'), ['Antônio']);
    expect(await buscar(''), hasLength(2));
  });

  test('excluir é lógico: some da lista e enfileira deleted_at', () async {
    final id = await repo.salvar(oficinaId: 'of1', nome: 'Maria');
    await repo.excluir(id);

    expect(await repo.observar().first, isEmpty);
    expect(await db.select(db.clientes).get(), hasLength(1));

    final fila = await db.select(db.syncOutbox).get();
    expect(fila.last.operacao, 'update');
    expect(fila.last.payload, contains('deleted_at'));
  });

  test('busca filtra por nome', () async {
    await repo.salvar(oficinaId: 'of1', nome: 'Maria');
    await repo.salvar(oficinaId: 'of1', nome: 'João');

    final achados = await repo.observar('joã').first;
    expect(achados.map((c) => c.nome), ['João']);
  });

  test('limparTudo apaga dados locais e a fila', () async {
    await repo.salvar(oficinaId: 'of1', nome: 'Maria');
    await db.limparTudo();

    expect(await db.select(db.clientes).get(), isEmpty);
    expect(await db.select(db.syncOutbox).get(), isEmpty);
  });

  test('contar acompanha cadastros e exclusões', () async {
    expect(await repo.contar().first, 0);
    final id = await repo.salvar(oficinaId: 'of1', nome: 'Maria');
    await repo.salvar(oficinaId: 'of1', nome: 'João');
    expect(await repo.contar().first, 2);
    await repo.excluir(id);
    expect(await repo.contar().first, 1);
  });
}
