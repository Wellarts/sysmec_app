import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/data/armazem.dart';
import '../../core/sync/sync_providers.dart';
import '../../core/ui/cartao.dart';
import '../../core/util/agenda.dart';
import '../../core/util/json.dart';
import '../agenda/agenda_dados.dart';
import '../agenda/lembretes_page.dart';
import '../auth/perfil.dart';
import '../equipe/revisao_alteracoes_page.dart';
import '../ordens_servico/os_abertas_page.dart';
import '../veiculos/revisoes_page.dart';
import 'modulos.dart';
import 'movimento_do_dia.dart';

/// Tela inicial: saudação, cartão de resumo, indicadores, grade de módulos,
/// os botões de ação principais e o movimento do dia.
class InicioPage extends ConsumerWidget {
  const InicioPage({
    super.key,
    required this.perfil,
    required this.modulos,
    required this.aoAbrirModulo,
    required this.aoNovaOs,
    this.aoNovaVenda,
  });

  final Perfil perfil;
  final List<Modulo> modulos;
  final void Function(Modulo modulo) aoAbrirModulo;
  final VoidCallback aoNovaOs;

  /// null quando a função não pode vender (mecânico sem permissão).
  final VoidCallback? aoNovaVenda;

  String _saudacao() {
    final hora = DateTime.now().hour;
    if (hora < 12) return 'Bom dia';
    if (hora < 18) return 'Boa tarde';
    return 'Boa noite';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final esquema = Theme.of(context).colorScheme;
    final texto = Theme.of(context).textTheme;

    final fila = ref.watch(outboxProvider).valueOrNull ?? const [];
    final pendentes = fila.where((i) => i.status == 'pendente').length;
    final erros = fila.where((i) => i.status == 'erro').length;
    final osEmAberto = lerTabela(ref, 'ordens_servico')
        .where((o) =>
            o.str('status') != 'entregue' && o.str('status') != 'cancelada')
        .length;

    // O mecânico não fala com o cliente nem altera o cadastro do veículo.
    final revisoes =
        perfil.funcao == Funcao.mecanico ? 0 : lerRevisoes(ref).length;
    final agora = DateTime.now();
    final agenda = lerAgenda(ref, perfil);
    final hoje = agendadosPara(agenda, agora).length;
    final lembretes = perfil.funcao == Funcao.mecanico
        ? 0
        : lembretesPendentes(agenda, agora).length;
    final paraConferir = perfil.funcao == Funcao.admin
        ? lerAlteracoesParaRevisar(ref).length
        : 0;

    final String tituloResumo;
    final String subtituloResumo;
    if (erros > 0) {
      tituloResumo = 'Atenção às alterações';
      subtituloResumo = '$erros alteração(ões) rejeitada(s) pelo servidor.';
    } else if (pendentes > 0) {
      tituloResumo = 'Enviando seus dados';
      subtituloResumo =
          '$pendentes alteração(ões) aguardando envio para a nuvem.';
    } else {
      tituloResumo = 'Tudo em dia';
      subtituloResumo = 'Seus dados estão sincronizados com a nuvem.';
    }

    final primeiroNome = perfil.nome.trim().split(' ').first;

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: double.infinity),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          children: [
            // Saudação
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('${_saudacao()},',
                          style: texto.bodyLarge
                              ?.copyWith(color: esquema.onSurfaceVariant)),
                      Text('$primeiroNome!',
                          style: texto.headlineMedium
                              ?.copyWith(fontWeight: FontWeight.w600)),
                    ],
                  ),
                ),
                Chip(
                  avatar: const Icon(Icons.verified_user_outlined, size: 18),
                  label: Text(perfil.funcao.rotulo),
                ),
              ],
            ),
            const SizedBox(height: 16),

            // Cartão de destaque
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(24),
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    esquema.primary,
                    esquema.brightness == Brightness.dark
                        ? const Color(0xFFE0903A)
                        : Color.lerp(esquema.primary, Colors.black, 0.28)!
                  ],
                ),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(tituloResumo,
                            style: texto.titleLarge?.copyWith(
                                color: esquema.onPrimary,
                                fontWeight: FontWeight.w600)),
                        const SizedBox(height: 6),
                        Text(subtituloResumo,
                            style: texto.bodyMedium
                                ?.copyWith(color: esquema.onPrimary)),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  Icon(Icons.build_circle_outlined,
                      size: 72, color: esquema.onPrimary.withAlpha(190)),
                ],
              ),
            ),
            const SizedBox(height: 12),

            // Indicador: OS em aberto (largura total) -> lista das OS em aberto
            _Indicador(
              icone: Icons.build_outlined,
              valor: '$osEmAberto',
              rotulo: 'OS em aberto',
              aoTocar: () => Navigator.of(context).push(MaterialPageRoute(
                  builder: (_) => OsAbertasPage(perfil: perfil))),
            ),
            if (hoje > 0) ...[
              const SizedBox(height: 12),
              _Indicador(
                icone: Icons.event_outlined,
                valor: '$hoje',
                rotulo: 'Agendamentos para hoje',
                aoTocar: () => aoAbrirModulo(
                    modulos.firstWhere((m) => m.titulo == 'Agenda')),
              ),
            ],
            if (lembretes > 0) ...[
              const SizedBox(height: 12),
              _Indicador(
                icone: Icons.send_outlined,
                valor: '$lembretes',
                rotulo: 'Lembretes de amanhã para enviar',
                aoTocar: () => Navigator.of(context).push(MaterialPageRoute(
                    builder: (_) => LembretesPage(perfil: perfil))),
              ),
            ],
            if (revisoes > 0) ...[
              const SizedBox(height: 12),
              _Indicador(
                icone: Icons.notifications_active_outlined,
                valor: '$revisoes',
                rotulo: 'Revisões para lembrar',
                aoTocar: () => Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => const RevisoesPage())),
              ),
            ],
            if (paraConferir > 0) ...[
              const SizedBox(height: 12),
              _Indicador(
                icone: Icons.fact_check_outlined,
                valor: '$paraConferir',
                rotulo: 'Alterações de usuário desativado para conferir',
                aoTocar: () => Navigator.of(context).push(MaterialPageRoute(
                    builder: (_) => const RevisaoAlteracoesPage())),
              ),
            ],
            const SizedBox(height: 20),

            // Módulos
            Text('Módulos',
                style:
                    texto.titleMedium?.copyWith(fontWeight: FontWeight.w600)),
            const SizedBox(height: 12),
            LayoutBuilder(builder: (context, restricoes) {
              final colunas = (restricoes.maxWidth / 112).floor().clamp(3, 14);
              return GridView.count(
                crossAxisCount: colunas,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                mainAxisSpacing: 12,
                crossAxisSpacing: 12,
                childAspectRatio: 0.82,
                children: [
                  for (final (i, m) in modulos.indexed)
                    _ModuloTile(
                      modulo: m,
                      destaque: i.isOdd,
                      aoTocar: () => aoAbrirModulo(m),
                    ),
                ],
              );
            }),
            const SizedBox(height: 20),

            // Ações principais
            LayoutBuilder(builder: (context, restricoes) {
              final estreito = restricoes.maxWidth < 520;
              return Row(
                children: [
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: aoNovaOs,
                      icon: const Icon(Icons.build_circle_outlined),
                      label:
                          Text(estreito ? 'Nova OS' : 'Nova ordem de serviço'),
                    ),
                  ),
                  if (aoNovaVenda != null) ...[
                    const SizedBox(width: 12),
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: aoNovaVenda,
                        icon: const Icon(Icons.point_of_sale),
                        label: const Text('Nova venda'),
                      ),
                    ),
                  ],
                ],
              );
            }),

            // Os valores da oficina não aparecem para o mecânico.
            if (perfil.funcao != Funcao.mecanico) ...[
              const SizedBox(height: 20),
              Text('Movimento do dia',
                  style:
                      texto.titleMedium?.copyWith(fontWeight: FontWeight.w600)),
              const SizedBox(height: 12),
              MovimentoDoDia(
                perfil: perfil,
                aoAbrir: (titulo) => aoAbrirModulo(
                    modulos.firstWhere((m) => m.titulo == titulo)),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _Indicador extends StatelessWidget {
  const _Indicador({
    required this.icone,
    required this.valor,
    required this.rotulo,
    this.aoTocar,
  });

  final IconData icone;
  final String valor;
  final String rotulo;
  final VoidCallback? aoTocar;

  @override
  Widget build(BuildContext context) {
    final esquema = Theme.of(context).colorScheme;
    final texto = Theme.of(context).textTheme;
    return Cartao(
      onTap: aoTocar,
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: esquema.primaryContainer,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Icon(icone, color: esquema.primary),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(valor,
                    style: texto.titleLarge
                        ?.copyWith(fontWeight: FontWeight.w600)),
                Text(rotulo,
                    style: texto.bodySmall
                        ?.copyWith(color: esquema.onSurfaceVariant)),
              ],
            ),
          ),
          if (aoTocar != null) const Icon(Icons.chevron_right),
        ],
      ),
    );
  }
}

class _ModuloTile extends StatelessWidget {
  const _ModuloTile(
      {required this.modulo, required this.destaque, required this.aoTocar});

  final Modulo modulo;
  final bool destaque;
  final VoidCallback aoTocar;

  @override
  Widget build(BuildContext context) {
    final esquema = Theme.of(context).colorScheme;
    final texto = Theme.of(context).textTheme;
    return Opacity(
      opacity: modulo.pronto ? 1 : 0.6,
      child: Cartao(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 12),
        onTap: aoTocar,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                color: esquema.primaryContainer,
                borderRadius: BorderRadius.circular(16),
              ),
              child: Icon(modulo.icone, color: esquema.primary),
            ),
            const SizedBox(height: 8),
            // Uma palavra só encolhe para caber, em vez de quebrar no meio.
            // O mesmo vale para quem usa a letra do aparelho bem grande.
            // Reserva sempre duas linhas: assim os ícones ficam na mesma altura.
            Flexible(
              child: SizedBox(
                height: MediaQuery.textScalerOf(context).scale(32),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.topCenter,
                  child: Text(
                    modulo.titulo.contains(' ')
                        ? modulo.titulo.replaceFirst(RegExp(r' (?=\S+$)'), '\n')
                        : modulo.titulo,
                    textAlign: TextAlign.center,
                    style: texto.labelMedium,
                  ),
                ),
              ),
            ),
            if (!modulo.pronto)
              Text('Em breve',
                  style: texto.labelSmall
                      ?.copyWith(color: esquema.onSurfaceVariant)),
          ],
        ),
      ),
    );
  }
}
