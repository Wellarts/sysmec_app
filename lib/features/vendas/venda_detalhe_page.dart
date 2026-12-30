import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/tema.dart';
import '../../core/data/armazem.dart';
import '../../core/data/consultas.dart';
import '../../core/ui/campos.dart';
import '../../core/ui/cartao.dart';
import '../../core/ui/documento_pdf.dart';
import '../../core/util/calculos.dart';
import '../../core/util/documentos.dart';
import '../../core/util/formatos.dart';
import '../../core/util/json.dart';
import '../auth/perfil.dart';
import 'vendas_page.dart';

class VendaDetalhePage extends ConsumerWidget {
  const VendaDetalhePage(
      {super.key, required this.perfil, required this.vendaId});

  final Perfil perfil;
  final String vendaId;

  Future<void> _cancelar(
      BuildContext context, WidgetRef ref, bool concluida) async {
    final ok = await confirmar(context,
        titulo: 'Cancelar a venda?',
        mensagem: concluida
            ? 'As peças voltam ao estoque e os recebimentos são estornados.'
            : 'Esta venda não foi concluída: não houve baixa no estoque nem '
                'entrada no caixa. Os pagamentos dela serão estornados.',
        confirmacao: 'Cancelar venda');
    if (!ok) return;
    await ref
        .read(armazemProvider)
        .atualizar('vendas', vendaId, {'status': 'cancelada'});
    if (context.mounted) avisar(context, 'Venda cancelada.');
  }

  Future<void> _devolver(BuildContext context, WidgetRef ref, List<Json> itens,
      Map<String, Json> pecas, List<Json> devolvidos) async {
    final controles = <String, TextEditingController>{};
    final maximos = <String, double>{};
    for (final i in itens) {
      final ja = devolvidos
          .where((d) => d.str('venda_item_id') == i.str('id'))
          .fold<double>(0, (s, d) => s + d.decimal('quantidade'));
      maximos[i.str('id')] = i.decimal('quantidade') - ja;
      controles[i.str('id')] = TextEditingController();
    }
    final motivo = TextEditingController();
    final confirmou = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Devolução'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final i in itens)
                if ((maximos[i.str('id')] ?? 0) > 0)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: TextField(
                      controller: controles[i.str('id')],
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      decoration: decoracaoCampo(
                        ctx,
                        '${pecas[i.str('peca_id')]?.str('nome') ?? 'Peça'} (até ${formatarQuantidade(maximos[i.str('id')]!)})',
                      ),
                    ),
                  ),
              CampoTexto(controlador: motivo, rotulo: 'Motivo'),
            ],
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancelar')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Registrar devolução')),
        ],
      ),
    );

    final quantidades = <String, double>{};
    for (final e in controles.entries) {
      final q = lerQuantidade(e.value.text);
      final maximo = maximos[e.key] ?? 0;
      if (q != null) quantidades[e.key] = q > maximo ? maximo : q;
    }
    final textoMotivo = vazioParaNulo(motivo.text);

    if (confirmou != true) return;
    if (quantidades.isEmpty) {
      if (context.mounted) avisar(context, 'Informe a quantidade a devolver.');
      return;
    }
    final armazem = ref.read(armazemProvider);
    await armazem.emLote(() async {
      final devolucaoId = await armazem.inserir('venda_devolucoes', {
        'oficina_id': perfil.oficinaId,
        'venda_id': vendaId,
        'motivo': textoMotivo,
      });
      for (final e in quantidades.entries) {
        await armazem.inserir('venda_devolucao_itens', {
          'oficina_id': perfil.oficinaId,
          'devolucao_id': devolucaoId,
          'venda_item_id': e.key,
          'quantidade': e.value,
        });
      }
    });
    if (context.mounted) avisar(context, 'Devolução registrada.');
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final venda = lerTabela(ref, 'vendas')
        .where((v) => v.str('id') == vendaId)
        .firstOrNull;
    if (venda == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Venda')),
        body: const EstadoVazio(
            mensagem: 'Venda não encontrada. Se ela acabou de ser registrada, '
                'veja o motivo no ícone da nuvem, na tela inicial.'),
      );
    }
    final itens = lerTabela(ref, 'venda_itens')
        .where((i) => i.str('venda_id') == vendaId && i['deleted_at'] == null)
        .toList();
    final recebimentos = lerTabela(ref, 'recebimentos')
        .where((r) => r.str('venda_id') == vendaId && r['deleted_at'] == null)
        .toList();
    final devolucoes = lerTabela(ref, 'venda_devolucoes')
        .where((d) => d.str('venda_id') == vendaId)
        .toList();
    final idsDevolucoes = devolucoes.map((d) => d.str('id')).toSet();
    final itensDevolvidos = lerTabela(ref, 'venda_devolucao_itens')
        .where((d) =>
            idsDevolucoes.contains(d.str('devolucao_id')) &&
            d['deleted_at'] == null)
        .toList();
    final pecas = porId(lerTabela(ref, 'pecas'));
    final usuarios = porId(lerTabela(ref, 'usuarios'));
    final cliente = lerClientes(ref)[venda.strN('cliente_id') ?? ''];
    final esquema = Theme.of(context).colorScheme;
    final texto = Theme.of(context).textTheme;

    final status = venda.str('status');
    final totais = totaisVenda(venda, itens);
    final cab = dadosOficina(lerOficina(ref));
    final vendedor = usuarios[venda.strN('vendedor_id') ?? '']?.str('nome') ??
        (venda.strN('vendedor_id') == null ? perfil.nome : null);

    String nomeDevolvido(Json d) =>
        pecas[itens
                    .where((i) => i.str('id') == d.str('venda_item_id'))
                    .firstOrNull
                    ?.str('peca_id') ??
                '']
            ?.str('nome') ??
        'Peça';
    final avisos = avisosComprovante(status, [
      for (final d in itensDevolvidos)
        (nome: nomeDevolvido(d), quantidade: d.decimal('quantidade')),
    ]);

    final documento = DocumentoComercial(
      titulo: avisos.titulo,
      observacao: avisos.observacao,
      oficina: cab.nome,
      documentoOficina: cab.documento,
      telefoneOficina: cab.telefone,
      enderecoOficina: cab.endereco,
      logoOficina: cab.logo,
      identificador: identificadorVenda(venda),
      data: venda.data('concluida_em') ??
          venda.data('created_at') ??
          DateTime.now(),
      cliente: cliente?.nome,
      vendedor: vendedor,
      linhas: [
        for (final i in itens)
          LinhaDoc(
            descricao: pecas[i.str('peca_id')]?.str('nome') ?? 'Peça',
            quantidade: i.decimal('quantidade'),
            unitarioCentavos: i.inteiro('preco_unitario_centavos'),
            totalCentavos: valorItem(i, preco: 'preco_unitario_centavos'),
          ),
      ],
      subtotalCentavos: totais.subtotal,
      descontoCentavos: totais.desconto,
      totalCentavos: totais.total,
      pagamentos: [
        for (final r
            in recebimentos.where((r) => r.str('status') != 'estornado'))
          PagamentoDoc(r.str('forma'), r.inteiro('valor_centavos'),
              r.str('status') == 'recebido' ? null : 'a receber'),
      ],
    );

    final gerencia = perfil.funcao != Funcao.mecanico;

    return Scaffold(
      appBar: AppBar(title: Text('Venda ${identificadorVenda(venda)}')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: double.infinity),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
            children: [
              Cartao(
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(cliente?.nome ?? 'Consumidor',
                              style: texto.titleLarge),
                          Text(
                              formatarDataIso(
                                  venda.strN('concluida_em') ??
                                      venda.strN('created_at'),
                                  hora: true),
                              style: texto.bodySmall
                                  ?.copyWith(color: esquema.onSurfaceVariant)),
                          if (vendedor != null)
                            Text('Atendente: $vendedor',
                                style: texto.bodySmall?.copyWith(
                                    color: esquema.onSurfaceVariant)),
                        ],
                      ),
                    ),
                    Etiqueta(rotulosStatusVenda[status] ?? status,
                        tom: tomStatusVenda(status)),
                  ],
                ),
              ),
              const TituloSecao('Itens'),
              for (final i in itens)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(pecas[i.str('peca_id')]?.str('nome') ?? 'Peça'),
                  subtitle: Text(
                      '${formatarQuantidade(i.decimal('quantidade'))} x ${formatarMoeda(i.inteiro('preco_unitario_centavos'))}'),
                  trailing: Text(formatarMoeda(
                      valorItem(i, preco: 'preco_unitario_centavos'))),
                ),
              const Divider(),
              _Linha('Subtotal', formatarMoeda(totais.subtotal)),
              if (totais.desconto > 0)
                _Linha('Desconto', '- ${formatarMoeda(totais.desconto)}'),
              _Linha('Total', formatarMoeda(totais.total), forte: true),
              const TituloSecao('Pagamentos'),
              if (recebimentos.isEmpty)
                const Text('Nenhum pagamento registrado.')
              else
                for (final r in recebimentos)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.payments_outlined),
                    title: Text(
                        '${rotulosForma[r.str('forma')] ?? r.str('forma')} · ${formatarMoeda(r.inteiro('valor_centavos'))}'),
                    trailing: Etiqueta(
                      rotulosStatusRecebimento[r.str('status')] ??
                          r.str('status'),
                      tom: r.str('status') == 'recebido'
                          ? TomEtiqueta.sucesso
                          : (r.str('status') == 'estornado'
                              ? TomEtiqueta.erro
                              : TomEtiqueta.alerta),
                    ),
                  ),
              if (itensDevolvidos.isNotEmpty) ...[
                const TituloSecao('Devoluções'),
                for (final d in itensDevolvidos)
                  Text('- ${formatarQuantidade(d.decimal('quantidade'))} x '
                      '${nomeDevolvido(d)}'),
              ],
              const TituloSecao('Comprovante'),
              BotoesDocumento(
                  documento: documento,
                  telefoneCliente: cliente?.whatsapp ?? cliente?.telefone),
              if (gerencia &&
                  (status == 'concluida' || status == 'aberta')) ...[
                const SizedBox(height: 16),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    if (status == 'concluida')
                      OutlinedButton.icon(
                        onPressed: () => _devolver(
                            context, ref, itens, pecas, itensDevolvidos),
                        icon: const Icon(Icons.assignment_return_outlined),
                        label: const Text('Registrar devolução'),
                      ),
                    if (devolucoes.isEmpty)
                      OutlinedButton.icon(
                        onPressed: () =>
                            _cancelar(context, ref, status == 'concluida'),
                        icon: const Icon(Icons.cancel_outlined),
                        label: const Text('Cancelar venda'),
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _Linha extends StatelessWidget {
  const _Linha(this.rotulo, this.valor, {this.forte = false});

  final String rotulo;
  final String valor;
  final bool forte;

  @override
  Widget build(BuildContext context) {
    final estilo = forte
        ? Theme.of(context)
            .textTheme
            .titleMedium
            ?.copyWith(fontWeight: FontWeight.w600)
        : Theme.of(context).textTheme.bodyMedium;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [Text(rotulo, style: estilo), Text(valor, style: estilo)],
      ),
    );
  }
}
