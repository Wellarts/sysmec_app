import 'package:uuid/uuid.dart';

import 'json.dart';

/// Item do checklist da OS. As chaves são iguais às da função itens_checklist()
/// do banco: ao mudar uma lista aqui, mude lá também.
typedef ItemChecklist = ({String chave, String rotulo});

const _entrada = <String, List<ItemChecklist>>{
  'carro': [
    (chave: 'pintura', rotulo: 'Lataria e pintura'),
    (chave: 'vidros_retrovisores', rotulo: 'Vidros e retrovisores'),
    (chave: 'luzes', rotulo: 'Faróis, lanternas e setas'),
    (chave: 'pneus', rotulo: 'Pneus e estepe'),
    (chave: 'freios', rotulo: 'Freios'),
    (chave: 'fluidos', rotulo: 'Óleo e água'),
    (chave: 'bateria', rotulo: 'Bateria'),
    (chave: 'painel', rotulo: 'Luzes de aviso no painel'),
    (chave: 'combustivel', rotulo: 'Combustível'),
    (chave: 'objetos', rotulo: 'Objetos deixados no veículo'),
  ],
  'moto': [
    (chave: 'pintura', rotulo: 'Carenagem e pintura'),
    (chave: 'retrovisores', rotulo: 'Retrovisores'),
    (chave: 'luzes', rotulo: 'Farol, lanterna e setas'),
    (chave: 'pneus', rotulo: 'Pneus e rodas'),
    (chave: 'freios', rotulo: 'Freios'),
    (chave: 'fluidos', rotulo: 'Óleo do motor'),
    (chave: 'transmissao', rotulo: 'Corrente e relação'),
    (chave: 'bateria', rotulo: 'Bateria e partida'),
    (chave: 'combustivel', rotulo: 'Combustível'),
    (chave: 'objetos', rotulo: 'Objetos e capacete'),
  ],
  'bicicleta': [
    (chave: 'pintura', rotulo: 'Quadro e pintura'),
    (chave: 'guidao', rotulo: 'Guidão e mesa'),
    (chave: 'luzes', rotulo: 'Refletores e luzes'),
    (chave: 'pneus', rotulo: 'Pneus, aros e raios'),
    (chave: 'freios', rotulo: 'Freios'),
    (chave: 'transmissao', rotulo: 'Corrente e câmbio'),
    (chave: 'pedais', rotulo: 'Pedais e pedivela'),
    (chave: 'selim', rotulo: 'Selim e canote'),
    (chave: 'suspensao', rotulo: 'Suspensão'),
    (chave: 'objetos', rotulo: 'Acessórios deixados'),
  ],
  'eletrico': [
    (chave: 'pintura', rotulo: 'Estrutura e pintura'),
    (chave: 'guidao', rotulo: 'Guidão e painel'),
    (chave: 'luzes', rotulo: 'Farol e lanterna'),
    (chave: 'pneus', rotulo: 'Pneus e rodas'),
    (chave: 'freios', rotulo: 'Freios'),
    (chave: 'bateria', rotulo: 'Bateria e carregador'),
    (chave: 'motor', rotulo: 'Motor e acelerador'),
    (chave: 'fiacao', rotulo: 'Fiação e conectores'),
    (chave: 'carga', rotulo: 'Carga da bateria'),
    (chave: 'objetos', rotulo: 'Chave e acessórios'),
  ],
};

const _saida = <ItemChecklist>[
  (chave: 'servico_testado', rotulo: 'Serviço testado'),
  (chave: 'pecas_conferidas', rotulo: 'Peças conferidas'),
  (chave: 'veiculo_limpo', rotulo: 'Veículo limpo'),
  (chave: 'objetos_devolvidos', rotulo: 'Objetos devolvidos'),
];

const etapasChecklist = {'entrada': 'Entrada', 'saida': 'Saída'};

const situacoesChecklist = {
  'ok': 'OK',
  'problema': 'Com problema',
  'nao_se_aplica': 'Não se aplica',
};

List<ItemChecklist> itensChecklist(String? tipoVeiculo, String etapa) =>
    etapa == 'saida' ? _saida : _entrada[tipoVeiculo] ?? const [];

/// O id sai da OS e do item: dois aparelhos sem internet que respondam o mesmo
/// item não criam duas linhas.
String idItemChecklist(String osId, String etapa, String item) =>
    const Uuid().v5(osId, 'checklist:$etapa:$item');

/// As respostas de uma etapa da OS, pela chave do item.
Map<String, Json> respostasChecklist(
        Iterable<Json> todas, String osId, String etapa) =>
    {
      for (final r in todas)
        if (r.str('os_id') == osId &&
            r.str('etapa') == etapa &&
            r['deleted_at'] == null)
          r.str('item'): r
    };

int faltamNoChecklist(
        Iterable<Json> todas, String osId, String? tipoVeiculo, String etapa) =>
    itensChecklist(tipoVeiculo, etapa)
        .where(
            (i) => !respostasChecklist(todas, osId, etapa).containsKey(i.chave))
        .length;

/// Ainda dá para responder ou mudar esta etapa? (mesma regra do banco)
bool checklistAberto(String statusOs, String etapa) =>
    statusOs != 'entregue' &&
    statusOs != 'cancelada' &&
    !(etapa == 'entrada' && statusOs == 'concluida');

/// Etapa que falta completar antes de a OS ir de [atual] para [nova], ou null se
/// pode ir. O banco confere de novo.
String? checklistPendente({
  required String atual,
  required String nova,
  required bool exigeEntrada,
  required bool exigeSaida,
  required int faltamEntrada,
  required int faltamSaida,
}) {
  final comecando = const ['orcamento', 'aprovada'].contains(atual) &&
      const ['em_andamento', 'aguardando_peca', 'concluida'].contains(nova);
  if (comecando && exigeEntrada && faltamEntrada > 0) return 'entrada';
  if (nova == 'concluida' && exigeSaida && faltamSaida > 0) return 'saida';
  return null;
}
