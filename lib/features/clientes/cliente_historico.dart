import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/data/armazem.dart';
import '../../core/data/consultas.dart';
import '../../core/data/historico_cliente.dart';
import '../../core/ui/campos.dart';
import '../../core/ui/cartao.dart';
import '../../core/util/calculos.dart';
import '../../core/util/formatos.dart';
import '../../core/util/json.dart';
import '../auth/perfil.dart';
import '../ordens_servico/os_detalhe_page.dart';
import '../ordens_servico/os_page.dart';
import '../veiculos/veiculo_form_page.dart';
import '../veiculos/veiculos_page.dart';
import '../vendas/venda_detalhe_page.dart';
import '../vendas/vendas_page.dart';

/// Aba "Histórico" da ficha do cliente: saldo em aberto, veículos, ordens de
/// serviço e vendas. O mecânico não vê valores a receber nem vendas.
class ClienteHistorico extends ConsumerWidget {
  const ClienteHistorico(
      {super.key, required this.perfil, required this.clienteId});

  final Perfil perfil;
  final String clienteId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final h = historicoDoCliente(
      clienteId,
      veiculos: lerTabela(ref, 'veiculos'),
      ordens: lerTabela(ref, 'ordens_servico'),
      itensOs: lerTabela(ref, 'os_itens'),
      vendas: lerTabela(ref, 'vendas'),
      itensVenda: lerTabela(ref, 'venda_itens'),
      recebimentos: lerTabela(ref, 'recebimentos'),
    );
    final veiculos = porId(lerTabela(ref, 'veiculos'));
    final esquema = Theme.of(context).colorScheme;
    final texto = Theme.of(context).textTheme;
    final balcao = perfil.funcao != Funcao.mecanico;

    void abrir(Widget pagina) => Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => pagina));

    Widget linha({
      required String titulo,
      required String detalhe,
      IconData? icone,
      Widget? etiqueta,
      int? valor,
      int falta = 0,
      VoidCallback? aoTocar,
    }) =>
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Cartao(
            padding: const EdgeInsets.all(14),
            onTap: aoTocar,
            child: Row(
              children: [
                if (icone != null) ...[Icon(icone), const SizedBox(width: 12)],
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(titulo,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: texto.titleSmall),
                      if (detalhe.isNotEmpty)
                        Text(detalhe,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: texto.bodySmall
                                ?.copyWith(color: esquema.onSurfaceVariant)),
                      if (etiqueta != null || (balcao && falta > 0)) ...[
                        const SizedBox(height: 6),
                        Wrap(spacing: 6, runSpacing: 6, children: [
                          if (etiqueta != null) etiqueta,
                          if (balcao && falta > 0)
                            Etiqueta('Falta ${formatarMoeda(falta)}',
                                tom: TomEtiqueta.alerta),
                        ]),
                      ],
                    ],
                  ),
                ),
                if (valor != null)
                  Text(formatarMoeda(valor), style: texto.titleSmall),
              ],
            ),
          ),
        );

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
      children: [
        if (balcao)
          Cartao(
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Saldo em aberto', style: texto.titleMedium),
                      Text(
                          h.saldo == 0
                              ? 'Nada a receber deste cliente.'
                              : 'Serviços prontos e não pagos, fiado e outros valores a receber.',
                          style: texto.bodySmall
                              ?.copyWith(color: esquema.onSurfaceVariant)),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Text(formatarMoeda(h.saldo), style: texto.titleLarge),
              ],
            ),
          ),
        TituloSecao(
          'Veículos',
          acao: TextButton.icon(
            onPressed: () => abrir(
                VeiculoFormPage(perfil: perfil, clienteInicialId: clienteId)),
            icon: const Icon(Icons.add),
            label: const Text('Adicionar'),
          ),
        ),
        if (h.veiculos.isEmpty) const Text('Nenhum veículo cadastrado.'),
        for (final v in h.veiculos)
          linha(
            icone: iconeVeiculo(v.str('tipo')),
            titulo: rotuloVeiculo(v),
            detalhe: [
              rotulosTipoVeiculo[v.str('tipo')] ?? '',
              if (v.strN('ano') != null) v.str('ano'),
              if (v.strN('medidor_atual') != null)
                '${formatarQuantidade(v.decimal('medidor_atual'))} ${v.str('unidade_medidor', 'km')}',
            ].where((t) => t.isNotEmpty).join(' · '),
            aoTocar: () =>
                abrir(VeiculoFormPage(perfil: perfil, veiculoId: v.str('id'))),
          ),
        const TituloSecao('Ordens de serviço'),
        if (h.ordens.isEmpty) const Text('Nenhuma ordem de serviço.'),
        for (final o in h.ordens)
          linha(
            titulo: 'OS ${numeroOs(o.registro)}',
            detalhe: [
              formatarDataIso(o.registro.strN('created_at')),
              rotuloVeiculo(veiculos[o.registro.str('veiculo_id')]),
            ].join(' · '),
            etiqueta: Etiqueta(
                rotulosStatusOs[o.registro.str('status')] ??
                    o.registro.str('status'),
                tom: tomStatusOs(o.registro.str('status'))),
            valor: o.total,
            falta: o.falta,
            aoTocar: () => abrir(
                OsDetalhePage(perfil: perfil, osId: o.registro.str('id'))),
          ),
        if (balcao) ...[
          const TituloSecao('Vendas de balcão'),
          if (h.vendas.isEmpty) const Text('Nenhuma venda.'),
          for (final v in h.vendas)
            linha(
              titulo: 'Venda ${identificadorVenda(v.registro)}',
              detalhe: formatarDataIso(v.registro.strN('concluida_em') ??
                  v.registro.strN('created_at')),
              etiqueta: Etiqueta(
                  rotulosStatusVenda[v.registro.str('status')] ??
                      v.registro.str('status'),
                  tom: tomStatusVenda(v.registro.str('status'))),
              valor: v.total,
              falta: v.falta,
              aoTocar: () => abrir(VendaDetalhePage(
                  perfil: perfil, vendaId: v.registro.str('id'))),
            ),
          if (h.avulsosPendentes.isNotEmpty) ...[
            const TituloSecao('Outros valores a receber'),
            for (final r in h.avulsosPendentes)
              linha(
                titulo: r.strN('descricao') ?? 'Recebimento avulso',
                detalhe: r.strN('data_prevista') == null
                    ? ''
                    : 'vence ${formatarDataIso(r.strN('data_prevista'))}',
                valor: r.inteiro('valor_centavos'),
              ),
          ],
        ],
      ],
    );
  }
}
