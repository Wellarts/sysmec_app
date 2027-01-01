import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/auth/perfil.dart';
import '../../features/clientes/clientes_repository.dart';
import '../database/app_database.dart';
import '../util/calculos.dart';
import '../util/documentos.dart';
import '../util/formatos.dart';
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

/// Valor de um parâmetro (null enquanto não sincronizar).
String? parametroValor(List<Json> parametros, String chave) =>
    parametros.where((p) => p.str('chave') == chave).firstOrNull?.strN('valor');

double parametroNumero(List<Json> parametros, String chave) =>
    double.tryParse(parametroValor(parametros, chave) ?? '') ?? 0;

/// Aviso quando [desconto] passa do limite do parâmetro [chave] sobre [bruto]
/// (mesma conta do banco). null se pode: o administrador não tem limite.
String? avisoDesconto(List<Json> parametros, String chave,
    {required bool admin, required int bruto, required int desconto}) {
  final limite = double.tryParse(parametroValor(parametros, chave) ?? '');
  if (admin || limite == null || desconto <= 0) return null;
  final maximo = (bruto * limite / 100 + 1e-6).floor();
  if (desconto <= maximo) return null;
  return 'Desconto acima do limite de ${formatarQuantidade(limite)}%: '
      'o máximo aqui é ${formatarMoeda(maximo)}.';
}

/// O orçamento precisa ser aprovado antes do serviço? Na dúvida, sim.
bool exigeAprovacao(List<Json> parametros) =>
    parametroValor(parametros, 'os.exigir_aprovacao_orcamento') != 'false';

/// Período sugerido para fechar as comissões [prontas] (aprovadas, ainda não
/// pagas) de um beneficiário: a semana, quinzena ou mês da mais antiga, para
/// nenhuma ficar para trás. Não passa de hoje.
({DateTime inicio, DateTime fim}) periodoFechamento(
    String? periodo, Iterable<Json> prontas,
    {DateTime? hoje}) {
  final agora = hoje ?? DateTime.now();
  final dia = DateTime(agora.year, agora.month, agora.day);
  final datas = [
    for (final c in prontas)
      if (c.data('competencia') case final d?) DateTime(d.year, d.month, d.day)
  ]..sort();
  final base = datas.firstOrNull ?? dia;
  final (inicio, fim) = switch (periodo) {
    'semanal' => (
        DateTime(base.year, base.month, base.day - base.weekday + 1),
        DateTime(base.year, base.month, base.day - base.weekday + 7),
      ),
    'quinzenal' when base.day <= 15 => (
        DateTime(base.year, base.month, 1),
        DateTime(base.year, base.month, 15),
      ),
    'quinzenal' => (
        DateTime(base.year, base.month, 16),
        DateTime(base.year, base.month + 1, 0),
      ),
    _ => (
        DateTime(base.year, base.month, 1),
        DateTime(base.year, base.month + 1, 0),
      ),
  };
  // O servidor data pelo horário universal: à noite, a comissão já é de amanhã.
  final ultima = datas.isEmpty || datas.last.isBefore(dia) ? dia : datas.last;
  return (inicio: inicio, fim: fim.isAfter(ultima) ? ultima : fim);
}

/// Formas de pagamento que a oficina aceita. O fiado tem parâmetro próprio.
List<String> formasAceitas(List<Json> parametros) {
  final valor = parametros
          .where((p) => p.str('chave') == 'financeiro.formas_pagamento_ativas')
          .firstOrNull
          ?.str('valor') ??
      '';
  final ativas = valor.split(',').map((f) => f.trim()).toSet();
  final escolhidas = formasPagamento.where(ativas.contains);
  return [
    // Sem o parâmetro (ainda não sincronizou), mostra todas.
    for (final f in formasPagamento)
      if (f != 'fiado' && (escolhidas.isEmpty || ativas.contains(f))) f,
    if (parametroLigado(parametros, 'financeiro.permitir_fiado')) 'fiado',
  ];
}

/// A OS deste veículo exige km ou horas na entrada? Bicicleta não tem medidor.
bool exigeMedidor(List<Json> parametros, Json? veiculo) =>
    veiculo?.str('tipo') != 'bicicleta' &&
    parametroLigado(parametros, 'os.exigir_medidor_entrada');

/// Último dia em que o orçamento vale, contado da abertura da OS.
/// null = já não é orçamento, ou a oficina não usa validade.
DateTime? validadeOrcamento(Json os, List<Json> parametros) {
  if (os.str('status') != 'orcamento') return null;
  final dias = parametros
          .where((p) => p.str('chave') == 'os.validade_orcamento_dias')
          .firstOrNull
          ?.inteiro('valor') ??
      0;
  if (dias <= 0) return null;
  final abertura = (os.data('created_at') ?? DateTime.now()).toLocal();
  return DateTime(abertura.year, abertura.month, abertura.day + dias);
}

bool orcamentoVencido(DateTime validade, {DateTime? agora}) {
  final hoje = agora ?? DateTime.now();
  return DateTime(hoje.year, hoje.month, hoje.day).isAfter(validade);
}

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
  if (nome.isEmpty) {
    return placa ?? rotulosTipoVeiculo[v.str('tipo')] ?? 'Veículo';
  }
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
({
  String nome,
  String? documento,
  String? telefone,
  String? endereco,
  String? logo
}) dadosOficina(Json? oficina) => (
          nome: oficina?.str('nome', 'Oficina') ?? 'Oficina',
          documento: oficina?.strN('documento'),
          telefone: oficina?.strN('telefone'),
          endereco: oficina?.strN('endereco'),
          logo: oficina?.strN('logo_url'),
        );

DocumentoComercial documentoDaOs({
  required Json os,
  required List<Json> itens,
  required List<Json> recebimentos,
  required Json? oficina,
  required String? cliente,
  required String? veiculo,
  DateTime? validade,
}) {
  final cab = dadosOficina(oficina);
  final totais = totaisOs(os, itens);
  final numero = os.strN('numero');
  final ativos = itens.where((i) => i['deleted_at'] == null);
  return DocumentoComercial(
    titulo: switch (os.str('status')) {
      'orcamento' => 'Orçamento',
      'cancelada' => 'Ordem de serviço cancelada',
      _ => 'Ordem de serviço',
    },
    oficina: cab.nome,
    documentoOficina: cab.documento,
    telefoneOficina: cab.telefone,
    enderecoOficina: cab.endereco,
    logoOficina: cab.logo,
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
    observacao: os.strN('defeito_relatado') == null
        ? null
        : 'Defeito relatado: ${os.str('defeito_relatado')}',
    laudo: os.strN('laudo')?.trim(),
    validade: validade,
  );
}

/// Recibo de um fechamento de comissões; [origem] descreve a OS ou a venda.
ReciboComissao reciboDaComissao({
  required Json fechamento,
  required List<Json> comissoes,
  required Json? oficina,
  required String beneficiario,
  required String Function(Json comissao) origem,
}) {
  final cab = dadosOficina(oficina);
  final itens = comissoes
      .where((c) =>
          c['deleted_at'] == null &&
          c.strN('fechamento_id') == fechamento.str('id'))
      .toList()
    ..sort((a, b) => a.str('competencia').compareTo(b.str('competencia')));

  String calculo(Json c) {
    final percentual = c.decimal('percentual');
    final fixo = c.inteiro('fixo_centavos');
    final base = c.inteiro('base_centavos');
    // Com comissão por recebimento, a base é a do item inteiro e o valor é só
    // a parte recebida. A folga de 1 centavo é do arredondamento.
    final cheio = (base * percentual / 100).round();
    final parcial = (c.inteiro('valor_centavos') - fixo - cheio).abs() > 1;
    return [
      if (percentual != 0)
        '${formatarPercentual(percentual)} de ${formatarMoeda(base)}'
            '${parcial ? ' (parte recebida)' : ''}',
      if (fixo != 0) '${formatarMoeda(fixo)} fixo',
    ].join(' + ');
  }

  return ReciboComissao(
    oficina: cab.nome,
    documentoOficina: cab.documento,
    telefoneOficina: cab.telefone,
    enderecoOficina: cab.endereco,
    logoOficina: cab.logo,
    beneficiario: beneficiario,
    inicio: formatarDataIso(fechamento.strN('periodo_inicio')),
    fim: formatarDataIso(fechamento.strN('periodo_fim')),
    pagoEm: formatarDataIso(fechamento.strN('pago_em')),
    itens: [
      for (final c in itens)
        ItemRecibo(
          descricao: '${origem(c)}'
              '${c.str('tipo_registro') == 'estorno' ? ' (estorno)' : ''}',
          data: formatarDataIso(c.strN('competencia')),
          calculo: calculo(c),
          valorCentavos: c.inteiro('valor_centavos'),
        ),
    ],
    totalCentavos: fechamento.inteiro('total_centavos'),
  );
}

/// Outro veículo com a mesma placa, quadro ou número de série (sem contar
/// maiúsculas, espaços e traços); null se não há.
Json? veiculoComIdentificador(List<Json> veiculos, String identificador,
    {String? exceto}) {
  String limpar(String t) =>
      t.toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]'), '');
  final alvo = limpar(identificador);
  if (alvo.isEmpty) return null;
  return veiculos
      .where((v) =>
          v['deleted_at'] == null &&
          v.str('id') != exceto &&
          limpar(v.str('identificador')) == alvo)
      .firstOrNull;
}

/// Avisos do comprovante de venda: o que mudou depois de ela ser concluída.
({String titulo, String? observacao}) avisosComprovante(
    String status, List<({String nome, double quantidade})> devolvidos) {
  return (
    titulo: status == 'cancelada'
        ? 'Comprovante de venda cancelada'
        : 'Comprovante de venda',
    observacao: devolvidos.isEmpty
        ? null
        : 'Devolvido: ${[
            for (final d in devolvidos)
              '${formatarQuantidade(d.quantidade)} x ${d.nome}'
          ].join(', ')}',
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
