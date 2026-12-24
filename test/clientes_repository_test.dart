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
