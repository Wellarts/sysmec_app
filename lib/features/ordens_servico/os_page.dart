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
import 'os_form_page.dart';

TomEtiqueta tomStatusOs(String status) => switch (status) {
      'aprovada' || 'em_andamento' => TomEtiqueta.destaque,
      'aguardando_peca' => TomEtiqueta.alerta,
      'concluida' || 'entregue' => TomEtiqueta.sucesso,
      'cancelada' => TomEtiqueta.erro,
      _ => TomEtiqueta.neutro,
    };

String numeroOs(Json os) =>
    os.strN('numero') == null ? 'nova' : '#${os.str('numero')}';

class OsPage extends ConsumerStatefulWidget {
  const OsPage({super.key, required this.perfil});

  final Perfil perfil;

  @override
  ConsumerState<OsPage> createState() => _OsPageState();
}

class _OsPageState extends ConsumerState<OsPage> {
  String _filtro = 'todas';

  Future<void> _nova() async {
    final id = await Navigator.of(context).push<String>(
      MaterialPageRoute(builder: (_) => OsFormPage(perfil: widget.perfil)),
    );
    if (id != null && mounted) _abrir(id);
  }

  void _abrir(String id) {
    Navigator.of(context).push(
      MaterialPageRoute(
          builder: (_) => OsDetalhePage(perfil: widget.perfil, osId: id)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final todas = lerTabela(ref, 'ordens_servico');
    final itens = lerTabela(ref, 'os_itens');
    final clientes = lerClientes(ref);
    final veiculos = porId(lerTabela(ref, 'veiculos'));
    final esquema = Theme.of(context).colorScheme;
    final texto = Theme.of(context).textTheme;

    final itensPorOs = <String, List<Json>>{};
    for (final i in itens) {
      itensPorOs.putIfAbsent(i.str('os_id'), () => []).add(i);
    }

    final agora = DateTime.now();
    final lista = todas
        .where((o) => _filtro == 'todas' || o.str('status') == _filtro)
        .toList()
      ..sort((a, b) => (b.data('created_at') ?? agora)
          .compareTo(a.data('created_at') ?? agora));

    return Scaffold(
      backgroundColor: Colors.transparent,
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _nova,
        icon: const Icon(Icons.add),
        label: const Text('Nova OS'),
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: double.infinity),
          child: Column(
            children: [
              SizedBox(
                width: double.infinity,
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                  child: Row(
                    children: [
                      for (final e in [
                        ('todas', 'Todas'),
                        ...rotulosStatusOs.entries.map((e) => (e.key, e.value))
                      ])
                        Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: ChoiceChip(
                            label: Text(e.$2),
                            selected: _filtro == e.$1,
                            onSelected: (_) => setState(() => _filtro = e.$1),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              Expanded(
                child: lista.isEmpty
                    ? const EstadoVazio(
                        mensagem: 'Nenhuma ordem de serviço',
                        icone: Icons.build_outlined)
                    : ListView.separated(
                        padding: const EdgeInsets.fromLTRB(16, 4, 16, 96),
                        itemCount: lista.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 8),
                        itemBuilder: (_, i) {
                          final os = lista[i];
                          final total =
                              totaisOs(os, itensPorOs[os.str('id')] ?? const [])
                                  .total;
                          return Cartao(
                            padding: const EdgeInsets.all(14),
                            onTap: () => _abrir(os.str('id')),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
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
                                      const SizedBox(height: 6),
                                      Etiqueta(
                                          rotulosStatusOs[os.str('status')] ??
                                              os.str('status'),
                                          tom: tomStatusOs(os.str('status'))),
                                    ],
                                  ),
                                ),
                                Text(formatarMoeda(total),
                                    style: texto.titleSmall),
                              ],
                            ),
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
