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
List<String> proximosStatusOs(String atual, String funcao) {
  final todos = _transicoesOs[atual] ?? const <String>[];
  if (funcao == 'mecanico') {
    return todos.where((s) => !_proibidosAoMecanico.contains(s)).toList();
  }
  return todos;
}

bool osEncerrada(String status) =>
    status == 'entregue' || status == 'cancelada';

bool osEditavel(String status) =>
    status != 'concluida' && status != 'entregue' && status != 'cancelada';
