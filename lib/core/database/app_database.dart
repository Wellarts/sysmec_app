import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';
import 'package:flutter/foundation.dart' show TargetPlatform, defaultTargetPlatform;
import 'package:path_provider/path_provider.dart';

import '../util/assinatura.dart';
import '../util/exclusao.dart';
import '../util/json.dart';

part 'app_database.g.dart';

/// Cópia local dos clientes (primeira entidade sincronizada, com tabela própria).
/// Datas vêm do servidor: created_at/updated_at nunca são enviados pelo app.
@DataClassName('Cliente')
class Clientes extends Table {
  TextColumn get id => text()();
  TextColumn get oficinaId => text()();
  TextColumn get nome => text()();
  TextColumn get telefone => text().nullable()();
  TextColumn get whatsapp => text().nullable()();
  TextColumn get documento => text().nullable()();
  TextColumn get email => text().nullable()();
  TextColumn get endereco => text().nullable()();
  TextColumn get cidade => text().nullable()();
  TextColumn get estado => text().nullable()();
  TextColumn get observacoes => text().nullable()();
  DateTimeColumn get createdAt => dateTime().nullable()();
  DateTimeColumn get updatedAt => dateTime().nullable()();
  DateTimeColumn get deletedAt => dateTime().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

/// Armazém genérico para as demais tabelas do servidor (veículos, OS, peças,
/// vendas, financeiro...). Cada linha guarda o registro inteiro como JSON; as
/// telas filtram e cruzam os dados em memória (volumes de uma oficina).
@DataClassName('RegistroLocal')
class Registros extends Table {
  TextColumn get tabela => text()();
  TextColumn get id => text()();
  TextColumn get dados => text()();
  BoolColumn get apagado => boolean().withDefault(const Constant(false))();

  @override
  Set<Column> get primaryKey => {tabela, id};
}

/// Fila de saída (outbox): toda escrita local vira uma operação aqui e é
/// enviada ao servidor na ordem em que foi feita.
@DataClassName('ItemOutbox')
class SyncOutbox extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get tabela => text()();
  TextColumn get registroId => text()();

  /// 'insert', 'update', 'rpc' (chamada a uma função do servidor) ou 'foto'
  TextColumn get operacao => text()();

  /// JSON com os campos a enviar
  TextColumn get payload => text()();

  /// 'pendente' ou 'erro' (erro de regra de negócio/permissão: não trava a fila)
  TextColumn get status => text().withDefault(const Constant('pendente'))();
  TextColumn get erro => text().nullable()();
  DateTimeColumn get criadoEm => dateTime().withDefault(currentDateAndTime)();
}

/// Guarda o cursor de cada tabela (maior updated_at já recebido) e o cache do perfil.
@DataClassName('EstadoSync')
class SyncEstado extends Table {
  TextColumn get chave => text()();
  TextColumn get valor => text()();

  @override
  Set<Column> get primaryKey => {chave};
}

/// Fotos deste aparelho, já reduzidas: as que ele tirou e as que já abriu. Assim
/// aparecem sem internet, e uma foto nova espera aqui até ser enviada.
@DataClassName('FotoLocal')
class Fotos extends Table {
  TextColumn get caminho => text()();
  BlobColumn get bytes => blob()();

  @override
  Set<Column> get primaryKey => {caminho};
}

/// No computador, a pasta padrão do Drift é a Documentos do usuário, onde o
/// arquivo pode ser apagado sem querer: ali os dados vão para a pasta interna do
/// app. No celular a pasta padrão já é interna e não pode mudar, senão quem
/// atualizar perde o que ainda não foi enviado.
bool dadosNaPastaInterna(TargetPlatform plataforma) => switch (plataforma) {
      TargetPlatform.windows || TargetPlatform.linux => true,
      _ => false,
    };

@DriftDatabase(tables: [Clientes, Registros, SyncOutbox, SyncEstado, Fotos])
class AppDatabase extends _$AppDatabase {
  AppDatabase()
      : super(driftDatabase(
          name: 'sysmec',
          native: DriftNativeOptions(
            databaseDirectory: dadosNaPastaInterna(defaultTargetPlatform)
                ? getApplicationSupportDirectory
                : getApplicationDocumentsDirectory,
          ),
        ));

  AppDatabase.forTesting(super.e);

  @override
  int get schemaVersion => 4;

  @override
  MigrationStrategy get migration => MigrationStrategy(
        onCreate: (m) => m.createAll(),
        onUpgrade: (m, de, para) async {
          if (de < 2) await m.createTable(registros);
          if (de < 3) {
            await m.addColumn(clientes, clientes.cidade);
            await m.addColumn(clientes, clientes.estado);
          }
          if (de < 4) await m.createTable(fotos);
        },
      );

  // --- armazém genérico -----------------------------------------------------

  Stream<List<Json>> observarRegistros(String tabela) {
    final consulta = select(registros)
      ..where((r) => r.tabela.equals(tabela) & r.apagado.equals(false));
    return consulta.watch().map(
          (linhas) => [for (final l in linhas) jsonDecode(l.dados) as Json],
        );
  }

  Future<Json?> obterRegistro(String tabela, String id) async {
    final linha = await (select(registros)
          ..where((r) => r.tabela.equals(tabela) & r.id.equals(id)))
        .getSingleOrNull();
    return linha == null ? null : jsonDecode(linha.dados) as Json;
  }

  Future<void> gravarRegistro(String tabela, Json dados) {
    return into(registros).insertOnConflictUpdate(
      RegistrosCompanion.insert(
        tabela: tabela,
        id: dados['id'] as String,
        dados: jsonEncode(dados),
        apagado: Value(dados['deleted_at'] != null),
      ),
    );
  }

  /// Apaga a cópia local de um registro que não existe no servidor.
  Future<void> removerLocal(String tabela, String id) => tabela == 'clientes'
      ? (delete(clientes)..where((c) => c.id.equals(id))).go()
      : (delete(registros)
            ..where((r) => r.tabela.equals(tabela) & r.id.equals(id)))
          .go();

  // --- fila de saída ------------------------------------------------------------

  /// Com a assinatura suspensa o servidor não aceita gravações, então o aparelho
  /// também não: senão o trabalho ficaria só nele. Chame dentro da transação, para
  /// desfazer a cópia local. Usuários ficam livres: o administrador pode precisar
  /// desativar alguém para caber em um plano menor.
  Future<void> exigirAssinatura(String tabela) async {
    if (tabela == 'usuarios') return;
    final linha = await (select(registros)
          ..where((r) =>
              r.tabela.equals('assinaturas') & r.apagado.equals(false))
          ..limit(1))
        .getSingleOrNull();
    final assinatura =
        Assinatura.ler(linha == null ? null : jsonDecode(linha.dados) as Json);
    if (assinatura?.situacao(DateTime.now()) == SituacaoAssinatura.suspensa) {
      throw const AssinaturaSuspensa();
    }
  }

  Future<void> descartarOutbox(int id) =>
      (delete(syncOutbox)..where((o) => o.id.equals(id))).go();

  Future<void> reenviarOutbox(int id) =>
      (update(syncOutbox)..where((o) => o.id.equals(id))).write(
        const SyncOutboxCompanion(status: Value('pendente'), erro: Value(null)),
      );

  // --- fotos --------------------------------------------------------------------

  Future<Uint8List?> obterFoto(String caminho) async =>
      (await (select(fotos)..where((f) => f.caminho.equals(caminho)))
              .getSingleOrNull())
          ?.bytes;

  Future<void> guardarFoto(String caminho, Uint8List bytes) =>
      into(fotos).insertOnConflictUpdate(
          FotosCompanion.insert(caminho: caminho, bytes: bytes));

  /// Apaga as fotos que já estão no servidor. As que esperam envio ficam.
  Future<void> _apagarFotosEnviadas() async {
    final fila = await (select(syncOutbox)
          ..where((o) => o.operacao.equals('foto')))
        .get();
    final aEnviar = [
      for (final o in fila) (jsonDecode(o.payload) as Json)['caminho'] as String
    ];
    await (delete(fotos)..where((f) => f.caminho.isNotIn(aEnviar))).go();
  }

  // --- perfil e limpeza ---------------------------------------------------------

  /// Cache do perfil do usuário (função e oficina), para abrir o app sem internet.
  Future<void> salvarPerfilCache(String json) =>
      into(syncEstado).insertOnConflictUpdate(
          SyncEstadoCompanion.insert(chave: 'perfil', valor: json));

  Future<String?> lerPerfilCache() async {
    final linha = await (select(syncEstado)
          ..where((e) => e.chave.equals('perfil')))
        .getSingleOrNull();
    return linha?.valor;
  }

  /// Guarda o perfil. Se a função ou a oficina mudou, descarta antes as cópias
  /// locais: elas podem ter dados que a nova função não vê (e, ao ganhar acesso,
  /// faltariam os antigos). A fila de envio fica; a sincronização baixa o resto.
  Future<void> atualizarPerfil(Json perfil) => transaction(() async {
        final cache = await lerPerfilCache();
        if (cache != null) {
          final antes = jsonDecode(cache) as Json;
          if (['id', 'oficina_id', 'funcao']
              .any((campo) => antes[campo] != perfil[campo])) {
            await delete(registros).go();
            await delete(clientes).go();
            await _apagarFotosEnviadas();
            await (delete(syncEstado)..where((e) => e.chave.like('cursor:%')))
                .go();
          }
        }
        await salvarPerfilCache(jsonEncode(perfil));
      });

  /// Quem perdeu o acesso não fica com dados da oficina no aparelho. Só sobra o
  /// que ainda não foi enviado, para ser entregue ao administrador.
  Future<void> limparMenosPendentes() => transaction(() async {
        await delete(registros).go();
        await delete(clientes).go();
        await delete(syncEstado).go();
        await (delete(syncOutbox)
              ..where((o) => o.status.equals('pendente').not()))
            .go();
        await _apagarFotosEnviadas();
      });

  /// A sessão caiu depois do prazo de uma exclusão marcada: a oficina já não
  /// existe. O que não foi enviado fica, para o caso de alguém ter cancelado a
  /// exclusão sem este aparelho saber; o resto a sincronização baixaria de novo.
  Future<void> limparSeOficinaExcluida() async {
    final linha = await (select(registros)
          ..where((r) =>
              r.tabela.equals('exclusoes_oficina') & r.apagado.equals(false))
          ..limit(1))
        .getSingleOrNull();
    if (linha == null) return;
    final em = exclusaoMarcada([jsonDecode(linha.dados) as Json]);
    if (em != null && !em.isAfter(DateTime.now())) await limparMenosPendentes();
  }

  /// Apaga tudo ao sair da conta: o aparelho não pode guardar dados de outra oficina.
  Future<void> limparTudo() async {
    await transaction(() async {
      for (final tabela in allTables) {
        await delete(tabela).go();
      }
    });
  }
}
