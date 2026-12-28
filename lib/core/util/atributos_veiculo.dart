import 'package:uuid/uuid.dart';

import '../data/armazem.dart';
import 'json.dart';

/// Campo próprio de um tipo de veículo. Fica em `veiculo_atributos`, uma linha
/// por [chave], então um campo novo aqui não exige mudança no banco.
class AtributoVeiculo {
  const AtributoVeiculo(this.chave, this.rotulo,
      {this.dica, this.opcoes, this.inteiro = false});

  final String chave;
  final String rotulo;
  final String? dica;

  /// Se informado, o campo é uma lista de escolha.
  final List<String>? opcoes;

  /// Só aceita número inteiro maior que zero.
  final bool inteiro;
}

const _porTipo = {
  'carro': [
    AtributoVeiculo('motor', 'Motor', dica: 'Ex.: 1.0'),
    AtributoVeiculo('combustivel', 'Combustível', opcoes: [
      'Flex',
      'Gasolina',
      'Etanol',
      'Diesel',
      'GNV',
      'Híbrido',
    ]),
  ],
  'moto': [
    AtributoVeiculo('cilindrada', 'Cilindrada (cc)',
        dica: 'Ex.: 160', inteiro: true),
  ],
  'bicicleta': [
    AtributoVeiculo('aro', 'Aro', dica: 'Ex.: 29'),
    AtributoVeiculo('marchas', 'Número de marchas',
        dica: 'Ex.: 21', inteiro: true),
  ],
  'eletrico': [
    AtributoVeiculo('bateria', 'Bateria', dica: 'Ex.: 36 V'),
    AtributoVeiculo('potencia', 'Potência', dica: 'Ex.: 1000 W'),
  ],
};

List<AtributoVeiculo> atributosDoTipo(String tipo) => _porTipo[tipo] ?? const [];

/// Todas as chaves conhecidas, de todos os tipos.
final chavesAtributos = [
  for (final lista in _porTipo.values)
    for (final a in lista) a.chave
];

/// O id sai do veículo e da chave: dois aparelhos sem internet que preencham o
/// mesmo campo não criam duas linhas (o banco só aceita uma por chave).
String idAtributo(String veiculoId, String chave) =>
    const Uuid().v5(veiculoId, chave);

/// Os atributos do veículo guardados no aparelho, por chave.
Future<Map<String, Json>> lerAtributos(
    Armazem armazem, String veiculoId) async {
  final todos = await armazem.observar('veiculo_atributos').first;
  return {
    for (final a in todos)
      if (a.str('veiculo_id') == veiculoId) a.str('chave'): a,
  };
}

/// Grava só o que mudou. Campo apagado fica com valor nulo.
Future<void> gravarAtributos(
  Armazem armazem, {
  required String oficinaId,
  required String veiculoId,
  required Map<String, Json> antes,
  required Map<String, String?> valores,
}) async {
  for (final MapEntry(key: chave, value: valor) in valores.entries) {
    final atual = antes[chave];
    if (atual?.strN('valor') == valor) continue;
    if (atual != null) {
      await armazem
          .atualizar('veiculo_atributos', atual.str('id'), {'valor': valor});
    } else {
      await armazem.inserir('veiculo_atributos', {
        'id': idAtributo(veiculoId, chave),
        'oficina_id': oficinaId,
        'veiculo_id': veiculoId,
        'chave': chave,
        'valor': valor,
      });
    }
  }
}
