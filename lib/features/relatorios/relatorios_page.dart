import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/data/armazem.dart';
import '../../core/data/consultas.dart';
import '../../core/data/fotos.dart';
import '../../core/sync/sync_providers.dart';
import '../../core/ui/campos.dart';
import '../../core/ui/cartao.dart';
import '../../core/ui/relatorio_pdf.dart';
import '../../core/util/formatos.dart';
import '../../core/util/lucro.dart';
import '../../core/util/relatorio.dart';
import '../auth/perfil.dart';
import 'lucro_tab.dart';
import 'partes.dart';

/// Relatórios de um período, com exportação (somente admin): o movimento do
/// dinheiro e o lucro por OS e venda, cliente, mecânico, atendente e peça.
class RelatoriosPage extends ConsumerStatefulWidget {
  const RelatoriosPage({super.key, required this.perfil});

  final Perfil perfil;

  @override
  ConsumerState<RelatoriosPage> createState() => _RelatoriosPageState();
}

class _RelatoriosPageState extends ConsumerState<RelatoriosPage> {
  String _periodo = 'mes';

  /// Datas escolhidas no calendário, quando [_periodo] é 'outro'.
  DateTimeRange? _escolhido;

  DateTimeRange get _datas {
    final agora = DateTime.now();
    DateTime dia(int mes, int d) => DateTime(agora.year, mes, d);
    final hoje = dia(agora.month, agora.day);
    return switch (_periodo) {
      'hoje' => DateTimeRange(start: hoje, end: hoje),
      '7' => DateTimeRange(start: dia(agora.month, agora.day - 6), end: hoje),
      'anterior' => DateTimeRange(
          start: dia(agora.month - 1, 1), end: dia(agora.month, 0)),
      'outro' when _escolhido != null => _escolhido!,
      _ => DateTimeRange(
          start: dia(agora.month, 1), end: dia(agora.month + 1, 0)),
    };
  }

  Future<void> _escolher() async {
    final atual = _datas;
    final hoje = DateTime.now();
    final ultimo = DateTime(hoje.year, hoje.month + 1, 0);
    final r = await showDateRangePicker(
      context: context,
      firstDate: DateTime(hoje.year - 5),
      lastDate: ultimo,
      initialDateRange: atual,
    );
    if (r != null) {
      setState(() {
        _escolhido = r;
        _periodo = 'outro';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 1 + VisaoLucro.values.length,
      child: Column(
        children: [
          TabBar(
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            tabs: [
              const Tab(text: 'Financeiro'),
              for (final v in VisaoLucro.values) Tab(text: v.aba),
            ],
          ),
          Expanded(
            child: TabBarView(
              children: [
                _financeiro(),
                for (final v in VisaoLucro.values)
                  LucroTab(
                      visao: v, datas: _datas, seletor: _seletorPeriodo()),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// Escolha do período, igual em todas as abas.
  Widget _seletorPeriodo() {
    final texto = Theme.of(context).textTheme;
    final porEnviar = (ref.watch(outboxProvider).valueOrNull ?? const [])
        .any((i) => i.status == 'pendente');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 8,
          children: [
            for (final (valor, rotulo) in const [
              ('hoje', 'Hoje'),
              ('7', '7 dias'),
              ('mes', 'Este mês'),
              ('anterior', 'Mês passado'),
            ])
              ChoiceChip(
                label: Text(rotulo),
                selected: _periodo == valor,
                onSelected: (_) => setState(() => _periodo = valor),
              ),
            ChoiceChip(
              label: const Text('Escolher datas'),
              selected: _periodo == 'outro',
              onSelected: (_) => _escolher(),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Text(periodoPorExtenso(_datas.start, _datas.end), style: texto.titleMedium),
        if (porEnviar)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
                'Há alterações aguardando envio. Elas entram no relatório '
                'depois de sincronizar.',
                style: texto.bodySmall),
          ),
      ],
    );
  }

  Widget _financeiro() {
    final datas = _datas;
    final r = montarRelatorio(
      inicio: datas.start,
      fim: datas.end,
      lancamentos: lerTabela(ref, 'lancamentos'),
      contas: lerTabela(ref, 'contas_financeiras'),
    );
    final oficina = lerOficina(ref);
    final texto = Theme.of(context).textTheme;
    final esquema = Theme.of(context).colorScheme;
    final suave = texto.bodySmall?.copyWith(color: esquema.onSurfaceVariant);

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
      children: [
        _seletorPeriodo(),
        const SizedBox(height: 12),
        Cartao(
          child: Column(
            children: [
              LinhaValor('Entradas', formatarMoeda(r.entradas)),
              LinhaValor('Saídas', formatarMoeda(r.saidas)),
              const Divider(),
              LinhaValor('Resultado', formatarMoeda(r.resultado),
                  forte: true, cor: r.resultado < 0 ? esquema.error : null),
            ],
          ),
        ),
        const SizedBox(height: 12),
        BotoesExportar(
          pdf: () async => gerarPdfRelatorio(r, oficina,
              logo: await carregarLogo(ref, dadosOficina(oficina).logo)),
          nomePdf: r.nomeArquivo('pdf'),
          planilha: r.vazio ? null : () => gerarPlanilha(r),
          nomePlanilha: r.nomeArquivo('csv'),
        ),
        if (r.vazio)
          const Padding(
              padding: EdgeInsets.all(24),
              child: EstadoVazio(mensagem: 'Sem lançamentos no período')),
        for (final (titulo, lista) in [
          ('Entradas por categoria', r.entradasPorCategoria),
          ('Saídas por categoria', r.saidasPorCategoria),
        ])
          if (lista.isNotEmpty) ...[
            TituloSecao(titulo),
            Cartao(
              child: Column(
                children: [
                  for (final c in lista)
                    LinhaValor('${c.nome} (${c.quantidade})',
                        formatarMoeda(c.centavos)),
                ],
              ),
            ),
          ],
        const TituloSecao('Por conta'),
        for (final c in r.contas)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Cartao(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(c.nome, style: texto.titleSmall),
                  const SizedBox(height: 4),
                  LinhaValor('Saldo antes do período',
                      formatarMoeda(c.saldoAnterior)),
                  LinhaValor('Entradas', formatarMoeda(c.entradas)),
                  LinhaValor('Saídas', formatarMoeda(c.saidas)),
                  LinhaValor('Saldo no fim', formatarMoeda(c.saldoFinal),
                      forte: true),
                ],
              ),
            ),
          ),
        Text(
          'São os mesmos valores do extrato de cada conta, em Caixa.'
          '${r.transferido == 0 ? '' : ' As contas incluem ${formatarMoeda(r.transferido)} '
              'transferidos entre elas, que não contam no total de cima.'}',
          style: suave,
        ),
      ],
    );
  }
}
