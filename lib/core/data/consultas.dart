import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/auth/perfil.dart';
import '../../features/clientes/clientes_repository.dart';
import '../database/app_database.dart';
import '../util/calculos.dart';
import '../util/documentos.dart';
import '../util/json.dart';
import 'armazem.dart';

/// Clientes por id (vêm da tabela própria de clientes).
final clientesMapaProvider =
    StreamProvider.autoDispose<Map<String, Cliente>>((ref) {
  return ref
      .watch(clientesRepositoryProvider)
      .observar()
      .map((lista) => {for (final c in lista) c.id: c});
});

Map<String, Cliente> lerClientes(WidgetRef ref) =>
    ref.watch(clientesMapaProvider).valueOrNull ?? const <String, Cliente>{};

/// Registro da própria oficina (nome, documento, telefone, endereço), se já sincronizado.
Json? lerOficina(WidgetRef ref) {
  final lista = lerTabela(ref, 'oficinas');
  return lista.isEmpty ? null : lista.first;
}

/// Parâmetro booleano da oficina (desligado enquanto não sincronizar).
bool parametroLigado(List<Json> parametros, String chave) => parametros
    .any((p) => p.str('chave') == chave && p.str('valor') == 'true');

/// Mecânico vinculado ao usuário logado (se houver).
Json? mecanicoDoUsuario(List<Json> mecanicos, Perfil perfil) {
  for (final m in mecanicos) {
    if (m.strN('usuario_id') == perfil.id) return m;
  }
  return null;
}

String rotuloVeiculo(Json? v) {
  if (v == null) return '-';
  final nome = '${v.str('marca')} ${v.str('modelo')}'.trim();
  final placa = v.strN('identificador');
  if (nome.isEmpty) return placa ?? v.str('tipo');
  return placa == null ? nome : '$nome ($placa)';
}

/// Valor de uma linha de item (OS ou venda), calculado como o banco faz.
int valorItem(Json item, {String preco = 'valor_unitario_centavos'}) =>
    totalItemCentavos(
      item.decimal('quantidade'),
      item.inteiro(preco),
      item.inteiro('desconto_centavos'),
    );

/// Total da OS calculado localmente: serviços + peças - desconto da OS.
({int servicos, int pecas, int desconto, int total}) totaisOs(
    Json os, List<Json> itens) {
  var servicos = 0;
  var pecas = 0;
  for (final i in itens) {
    if (i['deleted_at'] != null) continue;
    final v = valorItem(i);
    if (i.str('tipo') == 'peca') {
      pecas += v;
    } else {
      servicos += v;
    }
  }
  final desconto = os.inteiro('desconto_centavos');
  final total = servicos + pecas - desconto;
  return (
    servicos: servicos,
    pecas: pecas,
    desconto: desconto,
    total: total < 0 ? 0 : total
  );
}

/// Cabeçalho comum dos documentos com os dados da oficina.
({String nome, String? documento, String? telefone, String? endereco})
    dadosOficina(Json? oficina) => (
          nome: oficina?.str('nome', 'Oficina') ?? 'Oficina',
          documento: oficina?.strN('documento'),
          telefone: oficina?.strN('telefone'),
          endereco: oficina?.strN('endereco'),
        );

DocumentoComercial documentoDaOs({
  required Json os,
  required List<Json> itens,
  required List<Json> recebimentos,
  required Json? oficina,
  required String? cliente,
  required String? veiculo,
}) {
  final cab = dadosOficina(oficina);
  final totais = totaisOs(os, itens);
  final numero = os.strN('numero');
  final ativos = itens.where((i) => i['deleted_at'] == null);
  return DocumentoComercial(
    titulo: os.str('status') == 'orcamento' ? 'Orcamento' : 'Ordem de servico',
    oficina: cab.nome,
    documentoOficina: cab.documento,
    telefoneOficina: cab.telefone,
    enderecoOficina: cab.endereco,
    identificador: numero == null ? codigoCurto(os.str('id')) : '#$numero',
    data: os.data('created_at') ?? DateTime.now(),
    cliente: cliente,
    veiculo: veiculo,
    linhas: [
      for (final i in ativos)
        LinhaDoc(
          descricao: i.str('descricao'),
          quantidade: i.decimal('quantidade'),
          unitarioCentavos: i.inteiro('valor_unitario_centavos'),
          totalCentavos: valorItem(i),
        ),
    ],
    subtotalCentavos: totais.servicos + totais.pecas,
    descontoCentavos: totais.desconto,
    totalCentavos: totais.total,
    pagamentos: [
      for (final r in recebimentos.where(
          (r) => r['deleted_at'] == null && r.str('status') != 'estornado'))
        PagamentoDoc(
          r.str('forma'),
          r.inteiro('valor_centavos'),
          r.str('status') == 'recebido' ? null : 'pendente',
        ),
    ],
    observacao: os.strN('defeito_relatado'),
  );
}

/// Totais de uma venda calculados localmente (mesma conta do banco).
({int subtotal, int desconto, int total}) totaisVenda(
    Json venda, List<Json> itens) {
  var subtotal = 0;
  for (final i in itens) {
    if (i['deleted_at'] != null) continue;
    subtotal += valorItem(i, preco: 'preco_unitario_centavos');
  }
  final desconto = venda.inteiro('desconto_centavos');
  final total = subtotal - desconto;
  return (subtotal: subtotal, desconto: desconto, total: total < 0 ? 0 : total);
}
