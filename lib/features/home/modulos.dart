import 'package:material_ui/material_ui.dart';

import '../agenda/agenda_page.dart';
import '../assinatura/assinatura_page.dart';
import '../auth/perfil.dart';
import '../clientes/clientes_page.dart';
import '../comissoes/comissoes_page.dart';
import '../contas/contas_page.dart';
import '../equipe/equipe_page.dart';
import '../financeiro/financeiro_page.dart';
import '../ordens_servico/os_page.dart';
import '../pagamentos/pagamentos_page.dart';
import '../parametros/parametros_page.dart';
import '../pecas/pecas_page.dart';
import '../recebimentos/recebimentos_page.dart';
import '../relatorios/relatorios_page.dart';
import '../veiculos/veiculos_page.dart';
import '../vendas/vendas_page.dart';

class Modulo {
  const Modulo({
    required this.titulo,
    required this.icone,
    required this.funcoes,
    this.venda = false,
    this.conteudo,
  });

  final String titulo;
  final IconData icone;
  final Set<Funcao> funcoes;

  /// Vendas de balcão: o mecânico só vê se o parâmetro permitir.
  final bool venda;

  /// Conteúdo exibido dentro do menu principal. null = ainda não implementado ("Em breve").
  final Widget Function(Perfil perfil)? conteudo;

  bool get pronto => conteudo != null;
}

/// Módulos do app e quem pode abri-los. A regra real de acesso está no banco (RLS);
/// aqui a lista só esconde o que a função não pode usar.
final _todos = <Modulo>[
  Modulo(
    titulo: 'Clientes',
    icone: Icons.people_alt_outlined,
    funcoes: Funcao.values.toSet(),
    conteudo: (perfil) => ClientesPage(perfil: perfil),
  ),
  Modulo(
    titulo: 'Veículos',
    icone: Icons.directions_car_outlined,
    funcoes: Funcao.values.toSet(),
    conteudo: (perfil) => VeiculosPage(perfil: perfil),
  ),
  Modulo(
    titulo: 'Ordens de serviço',
    icone: Icons.build_outlined,
    funcoes: Funcao.values.toSet(),
    conteudo: (perfil) => OsPage(perfil: perfil),
  ),
  Modulo(
    titulo: 'Agenda',
    icone: Icons.event_outlined,
    funcoes: Funcao.values.toSet(),
    conteudo: (perfil) => AgendaPage(perfil: perfil),
  ),
  Modulo(
    titulo: 'Peças e estoque',
    icone: Icons.inventory_2_outlined,
    funcoes: Funcao.values.toSet(),
    conteudo: (perfil) => PecasPage(perfil: perfil),
  ),
  Modulo(
    titulo: 'Vendas de balcão',
    icone: Icons.point_of_sale,
    funcoes: Funcao.values.toSet(),
    venda: true,
    conteudo: (perfil) => VendasPage(perfil: perfil),
  ),
  Modulo(
    titulo: 'Recebimentos',
    icone: Icons.payments_outlined,
    funcoes: {Funcao.admin, Funcao.atendente},
    conteudo: (perfil) => RecebimentosPage(perfil: perfil),
  ),
  Modulo(
    titulo: 'Pagamentos',
    icone: Icons.receipt_long_outlined,
    funcoes: {Funcao.admin},
    conteudo: (perfil) => PagamentosPage(perfil: perfil),
  ),
  Modulo(
    titulo: 'Caixa',
    icone: Icons.account_balance_wallet_outlined,
    funcoes: {Funcao.admin},
    conteudo: (perfil) => FinanceiroPage(perfil: perfil),
  ),
  Modulo(
    titulo: 'Relatórios',
    icone: Icons.bar_chart,
    funcoes: {Funcao.admin},
    conteudo: (perfil) => RelatoriosPage(perfil: perfil),
  ),
  Modulo(
    titulo: 'Contas',
    icone: Icons.account_balance_outlined,
    funcoes: {Funcao.admin},
    conteudo: (perfil) => ContasPage(perfil: perfil),
  ),
  Modulo(
    titulo: 'Comissões',
    icone: Icons.percent,
    funcoes: Funcao.values.toSet(),
    conteudo: (perfil) => ComissoesPage(perfil: perfil),
  ),
  Modulo(
    titulo: 'Mecânicos e usuários',
    icone: Icons.badge_outlined,
    funcoes: {Funcao.admin},
    conteudo: (perfil) => EquipePage(perfil: perfil),
  ),
  Modulo(
    titulo: 'Parâmetros',
    icone: Icons.tune,
    funcoes: {Funcao.admin},
    conteudo: (perfil) => ParametrosPage(perfil: perfil),
  ),
  Modulo(
    titulo: 'Assinatura',
    icone: Icons.workspace_premium_outlined,
    funcoes: {Funcao.admin},
    conteudo: (perfil) => AssinaturaPage(perfil: perfil),
  ),
];

List<Modulo> modulosPara(Funcao funcao, {bool mecanicoVende = false}) => _todos
    .where((m) =>
        m.funcoes.contains(funcao) &&
        (!m.venda || funcao != Funcao.mecanico || mecanicoVende))
    .toList();
