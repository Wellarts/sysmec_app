import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/data/armazem.dart';
import '../../core/ui/seletor.dart';
import '../../core/ui/campos.dart';
import '../../core/ui/cartao.dart';
import '../../core/ui/leitor_codigo.dart';
import '../../core/util/busca.dart';
import '../../core/util/codigo_barras.dart';
import '../../core/util/formatos.dart';
import '../../core/util/json.dart';
import '../auth/perfil.dart';
import 'compra_page.dart';
import 'fornecedores_page.dart';
import 'peca_form_page.dart';

double disponivel(Json peca) =>
    peca.decimal('estoque_atual') - peca.decimal('estoque_reservado');

class PecasPage extends ConsumerStatefulWidget {
  const PecasPage({super.key, required this.perfil});

  final Perfil perfil;

  @override
  ConsumerState<PecasPage> createState() => _PecasPageState();
}

class _PecasPageState extends ConsumerState<PecasPage> {
  String _busca = '';

  bool get _gerencia => widget.perfil.funcao != Funcao.mecanico;

  void _abrir([String? id]) {
    Navigator.of(context).push(
      MaterialPageRoute(
          builder: (_) => PecaFormPage(perfil: widget.perfil, pecaId: id)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final pecas = lerTabela(ref, 'pecas');
    final esquema = Theme.of(context).colorScheme;
    final texto = Theme.of(context).textTheme;

    final lista = pecas
        .where((p) =>
            encontra(
                '${p.str('nome')} ${p.str('sku')} ${p.str('codigo_barras')}',
                _busca) ||
            mesmoCodigo(p.strN('codigo_barras'), _busca))
        .toList()
      ..sort((a, b) =>
          normalizar(a.str('nome')).compareTo(normalizar(b.str('nome'))));

    return Scaffold(
      backgroundColor: Colors.transparent,
      floatingActionButton: _gerencia
          ? FloatingActionButton.extended(
              onPressed: () => _abrir(),
              icon: const Icon(Icons.add),
              label: const Text('Nova peça'),
            )
          : null,
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: double.infinity),
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                child: CampoBuscaCodigo(
                  dica: 'Nome, código ou código de barras',
                  aoMudar: (v) => setState(() => _busca = v),
                  aoLer: (_) {},
                ),
              ),
              if (_gerencia)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  // Tela estreita: os botões dividem a largura e o texto encolhe.
                  child: Row(
                    children: [
                      Flexible(
                          child: OutlinedButton.icon(
                        onPressed: () => Navigator.of(context).push(
                          MaterialPageRoute(
                              builder: (_) =>
                                  FornecedoresPage(perfil: widget.perfil)),
                        ),
                        icon: const Icon(Icons.local_shipping_outlined),
                        label: const RotuloSeletor('Fornecedores'),
                      )),
                      if (widget.perfil.funcao == Funcao.admin) ...[
                        const SizedBox(width: 8),
                        Flexible(
                            child: FilledButton.tonalIcon(
                          onPressed: () => Navigator.of(context).push(
                            MaterialPageRoute(
                                builder: (_) =>
                                    CompraPage(perfil: widget.perfil)),
                          ),
                          icon: const Icon(Icons.add_shopping_cart),
                          label: const RotuloSeletor('Registrar compra'),
                        )),
                      ],
                    ],
                  ),
                ),
              Expanded(
                child: lista.isEmpty
                    ? const EstadoVazio(
                        mensagem: 'Nenhuma peça encontrada',
                        icone: Icons.inventory_2_outlined)
                    : ListView.separated(
                        padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
                        itemCount: lista.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 8),
                        itemBuilder: (_, i) {
                          final p = lista[i];
                          final disp = disponivel(p);
                          final minimo = p.decimal('estoque_minimo');
                          final baixo = minimo > 0 &&
                              p.decimal('estoque_atual') <= minimo;
                          return Cartao(
                            padding: const EdgeInsets.all(14),
                            onTap: () => _abrir(p.str('id')),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(p.str('nome'),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: texto.titleMedium),
                                      Text(
                                        [
                                          if (p.strN('sku') != null)
                                            p.str('sku'),
                                          'Disponível: ${formatarQuantidade(disp)} ${p.str('unidade', 'un')}',
                                          if (p.decimal('estoque_reservado') >
                                              0)
                                            'reservado ${formatarQuantidade(p.decimal('estoque_reservado'))}',
                                        ].join(' · '),
                                        style: texto.bodySmall?.copyWith(
                                            color: esquema.onSurfaceVariant),
                                      ),
                                      if (baixo || !p.flag('ativo')) ...[
                                        const SizedBox(height: 6),
                                        Wrap(spacing: 6, children: [
                                          if (baixo)
                                            const Etiqueta('Estoque baixo',
                                                tom: TomEtiqueta.alerta),
                                          if (!p.flag('ativo'))
                                            const Etiqueta('Inativa'),
                                        ]),
                                      ],
                                    ],
                                  ),
                                ),
                                Text(
                                    formatarMoeda(
                                        p.inteiro('preco_venda_centavos')),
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
