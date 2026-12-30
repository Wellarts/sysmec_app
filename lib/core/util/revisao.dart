import 'agenda.dart';
import 'calculos.dart';
import 'formatos.dart';
import 'json.dart';

const _rotulosCampo = {
  'nome': 'Nome',
  'telefone': 'Telefone',
  'whatsapp': 'WhatsApp',
  'documento': 'Documento',
  'email': 'E-mail',
  'endereco': 'Endereço',
  'cidade': 'Cidade',
  'estado': 'Estado',
  'observacoes': 'Observações',
  'observacao': 'Observação',
  'status': 'Situação',
  'inicio': 'Data e hora',
  'duracao_minutos': 'Duração em minutos',
  'servico': 'Serviço',
  'motivo_cancelamento': 'Motivo do cancelamento',
  'defeito_relatado': 'Defeito relatado',
  'laudo': 'Laudo',
  'medidor_entrada': 'Medidor na entrada',
  'medidor_atual': 'Medidor',
  'descricao': 'Descrição',
  'quantidade': 'Quantidade',
  'valor_unitario_centavos': 'Valor unitário',
  'preco_unitario_centavos': 'Preço unitário',
  'preco_venda_centavos': 'Preço de venda',
  'custo_unitario_centavos': 'Custo unitário',
  'desconto_centavos': 'Desconto',
  'valor_centavos': 'Valor',
  'taxa_centavos': 'Taxa',
  'parcelas': 'Parcelas',
  'forma': 'Forma de pagamento',
  'tipo': 'Tipo',
  'marca': 'Marca',
  'modelo': 'Modelo',
  'ano': 'Ano',
  'cor': 'Cor',
  'identificador': 'Placa ou identificação',
  'motivo': 'Motivo',
  'vencimento': 'Vencimento',
  'data_prevista': 'Previsto para',
  'parcela_numero': 'Número da parcela',
  'parcelas_total': 'Total de parcelas',
  'cliente_id': 'Cliente',
  'veiculo_id': 'Veículo',
  'peca_id': 'Peça',
  'mecanico_id': 'Mecânico',
  'mecanico_responsavel_id': 'Responsável',
  'os_id': 'Ordem de serviço',
  'conta_id': 'Conta',
};

const _rotulosTipo = {
  'servico': 'Serviço',
  'peca': 'Peça',
  'entrada': 'Entrada',
  'saida': 'Saída',
  'ajuste': 'Ajuste',
  ...rotulosTipoVeiculo,
};

Json _dados(Json a) => Map<String, dynamic>.from(a['dados'] as Map);

String tipoAlteracao(Json a) => switch (a.str('operacao')) {
      'insert' || 'rpc' => 'novo registro',
      _ when _dados(a)['deleted_at'] != null => 'exclusão',
      _ => 'alteração',
    };

String _valor(String campo, Object valor) {
  final s = '$valor';
  if (campo.endsWith('_centavos') && valor is num) {
    return formatarMoeda(valor.round());
  }
  if (campo == 'inicio') return formatarDataIso(s, hora: true);
  if (campo == 'forma') return rotulosForma[s] ?? s;
  if (campo == 'tipo') return _rotulosTipo[s] ?? s;
  if (campo == 'status') {
    return rotulosStatusOs[s] ??
        rotulosStatusVenda[s] ??
        rotulosStatusRecebimento[s] ??
        rotulosStatusAgendamento[s] ??
        s;
  }
  if (valor is num) return formatarQuantidade(valor.toDouble());
  return s;
}

/// O que a alteração grava, em linhas legíveis. [nomes]: id → nome conhecido.
List<String> resumoAlteracao(Json a, Map<String, String> nomes) {
  final dados = _dados(a);
  if (a.str('operacao') == 'rpc') {
    final venda =
        Map<String, dynamic>.from((dados['params'] as Map)['p_venda'] as Map);
    return [
      if (nomes[venda['cliente_id']] != null)
        'Cliente: ${nomes[venda['cliente_id']]}',
      for (final i in (venda['itens'] as List? ?? const []).cast<Map>())
        '${formatarQuantidade((i['quantidade'] as num).toDouble())} x '
            '${nomes[i['peca_id']] ?? 'Peça'} a '
            '${formatarMoeda((i['preco_unitario_centavos'] as num).round())}',
      if (((venda['desconto_centavos'] as num?) ?? 0) > 0)
        'Desconto: ${formatarMoeda((venda['desconto_centavos'] as num).round())}',
      for (final r in (venda['recebimentos'] as List? ?? const []).cast<Map>())
        '${rotulosForma[r['forma']] ?? r['forma']}: '
            '${formatarMoeda((r['valor_centavos'] as num).round())}',
    ];
  }
  return [
    for (final e in _rotulosCampo.entries)
      if (dados[e.key] != null && '${dados[e.key]}'.isNotEmpty)
        e.key.endsWith('_id')
            ? '${e.value}: ${nomes[dados[e.key]] ?? 'não identificado'}'
            : '${e.value}: ${_valor(e.key, dados[e.key] as Object)}',
    // Numa alteração, campo vazio quer dizer que o conteúdo foi apagado.
    if (a.str('operacao') == 'update')
      for (final e in _rotulosCampo.entries)
        if (dados.containsKey(e.key) && dados[e.key] == null)
          '${e.value}: (vazio)',
  ];
}
