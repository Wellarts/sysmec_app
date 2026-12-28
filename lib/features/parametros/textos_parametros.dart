/// Texto de um parâmetro na tela: o que ele faz, para que serve e como mostrar o valor.
class TextoParametro {
  const TextoParametro(
    this.titulo,
    this.explicacao, {
    this.unidade = '',
    this.opcoes = const {},
  });

  final String titulo;
  final String explicacao;

  /// Vem depois do número (ex.: "%" ou " dias").
  final String unidade;

  /// Valor guardado no banco → nome que aparece na tela.
  final Map<String, String> opcoes;
}

const chaveFormasPagamento = 'financeiro.formas_pagamento_ativas';

/// Um texto para cada chave da tabela `parametros`.
const textosParametros = <String, TextoParametro>{
  // Comissões
  'comissao.aprovacao_obrigatoria': TextoParametro(
    'Conferir as comissões antes de pagar',
    'Ligado: cada comissão nova fica pendente até o administrador aprovar. '
        'Desligado: ela já nasce aprovada. Serve para você revisar os valores antes do fechamento.',
  ),
  'comissao.base_desconto': TextoParametro(
    'Desconto da OS na conta da comissão',
    'Define se o desconto geral da OS diminui a comissão do mecânico. '
        'Calculando depois do desconto, ele ganha sobre o que o cliente realmente paga.',
    opcoes: {
      'apos': 'Calcular depois do desconto',
      'antes': 'Calcular antes do desconto',
    },
  ),
  'comissao.estornar_ao_cancelar': TextoParametro(
    'Descontar a comissão quando o dinheiro é devolvido',
    'Ligado: se um recebimento for estornado ou uma venda devolvida, o app lança uma comissão '
        'negativa para compensar a que já tinha sido gerada. Serve para não pagar comissão '
        'sobre dinheiro que voltou para o cliente.',
  ),
  'comissao.gatilho': TextoParametro(
    'Quando o mecânico ganha a comissão da OS',
    'Ao receber: a comissão é gerada quando o cliente paga, na proporção do que pagou. '
        'Ao concluir: é gerada quando a OS é concluída, mesmo que o cliente ainda não tenha pagado.',
    opcoes: {
      'ao_receber': 'Ao receber o pagamento',
      'ao_concluir': 'Ao concluir a OS',
    },
  ),
  'comissao.incluir_pecas': TextoParametro(
    'Pagar comissão também sobre as peças',
    'Ligado: o mecânico ganha comissão sobre os serviços e sobre as peças da OS, usando o '
        'percentual de peças do cadastro dele. Desligado: ganha só sobre os serviços.',
  ),
  'comissao.periodo_fechamento': TextoParametro(
    'De quanto em quanto tempo fechar as comissões',
    'Define as datas que já vêm preenchidas ao fechar as comissões: a semana, a quinzena ou o '
        'mês da comissão mais antiga que falta pagar. Você ainda pode mudar as datas na hora.',
    opcoes: {
      'semanal': 'Toda semana',
      'quinzenal': 'A cada 15 dias',
      'mensal': 'Todo mês',
    },
  ),

  // Ordens de serviço
  'os.exigir_aprovacao_orcamento': TextoParametro(
    'Exigir a aprovação do orçamento',
    'Ligado: o serviço só começa depois que o administrador ou o atendente aprova o orçamento. '
        'Desligado: dá para iniciar o serviço direto do orçamento, até pelo mecânico.',
  ),
  'os.validade_orcamento_dias': TextoParametro(
    'Validade do orçamento',
    'Por quantos dias o preço do orçamento vale, contando da abertura da OS. A data aparece na OS '
        'e no orçamento enviado ao cliente, e o app avisa se você aprovar um orçamento vencido. '
        'Use zero para não mostrar validade.',
    unidade: ' dias',
  ),
  'os.desconto_maximo_percentual': TextoParametro(
    'Desconto máximo na OS',
    'O maior desconto que o atendente ou o mecânico pode dar em uma OS. '
        'O administrador não tem limite. Serve para evitar descontos acima do combinado.',
    unidade: '%',
  ),
  'os.mecanico_pode_dar_desconto': TextoParametro(
    'Mecânico pode dar desconto na OS',
    'Ligado: o mecânico pode dar desconto, respeitando o desconto máximo da OS. '
        'Desligado: só o atendente e o administrador podem.',
  ),
  'os.exigir_medidor_entrada': TextoParametro(
    'Exigir a quilometragem na entrada',
    'Ligado: só dá para abrir a OS anotando os quilômetros ou as horas de uso do veículo. '
        'Desligado: a anotação é opcional. Bicicletas nunca precisam.',
  ),
  'os.exigir_checklist_entrada': TextoParametro(
    'Exigir o checklist de entrada',
    'Ligado: o serviço só começa depois de responder todos os itens do checklist de entrada. '
        'Desligado: o checklist é opcional. Nos dois casos, item com problema pede uma foto.',
  ),
  'os.exigir_checklist_saida': TextoParametro(
    'Exigir o checklist de saída',
    'Ligado: a OS só é concluída depois de responder todos os itens do checklist de saída. '
        'Desligado: o checklist é opcional.',
  ),

  // Estoque
  'estoque.permitir_saldo_negativo': TextoParametro(
    'Permitir usar peça sem estoque',
    'Ligado: dá para vender ou concluir uma OS mesmo sem peças suficientes, e o estoque fica '
        'negativo. Desligado: o app não deixa. Ligue só se você costuma usar a peça antes de '
        'lançar a compra.',
  ),
  'estoque.reservar_ao_aprovar': TextoParametro(
    'Reservar as peças ao aprovar a OS',
    'Ligado: quando a OS é aprovada, as peças dela ficam separadas e não podem ser vendidas no '
        'balcão. Se faltar peça, a OS mostra um aviso. Desligado: a peça só sai do estoque '
        'quando a OS é concluída.',
  ),

  // Financeiro
  'financeiro.permitir_fiado': TextoParametro(
    'Aceitar fiado',
    'Ligado: o cliente pode levar agora e pagar depois, e o valor fica pendente em Recebimentos. '
        'O fiado exige um cliente cadastrado.',
  ),
  'financeiro.limite_fiado_centavos': TextoParametro(
    'Limite de fiado por cliente',
    'O máximo que cada cliente pode ficar devendo ao mesmo tempo. '
        'Acima disso, o app recusa um novo fiado. Use zero para não ter limite.',
  ),
  chaveFormasPagamento: TextoParametro(
    'Formas de pagamento aceitas',
    'Só as formas marcadas aparecem ao receber uma OS ou uma venda. '
        'O fiado é ligado à parte, em "Aceitar fiado".',
    opcoes: {
      'dinheiro': 'Dinheiro',
      'pix': 'Pix',
      'debito': 'Débito',
      'credito': 'Crédito',
      'boleto': 'Boleto',
    },
  ),

  // Lembretes
  'lembrete.revisao_dias': TextoParametro(
    'Lembrar da revisão por tempo',
    'Quantos dias depois do último serviço o cliente entra na lista "Revisões para lembrar", na '
        'tela inicial, com a mensagem de WhatsApp pronta. Use zero para não lembrar por tempo.',
    unidade: ' dias',
  ),
  'lembrete.revisao_medidor': TextoParametro(
    'Lembrar da revisão por uso',
    'Depois de quantos quilômetros ou horas desde o último serviço lembrar da revisão. O app usa o '
        'medidor anotado no cadastro do veículo e avisa também ao abrir uma OS. Use zero para não lembrar por uso.',
    unidade: ' km ou horas',
  ),

  // Vendas de balcão
  'venda.desconto_maximo_percentual': TextoParametro(
    'Desconto máximo na venda de balcão',
    'O maior desconto que o atendente pode dar em uma venda. O administrador não tem limite. '
        'Serve para evitar descontos acima do combinado.',
    unidade: '%',
  ),
  'venda.exigir_cliente': TextoParametro(
    'Exigir o cliente em toda venda',
    'Ligado: só dá para concluir a venda escolhendo um cliente cadastrado. '
        'Desligado: dá para vender sem identificar o cliente, a não ser no fiado.',
  ),
  'venda.vendedor_pode_alterar_preco': TextoParametro(
    'Atendente pode mudar o preço na venda',
    'Ligado: o atendente pode vender por um preço diferente do cadastro da peça. '
        'Desligado: só o administrador pode.',
  ),
  'venda.mecanico_pode_vender': TextoParametro(
    'Mecânico pode vender no balcão',
    'Ligado: o mecânico vê o menu de vendas de balcão e pode vender. Cancelar e devolver continuam '
        'só com o administrador e o atendente. Desligado: o mecânico não vê as vendas.',
  ),
  'venda.comissao_vendedor': TextoParametro(
    'Pagar comissão a quem vende no balcão',
    'Ligado: quem registra a venda ganha comissão quando o cliente paga. '
        'Defina também o percentual; com zero, nenhuma comissão é gerada.',
  ),
  'venda.comissao_vendedor_percentual': TextoParametro(
    'Percentual da comissão do vendedor',
    'Quanto o vendedor ganha em cada venda. '
        'Só vale se a comissão de quem vende no balcão estiver ligada.',
    unidade: '%',
  ),
  'venda.comissao_vendedor_base': TextoParametro(
    'Sobre o que calcular a comissão do vendedor',
    'Valor da venda: o percentual é aplicado sobre o total vendido. '
        'Lucro: é aplicado sobre o total menos o custo das peças.',
    opcoes: {
      'valor_venda': 'Valor da venda',
      'margem': 'Lucro da venda',
    },
  ),

  // Usuários
  'usuario.prazo_envio_pendentes_dias': TextoParametro(
    'Prazo para enviar o que ficou pendente',
    'Por quantos dias um usuário desativado ainda pode enviar o que registrou sem internet. O que '
        'ele enviar espera a sua aprovação na tela inicial, para nenhum trabalho se perder.',
    unidade: ' dias',
  ),
};
