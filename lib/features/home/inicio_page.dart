import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/data/armazem.dart';
import '../../core/sync/sync_providers.dart';
import '../../core/ui/cartao.dart';
import '../../core/util/json.dart';
import '../auth/perfil.dart';
import '../clientes/clientes_repository.dart';
import 'modulos.dart';

/// Tela inicial: saudação, cartão de resumo, indicadores, grade de módulos e
/// o botão de ação principal.
class InicioPage extends ConsumerWidget {
  const InicioPage({
    super.key,
    required this.perfil,
    required this.modulos,
    required this.aoAbrirModulo,
    required this.aoNovoCliente,
    required this.aoNovaOs,
    this.aoNovaVenda,
  });

  final Perfil perfil;
  final List<Modulo> modulos;
  final void Function(Modulo modulo) aoAbrirModulo;
  final VoidCallback aoNovoCliente;
  final VoidCallback aoNovaOs;

  /// null quando a função não pode vender (mecânico).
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
    final totalClientes = ref.watch(totalClientesProvider).valueOrNull;
    final osEmAberto = lerTabela(ref, 'ordens_servico')
        .where((o) =>
            o.str('status') != 'entregue' && o.str('status') != 'cancelada')
        .length;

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
        constraints: const BoxConstraints(maxWidth: 900),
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
                              ?.copyWith(fontWeight: FontWeight.w700)),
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
                    Color.lerp(esquema.primary, Colors.black, 0.28)!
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
                                fontWeight: FontWeight.w700)),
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

            // Indicadores
            Row(
              children: [
                Expanded(
                  child: _Indicador(
                    icone: Icons.people_alt_outlined,
                    valor: totalClientes?.toString() ?? '–',
                    rotulo: 'Clientes',
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _Indicador(
                    icone: Icons.build_outlined,
                    valor: '$osEmAberto',
                    rotulo: 'OS em aberto',
                    destaque: true,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 20),

            // Módulos
            Text('Módulos',
                style:
                    texto.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
            const SizedBox(height: 12),
            LayoutBuilder(builder: (context, restricoes) {
              final colunas = (restricoes.maxWidth / 104).floor().clamp(3, 8);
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
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: aoNovaOs,
                icon: const Icon(Icons.build_circle_outlined),
                label: const Text('Nova ordem de serviço'),
              ),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                if (aoNovaVenda != null)
                  FilledButton.tonalIcon(
                    onPressed: aoNovaVenda,
                    icon: const Icon(Icons.point_of_sale),
                    label: const Text('Nova venda'),
                  ),
                FilledButton.tonalIcon(
                  onPressed: aoNovoCliente,
                  icon: const Icon(Icons.person_add_alt_1),
                  label: const Text('Novo cliente'),
                ),
              ],
            ),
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
    this.destaque = false,
  });

  final IconData icone;
  final String valor;
  final String rotulo;
  final bool destaque;

  @override
  Widget build(BuildContext context) {
    final esquema = Theme.of(context).colorScheme;
    final texto = Theme.of(context).textTheme;
    return Cartao(
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: destaque
                  ? esquema.tertiaryContainer
                  : esquema.primaryContainer,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Icon(icone,
                color: destaque
                    ? esquema.onTertiaryContainer
                    : esquema.onPrimaryContainer),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(valor,
                    style: texto.titleLarge
                        ?.copyWith(fontWeight: FontWeight.w700)),
                Text(rotulo,
                    style: texto.bodySmall
                        ?.copyWith(color: esquema.onSurfaceVariant)),
              ],
            ),
          ),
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
                color: destaque
                    ? esquema.tertiaryContainer
                    : esquema.primaryContainer,
                borderRadius: BorderRadius.circular(16),
              ),
              child: Icon(modulo.icone,
                  color: destaque
                      ? esquema.onTertiaryContainer
                      : esquema.onPrimaryContainer),
            ),
            const SizedBox(height: 8),
            Text(
              modulo.titulo,
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: texto.labelMedium,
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
