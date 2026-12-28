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
import 'venda_detalhe_page.dart';
import 'venda_nova_page.dart';

TomEtiqueta tomStatusVenda(String status) => switch (status) {
      'concluida' => TomEtiqueta.sucesso,
      'cancelada' => TomEtiqueta.erro,
      _ => TomEtiqueta.alerta,
    };

String identificadorVenda(Json venda) {
  final codigo = codigoCurto(venda.str('id'));
  return venda.strN('numero') == null
      ? codigo
      : '#${venda.str('numero')} ($codigo)';
}

class VendasPage extends ConsumerStatefulWidget {
  const VendasPage({super.key, required this.perfil});

  final Perfil perfil;

  @override
  ConsumerState<VendasPage> createState() => _VendasPageState();
}

class _VendasPageState extends ConsumerState<VendasPage> {
  String _filtro = 'todas';

  Future<void> _nova() async {
    final id = await Navigator.of(context).push<String>(
      MaterialPageRoute(builder: (_) => VendaNovaPage(perfil: widget.perfil)),
    );
    if (id != null && mounted) _abrir(id);
  }

  void _abrir(String id) {
    Navigator.of(context).push(
      MaterialPageRoute(
          builder: (_) => VendaDetalhePage(perfil: widget.perfil, vendaId: id)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final vendas = lerTabela(ref, 'vendas');
    final itens = lerTabela(ref, 'venda_itens');
    final clientes = lerClientes(ref);
    final esquema = Theme.of(context).colorScheme;
    final texto = Theme.of(context).textTheme;

    final itensPorVenda = <String, List<Json>>{};
    for (final i in itens) {
      itensPorVenda.putIfAbsent(i.str('venda_id'), () => []).add(i);
    }
    final agora = DateTime.now();
    final lista = vendas
        .where((v) => _filtro == 'todas' || v.str('status') == _filtro)
        .toList()
      ..sort((a, b) => (b.data('created_at') ?? agora)
          .compareTo(a.data('created_at') ?? agora));

    return Scaffold(
      backgroundColor: Colors.transparent,
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _nova,
        icon: const Icon(Icons.add_shopping_cart),
        label: const Text('Nova venda'),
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
                        ...rotulosStatusVenda.entries
                            .map((e) => (e.key, e.value))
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
                        mensagem: 'Nenhuma venda registrada',
                        icone: Icons.point_of_sale)
                    : ListView.separated(
                        padding: const EdgeInsets.fromLTRB(16, 4, 16, 96),
                        itemCount: lista.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 8),
                        itemBuilder: (_, i) {
                          final v = lista[i];
                          final total = totaisVenda(
                                  v, itensPorVenda[v.str('id')] ?? const [])
                              .total;
                          return Cartao(
                            padding: const EdgeInsets.all(14),
                            onTap: () => _abrir(v.str('id')),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text('Venda ${identificadorVenda(v)}',
                                          style: texto.titleMedium),
                                      Text(
                                        '${formatarDataIso(v.strN('created_at') ?? v.strN('concluida_em'), hora: true)} · '
                                        '${clientes[v.str('cliente_id')]?.nome ?? 'Consumidor'}',
                                        style: texto.bodySmall?.copyWith(
                                            color: esquema.onSurfaceVariant),
                                      ),
                                      const SizedBox(height: 6),
                                      Etiqueta(
                                          rotulosStatusVenda[v.str('status')] ??
                                              v.str('status'),
                                          tom: tomStatusVenda(v.str('status'))),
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
