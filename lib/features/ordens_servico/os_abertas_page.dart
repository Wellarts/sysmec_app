import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/data/armazem.dart';
import '../../core/data/consultas.dart';
import '../../core/ui/campos.dart';
import '../../core/ui/cartao.dart';
import '../../core/util/calculos.dart';
import '../../core/util/formatos.dart';
import '../../core/util/json.dart';
import '../auth/perfil.dart';
import 'os_detalhe_page.dart';
import 'os_page.dart';

/// Ordens de serviço em aberto (não entregues nem canceladas), em cartões.
/// Tocar no cartão abre a OS.
class OsAbertasPage extends ConsumerWidget {
  const OsAbertasPage({super.key, required this.perfil});

  final Perfil perfil;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final itens = lerTabela(ref, 'os_itens');
    final clientes = lerClientes(ref);
    final veiculos = porId(lerTabela(ref, 'veiculos'));
    final esquema = Theme.of(context).colorScheme;
    final texto = Theme.of(context).textTheme;

    final itensPorOs = <String, List<Json>>{};
    for (final i in itens) {
      itensPorOs.putIfAbsent(i.str('os_id'), () => []).add(i);
    }

    // As mais antigas primeiro: são as que esperam há mais tempo.
    final agora = DateTime.now();
    final lista = lerTabela(ref, 'ordens_servico')
        .where((o) =>
            o.str('status') != 'entregue' && o.str('status') != 'cancelada')
        .toList()
      ..sort((a, b) => (a.data('created_at') ?? agora)
          .compareTo(b.data('created_at') ?? agora));

    return Scaffold(
      appBar: AppBar(title: Text('OS em aberto (${lista.length})')),
      body: lista.isEmpty
          ? const EstadoVazio(
              mensagem: 'Nenhuma OS em aberto', icone: Icons.build_outlined)
          : Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: double.infinity),
                child: ListView.separated(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
                  itemCount: lista.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 8),
                  itemBuilder: (_, i) {
                    final os = lista[i];
                    final total =
                        totaisOs(os, itensPorOs[os.str('id')] ?? const [])
                            .total;
                    final criada = os.data('created_at');
                    return Cartao(
                      padding: const EdgeInsets.all(14),
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute(
                            builder: (_) => OsDetalhePage(
                                perfil: perfil, osId: os.str('id'))),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                    'OS ${numeroOs(os)} · ${clientes[os.str('cliente_id')]?.nome ?? '-'}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: texto.titleMedium),
                                Text(
                                    rotuloVeiculo(
                                        veiculos[os.str('veiculo_id')]),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: texto.bodySmall?.copyWith(
                                        color: esquema.onSurfaceVariant)),
                                if (criada != null)
                                  Text('Aberta em ${formatarData(criada)}',
                                      style: texto.bodySmall?.copyWith(
                                          color: esquema.onSurfaceVariant)),
                                const SizedBox(height: 6),
                                Etiqueta(
                                    rotulosStatusOs[os.str('status')] ??
                                        os.str('status'),
                                    tom: tomStatusOs(os.str('status'))),
                              ],
                            ),
                          ),
                          Text(formatarMoeda(total), style: texto.titleSmall),
                          const Icon(Icons.chevron_right),
                        ],
                      ),
                    );
                  },
                ),
              ),
            ),
    );
  }
}
