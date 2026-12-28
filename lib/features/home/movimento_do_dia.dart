import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/data/armazem.dart';
import '../../core/ui/cartao.dart';
import '../../core/util/formatos.dart';
import '../../core/util/resumo_dia.dart';
import '../auth/perfil.dart';

/// Faturamento, recebimentos e pagamentos de hoje, com os últimos 7 dias em barras.
/// Pagamentos só para o administrador, que é quem recebe esses dados.
class MovimentoDoDia extends ConsumerWidget {
  const MovimentoDoDia(
      {super.key, required this.perfil, required this.aoAbrir});

  final Perfil perfil;

  /// Abre o módulo com este título.
  final void Function(String titulo) aoAbrir;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final agora = DateTime.now();
    final faturamento = faturamentoDiario(
      agora: agora,
      ordens: lerTabela(ref, 'ordens_servico'),
      vendas: lerTabela(ref, 'vendas'),
      itensVenda: lerTabela(ref, 'venda_itens'),
      devolucoes: lerTabela(ref, 'venda_devolucoes'),
      itensDevolucao: lerTabela(ref, 'venda_devolucao_itens'),
    );
    final cartoes = [
      CartaoDoDia(
        titulo: 'Faturamento do dia',
        explicacao: 'OS concluídas e vendas',
        icone: Icons.trending_up,
        resumo: faturamento,
      ),
      CartaoDoDia(
        titulo: 'Recebimentos do dia',
        explicacao: 'O que entrou',
        icone: Icons.payments_outlined,
        resumo: recebimentosDiarios(agora, lerTabela(ref, 'recebimentos')),
        aoTocar: () => aoAbrir('Recebimentos'),
      ),
      if (perfil.funcao == Funcao.admin)
        CartaoDoDia(
          titulo: 'Pagamentos do dia',
          explicacao: 'O que saiu',
          icone: Icons.receipt_long_outlined,
          resumo: pagamentosDiarios(agora, lerTabela(ref, 'pagamentos')),
          aoTocar: () => aoAbrir('Pagamentos'),
        ),
    ];
    return LayoutBuilder(builder: (context, restricoes) {
      if (restricoes.maxWidth < 700) {
        return Column(
          children: [
            for (final (i, c) in cartoes.indexed) ...[
              if (i > 0) const SizedBox(height: 12),
              c,
            ],
          ],
        );
      }
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final (i, c) in cartoes.indexed) ...[
            if (i > 0) const SizedBox(width: 12),
            Expanded(child: c),
          ],
        ],
      );
    });
  }
}

class CartaoDoDia extends StatelessWidget {
  const CartaoDoDia({
    super.key,
    required this.titulo,
    required this.explicacao,
    required this.icone,
    required this.resumo,
    this.aoTocar,
  });

  final String titulo;
  final String explicacao;
  final IconData icone;
  final ResumoDiario resumo;
  final VoidCallback? aoTocar;

  @override
  Widget build(BuildContext context) {
    final esquema = Theme.of(context).colorScheme;
    final texto = Theme.of(context).textTheme;
    final suave = texto.bodySmall?.copyWith(color: esquema.onSurfaceVariant);
    final n = resumo.quantidadeHoje;
    return Cartao(
      onTap: aoTocar,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(icone, size: 20, color: esquema.primary),
              const SizedBox(width: 8),
              Expanded(child: Text(titulo, style: texto.titleSmall)),
              if (aoTocar != null) const Icon(Icons.chevron_right, size: 20),
            ],
          ),
          const SizedBox(height: 8),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(formatarMoeda(resumo.hoje),
                style:
                    texto.headlineSmall?.copyWith(fontWeight: FontWeight.w700)),
          ),
          Text('$explicacao · $n ${n == 1 ? 'lançamento' : 'lançamentos'} hoje',
              style: suave),
          Text('Ontem: ${formatarMoeda(resumo.ontem)}', style: suave),
          const SizedBox(height: 16),
          _Barras(resumo),
          const SizedBox(height: 8),
          Text('Últimos 7 dias', style: suave),
        ],
      ),
    );
  }
}

/// Uma barra por dia; a de hoje em destaque. Passe o mouse (ou segure) para ver o valor.
class _Barras extends StatelessWidget {
  const _Barras(this.resumo);

  static const _altura = 72.0;

  final ResumoDiario resumo;

  @override
  Widget build(BuildContext context) {
    final esquema = Theme.of(context).colorScheme;
    final texto = Theme.of(context).textTheme;
    final maior = resumo.valores.fold<int>(0, (m, v) => v > m ? v : m);
    final ultimo = resumo.valores.length - 1;

    double altura(int valor) {
      if (maior == 0 || valor <= 0) return 0;
      final h = _altura * valor / maior;
      return h < 3 ? 3 : h; // valor pequeno continua visível
    }

    return Row(
      children: [
        for (final (i, v) in resumo.valores.indexed)
          Expanded(
            child: Tooltip(
              message: descricaoDoDia(resumo.dias[i], v),
              child: Column(
                children: [
                  Container(
                    height: _altura + 1,
                    alignment: Alignment.bottomCenter,
                    decoration: BoxDecoration(
                      border: Border(
                          bottom: BorderSide(color: esquema.outlineVariant)),
                    ),
                    child: Container(
                      height: altura(v),
                      margin: const EdgeInsets.symmetric(horizontal: 4),
                      constraints: const BoxConstraints(maxWidth: 24),
                      decoration: BoxDecoration(
                        color: i == ultimo
                            ? esquema.primary
                            : esquema.primary.withAlpha(110),
                        borderRadius: const BorderRadius.vertical(
                            top: Radius.circular(4)),
                      ),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    i == ultimo ? 'hoje' : diaDaSemana(resumo.dias[i]),
                    maxLines: 1,
                    style: texto.labelSmall?.copyWith(
                      color: i == ultimo
                          ? esquema.onSurface
                          : esquema.onSurfaceVariant,
                      fontWeight: i == ultimo ? FontWeight.w700 : null,
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}
