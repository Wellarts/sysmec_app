import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/data/armazem.dart';
import '../../core/data/consultas.dart';
import '../../core/data/fotos.dart';
import '../../core/ui/cartao.dart';
import '../../core/ui/campos.dart';
import '../../core/ui/relatorio_pdf.dart';
import '../../core/ui/seletor.dart';
import '../../core/util/formatos.dart';
import '../../core/util/json.dart';
import '../../core/util/lucro.dart';
import '../../core/util/relatorio.dart';
import 'partes.dart';

/// Um dos relatórios de lucro, na ordem que o usuário escolher.
class LucroTab extends ConsumerStatefulWidget {
  const LucroTab({
    super.key,
    required this.visao,
    required this.datas,
    required this.seletor,
  });

  final VisaoLucro visao;
  final DateTimeRange datas;

  /// Escolha do período, no topo da lista.
  final Widget seletor;

  @override
  ConsumerState<LucroTab> createState() => _LucroTabState();
}

class _LucroTabState extends ConsumerState<LucroTab> {
  static const _porVez = 20;

  OrdemLucro _ordem = OrdemLucro.faturamento;
  int _visiveis = _porVez;

  @override
  Widget build(BuildContext context) {
    final visao = widget.visao;
    final pecas = porId(lerTabela(ref, 'pecas'));
    final linhas = linhasDeLucro(
      inicio: widget.datas.start,
      fim: widget.datas.end,
      ordens: lerTabela(ref, 'ordens_servico'),
      itensOs: lerTabela(ref, 'os_itens'),
      vendas: lerTabela(ref, 'vendas'),
      itensVenda: lerTabela(ref, 'venda_itens'),
      itensDevolucao: lerTabela(ref, 'venda_devolucao_itens'),
      movimentos: lerTabela(ref, 'movimentos_estoque'),
      comissoes: lerTabela(ref, 'comissoes'),
      recebimentos: lerTabela(ref, 'recebimentos'),
      pecas: pecas,
    );
    final clientes = lerClientes(ref);
    final pessoas = porId(lerTabela(
        ref, visao == VisaoLucro.mecanicos ? 'mecanicos' : 'usuarios'));
    final r = agruparLucro(
      linhas,
      visao,
      _ordem,
      (id) =>
          switch (visao) {
            VisaoLucro.documentos ||
            VisaoLucro.clientes =>
              clientes[id]?.nome,
            VisaoLucro.pecas => pecas[id]?.str('nome'),
            _ => pessoas[id]?.str('nome'),
          } ??
          'Cadastro excluído',
    );
    final oficina = lerOficina(ref);
    final periodo = periodoPorExtenso(widget.datas.start, widget.datas.end);
    String arquivo(String extensao) => nomeArquivoPeriodo(
        switch (visao) {
          VisaoLucro.documentos => 'Lucro_OS_e_vendas',
          VisaoLucro.clientes => 'Top_10_clientes',
          VisaoLucro.mecanicos => 'Top_10_mecanicos',
          VisaoLucro.atendentes => 'Top_10_atendentes',
          VisaoLucro.pecas => 'Rentabilidade_pecas',
        },
        widget.datas.start,
        widget.datas.end,
        extensao);
    final texto = Theme.of(context).textTheme;
    final esquema = Theme.of(context).colorScheme;
    final suave = texto.bodySmall?.copyWith(color: esquema.onSurfaceVariant);
    final vazio = r.grupos.isEmpty;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
      children: [
        widget.seletor,
        const SizedBox(height: 12),
        Cartao(
          child: Column(
            children: [
              LinhaValor('Faturamento', formatarMoeda(r.total.faturamento)),
              LinhaValor('Custo das peças', formatarMoeda(r.total.custo)),
              LinhaValor('Comissões', formatarMoeda(r.total.comissao)),
              LinhaValor('Taxas de cartão', formatarMoeda(r.total.taxa)),
              const Divider(),
              LinhaValor(
                  'Lucro${r.total.margem == null ? '' : ' (${formatarPercentual(r.total.margem!)})'}',
                  formatarMoeda(r.total.lucro),
                  forte: true,
                  cor: r.total.lucro < 0 ? esquema.error : null),
            ],
          ),
        ),
        const SizedBox(height: 12),
        BotoesExportar(
          pdf: () async => gerarPdfLucro(r, periodo, oficina,
              logo: await carregarLogo(ref, dadosOficina(oficina).logo)),
          nomePdf: arquivo('pdf'),
          planilha: vazio ? null : () => gerarPlanilhaLucro(r),
          nomePlanilha: arquivo('csv'),
        ),
        TituloSecao(visao.titulo),
        SegmentedButton<OrdemLucro>(
          showSelectedIcon: false,
          segments: [
            for (final o in OrdemLucro.values)
              ButtonSegment(value: o, label: RotuloSeletor(o.rotulo)),
          ],
          selected: {_ordem},
          onSelectionChanged: (s) => setState(() => _ordem = s.first),
        ),
        const SizedBox(height: 12),
        if (vazio)
          const Padding(
              padding: EdgeInsets.all(24),
              child: EstadoVazio(mensagem: 'Nada concluído no período')),
        for (final (i, g) in r.grupos.take(_visiveis).indexed)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: _cartao(i + 1, g, texto, suave, esquema),
          ),
        if (r.grupos.length > _visiveis)
          TextButton(
            onPressed: () => setState(() => _visiveis += _porVez),
            child: const Text('Mostrar mais'),
          ),
        const SizedBox(height: 4),
        for (final t in [textoFora(r), explicacaoLucro])
          if (t != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(t, style: suave),
            ),
      ],
    );
  }

  Widget _cartao(int posicao, GrupoLucro g, TextTheme texto, TextStyle? suave,
      ColorScheme esquema) {
    final visao = widget.visao;
    final descontos = [
      if (g.custo != 0) 'Peças ${formatarMoeda(g.custo)}',
      if (g.comissao != 0) 'Comissões ${formatarMoeda(g.comissao)}',
      if (g.taxa != 0) 'Taxas ${formatarMoeda(g.taxa)}',
    ];
    final contagem = contagemLucro(visao, g);
    return Cartao(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('$posicao. ${g.nome}', style: texto.titleSmall),
          Text(
              switch (visao) {
                VisaoLucro.documentos => formatarData(g.data!),
                VisaoLucro.pecas => 'Quantidade: $contagem',
                VisaoLucro.mecanicos => '$contagem OS',
                _ => '$contagem ${g.documentos == 1 ? 'OS ou venda' : 'OS e vendas'}',
              },
              style: suave),
          const SizedBox(height: 4),
          LinhaValor('Faturamento', formatarMoeda(g.faturamento)),
          LinhaValor(
              'Lucro${g.margem == null ? '' : ' (${formatarPercentual(g.margem!)})'}',
              formatarMoeda(g.lucro),
              forte: true,
              cor: g.lucro < 0 ? esquema.error : null),
          if (descontos.isNotEmpty)
            Text('Descontado: ${descontos.join(' · ')}', style: suave),
          if (g.semCusto)
            const Padding(
              padding: EdgeInsets.only(top: 6),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Etiqueta('Peça sem custo: lucro maior que o real',
                    tom: TomEtiqueta.alerta),
              ),
            ),
        ],
      ),
    );
  }
}
