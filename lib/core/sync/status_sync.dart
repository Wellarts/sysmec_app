import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers.dart';
import '../ui/campos.dart';
import 'sync_providers.dart';

const _rotulosTabela = {
  'clientes': 'Cliente',
  'veiculos': 'Veículo',
  'ordens_servico': 'Ordem de serviço',
  'os_itens': 'Item da OS',
  'pecas': 'Peça',
  'movimentos_estoque': 'Movimento de estoque',
  'vendas': 'Venda',
  'venda_itens': 'Item da venda',
  'venda_devolucoes': 'Devolução',
  'venda_devolucao_itens': 'Item devolvido',
  'recebimentos': 'Recebimento',
  'pagamentos': 'Despesa',
  'fechamentos_caixa': 'Fechamento de caixa',
  'mecanicos': 'Mecânico',
  'comissao_regras': 'Regra de comissão',
  'fornecedores': 'Fornecedor',
  'usuarios': 'Usuário',
  'oficinas': 'Dados da oficina',
};

/// Ícone de estado da sincronização para a barra do app. Toque = abrir o painel.
class StatusSync extends ConsumerWidget {
  const StatusSync({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final fila = ref.watch(outboxProvider).valueOrNull ?? const [];
    final pendentes = fila.where((i) => i.status == 'pendente').length;
    final erros = fila.where((i) => i.status == 'erro').length;

    final IconData icone;
    final String dica;
    if (erros > 0) {
      icone = Icons.cloud_off;
      dica = '$erros alteração(ões) rejeitada(s) pelo servidor';
    } else if (pendentes > 0) {
      icone = Icons.cloud_upload_outlined;
      dica = '$pendentes alteração(ões) aguardando envio';
    } else {
      icone = Icons.cloud_done_outlined;
      dica = 'Tudo sincronizado';
    }

    return IconButton(
      icon: Badge(
        isLabelVisible: pendentes + erros > 0,
        label: Text('${pendentes + erros}'),
        child: Icon(icone),
      ),
      tooltip: dica,
      onPressed: () => showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        builder: (_) => const PainelSync(),
      ),
    );
  }
}

/// Painel de sincronização: envia agora e mostra o que o servidor rejeitou, com o motivo.
class PainelSync extends ConsumerWidget {
  const PainelSync({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final fila = ref.watch(outboxProvider).valueOrNull ?? const [];
    final pendentes = fila.where((i) => i.status == 'pendente').length;
    final rejeitadas = fila.where((i) => i.status == 'erro').toList();
    final db = ref.read(databaseProvider);
    final texto = Theme.of(context).textTheme;

    return ConstrainedBox(
      constraints:
          BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.75),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
        shrinkWrap: true,
        children: [
          Text('Sincronização', style: texto.titleLarge),
          const SizedBox(height: 4),
          Text(
            pendentes == 0 && rejeitadas.isEmpty
                ? 'Tudo sincronizado com a nuvem.'
                : '$pendentes aguardando envio, ${rejeitadas.length} rejeitada(s).',
          ),
          const SizedBox(height: 12),
          FilledButton.tonalIcon(
            onPressed: () {
              ref.read(syncEngineProvider).sincronizar();
              avisar(context, 'Sincronizando...');
            },
            icon: const Icon(Icons.sync),
            label: const Text('Sincronizar agora'),
          ),
          if (rejeitadas.isNotEmpty) ...[
            const SizedBox(height: 16),
            Text('Rejeitadas pelo servidor', style: texto.titleMedium),
            for (final item in rejeitadas)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(
                    '${_rotulosTabela[item.tabela] ?? item.tabela} (${item.operacao == 'insert' ? 'novo' : 'alteração'})'),
                subtitle: Text(item.erro ?? 'Erro desconhecido'),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      icon: const Icon(Icons.refresh),
                      tooltip: 'Tentar de novo',
                      onPressed: () async {
                        await db.reenviarOutbox(item.id);
                        ref.read(syncEngineProvider).sincronizar();
                      },
                    ),
                    IconButton(
                      icon: const Icon(Icons.delete_outline),
                      tooltip: 'Descartar',
                      onPressed: () => db.descartarOutbox(item.id),
                    ),
                  ],
                ),
              ),
          ],
        ],
      ),
    );
  }
}
