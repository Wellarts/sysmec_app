// Regras de cálculo e vocabulário do domínio (sem dependência de Flutter).

int milesimos(double quantidade) => (quantidade * 1000).round();

/// Mesma conta do banco: round(quantidade * preço) - desconto, com quantidade em
/// milésimos e arredondamento "meio para cima" (valores positivos).
int totalItemCentavos(
    double quantidade, int precoCentavos, int descontoCentavos) {
  return (milesimos(quantidade) * precoCentavos + 500) ~/ 1000 -
      descontoCentavos;
}

/// Código curto exibido no comprovante (igual ao `codigo_curto` do servidor).
String codigoCurto(String id) {
  final limpo = id.replaceAll('-', '');
  return limpo.substring(0, limpo.length < 6 ? limpo.length : 6).toUpperCase();
}

const formasPagamento = [
  'dinheiro',
  'pix',
  'debito',
  'credito',
  'boleto',
  'fiado'
];

const rotulosForma = {
  'dinheiro': 'Dinheiro',
  'pix': 'Pix',
  'debito': 'Débito',
  'credito': 'Crédito',
  'boleto': 'Boleto',
  'fiado': 'Fiado',
};

/// Categorias que o servidor grava sozinho; as demais são criadas pelo usuário.
const _rotulosCategoria = {
  'servicos': 'Serviços',
  'vendas_balcao': 'Vendas de balcão',
  'recebimento_avulso': 'Recebimento avulso',
  'estorno': 'Estorno',
  'comissoes': 'Comissões',
  'compra_pecas': 'Compra de peças',
  'devolucao_venda': 'Devolução de venda',
  'saldo_inicial': 'Saldo inicial',
  'transferencia': 'Transferência entre contas',
};

String rotuloCategoria(String categoria) =>
    _rotulosCategoria[categoria] ?? categoria;

const rotulosTipoVeiculo = {
  'carro': 'Carro',
  'moto': 'Moto',
  'bicicleta': 'Bicicleta',
  'eletrico': 'Elétrico',
};

const rotulosStatusOs = {
  'orcamento': 'Orçamento',
  'aprovada': 'Aprovada',
  'em_andamento': 'Em andamento',
  'aguardando_peca': 'Aguardando peça',
  'concluida': 'Concluída',
  'entregue': 'Entregue',
  'cancelada': 'Cancelada',
};

const rotulosStatusVenda = {
  'aberta': 'Aberta',
  'concluida': 'Concluída',
  'cancelada': 'Cancelada',
};

const rotulosStatusRecebimento = {
  'pendente': 'Pendente',
  'recebido': 'Recebido',
  'estornado': 'Estornado',
};

const rotulosStatusComissao = {
  'pendente': 'Pendente',
  'aprovada': 'Aprovada',
  'paga': 'Paga',
};

const rotulosFuncao = {
  'admin': 'Administrador',
  'atendente': 'Atendente',
  'mecanico': 'Mecânico',
};

const _transicoesOs = <String, List<String>>{
  'orcamento': ['aprovada', 'cancelada'],
  'aprovada': ['em_andamento', 'aguardando_peca', 'concluida', 'cancelada'],
  'em_andamento': ['aguardando_peca', 'concluida', 'cancelada'],
  'aguardando_peca': ['em_andamento', 'concluida', 'cancelada'],
  'concluida': ['entregue', 'cancelada'],
};

const _proibidosAoMecanico = {'aprovada', 'entregue', 'cancelada'};

/// Próximos status permitidos (espelha as regras do banco).
/// [funcao]: 'admin', 'atendente' ou 'mecanico'.
/// Sem [exigirAprovacao], o serviço pode começar direto do orçamento.
List<String> proximosStatusOs(String atual, String funcao,
    {bool exigirAprovacao = true}) {
  final todos = [
    if (atual == 'orcamento' && !exigirAprovacao) 'em_andamento',
    ...?_transicoesOs[atual],
  ];
  if (funcao == 'mecanico') {
    return todos.where((s) => !_proibidosAoMecanico.contains(s)).toList();
  }
  return todos;
}

bool osEncerrada(String status) =>
    status == 'entregue' || status == 'cancelada';

bool osEditavel(String status) =>
    status != 'concluida' && status != 'entregue' && status != 'cancelada';

/// Soma meses mantendo o dia (ou o último dia do mês, se não existir).
DateTime somarMeses(DateTime d, int meses) {
  final total = d.year * 12 + (d.month - 1) + meses;
  final ano = total ~/ 12;
  final mes = total % 12 + 1;
  final ultimo = DateTime(ano, mes + 1, 0).day;
  return DateTime(ano, mes, d.day > ultimo ? ultimo : d.day);
}

/// Divide o valor em parcelas; as sobras de centavos vão para as primeiras.
List<int> dividirParcelas(int valorCentavos, int quantidade) => [
      for (var i = 0; i < quantidade; i++)
        valorCentavos ~/ quantidade + (i < valorCentavos % quantidade ? 1 : 0),
    ];

/// Campos da mudança de situação da OS. A data vai junto porque, sem internet,
/// a mudança só chega ao servidor depois.
Map<String, dynamic> mudancaDeSituacaoOs(String novo, DateTime quando) => {
      'status': novo,
      if (const {'aprovada', 'concluida', 'entregue', 'cancelada'}
          .contains(novo))
        '${novo}_em': quando.toUtc().toIso8601String(),
    };
