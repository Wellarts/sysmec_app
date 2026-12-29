import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/tema.dart';
import '../../core/data/armazem.dart';
import '../../core/data/contas.dart';
import '../../core/ui/seletor.dart';
import '../../core/ui/campos.dart';
import '../../core/ui/cartao.dart';
import '../../core/ui/selecionar.dart';
import '../../core/util/calculos.dart';
import '../../core/util/formatos.dart';
import '../../core/util/json.dart';
import '../auth/perfil.dart';

/// Caixa (somente admin): fluxo de caixa e fechamento.
class FinanceiroPage extends ConsumerWidget {
  const FinanceiroPage({super.key, required this.perfil});

  final Perfil perfil;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return DefaultTabController(
      length: 2,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: double.infinity),
          child: Column(
            children: [
              const TabBar(tabs: [
                Tab(child: RotuloSeletor('Fluxo de caixa')),
                Tab(child: RotuloSeletor('Fechamento de caixa')),
              ]),
              Expanded(
                child: TabBarView(
                  children: [
                    const _CaixaTab(),
                    _FechamentoTab(perfil: perfil),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

String? _dia(Json l) => l.strN('data_realizada') ?? l.strN('data_prevista');

bool _realizado(Json l) => l.strN('data_realizada') != null;

class _CaixaTab extends ConsumerStatefulWidget {
  const _CaixaTab();

  @override
  ConsumerState<_CaixaTab> createState() => _CaixaTabState();
}

class _CaixaTabState extends ConsumerState<_CaixaTab> {
  String _periodo = 'mes';

  /// null = todas as contas.
  String? _contaId;

  DateTime? _inicio() {
    final hoje = DateTime.now();
    final base = DateTime(hoje.year, hoje.month, hoje.day);
    return switch (_periodo) {
      'hoje' => base,
      '7' => base.subtract(const Duration(days: 6)),
      'mes' => DateTime(hoje.year, hoje.month, 1),
      _ => null,
    };
  }

  @override
  Widget build(BuildContext context) {
    final inicio = _inicio();
    final contas = contasOrdenadas(lerTabela(ref, 'contas_financeiras'));
    final nomes = {for (final c in contas) c.str('id'): c.str('nome')};
    // O saldo inicial não é movimento: aparece só na tela de contas.
    final todos = lerTabela(ref, 'lancamentos').where(_realizado).where((l) {
      if (l.str('origem') == origemSaldoInicial) return false;
      // Com todas as contas, a saída de uma e a entrada na outra se anulam.
      if (_contaId == null && ehTransferencia(l)) return false;
      if (_contaId != null && l.str('conta_id') != _contaId) return false;
      if (inicio == null) return true;
      final d = DateTime.tryParse(_dia(l) ?? '');
      return d != null && !d.isBefore(inicio);
    }).toList()
      ..sort((a, b) => (_dia(b) ?? '').compareTo(_dia(a) ?? ''));

    var entradas = 0;
    var saidas = 0;
    for (final l in todos) {
      if (l.str('tipo') == 'entrada') {
        entradas += l.inteiro('valor_centavos');
      } else {
        saidas += l.inteiro('valor_centavos');
      }
    }
    final esquema = Theme.of(context).colorScheme;
    final texto = Theme.of(context).textTheme;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
      children: [
        Wrap(
          spacing: 8,
          children: [
            for (final e in const [
              ('hoje', 'Hoje'),
              ('7', '7 dias'),
              ('mes', 'Este mês'),
              ('tudo', 'Tudo')
            ])
              ChoiceChip(
                label: Text(e.$2),
                selected: _periodo == e.$1,
                onSelected: (_) => setState(() => _periodo = e.$1),
              ),
          ],
        ),
        if (contas.length > 1) ...[
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            children: [
              ChoiceChip(
                label: const Text('Todas as contas'),
                selected: _contaId == null,
                onSelected: (_) => setState(() => _contaId = null),
              ),
              for (final c in contas)
                ChoiceChip(
                  label: Text(c.str('nome')),
                  selected: _contaId == c.str('id'),
                  onSelected: (_) => setState(() => _contaId = c.str('id')),
                ),
            ],
          ),
        ],
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
                child: _Resumo('Entradas', formatarMoeda(entradas),
                    corEntrada(esquema.brightness))),
            const SizedBox(width: 8),
            Expanded(
                child: _Resumo('Saídas', formatarMoeda(saidas), esquema.error)),
            const SizedBox(width: 8),
            Expanded(
                child: _Resumo('Resultado', formatarMoeda(entradas - saidas),
                    esquema.primary)),
          ],
        ),
        const SizedBox(height: 12),
        if (todos.isEmpty)
          const Padding(
              padding: EdgeInsets.all(24),
              child: EstadoVazio(mensagem: 'Sem lançamentos no período'))
        else
          for (final l in todos)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: CircleAvatar(
                backgroundColor: l.str('tipo') == 'entrada'
                    ? const Color(0xFFD7F2DC)
                    : esquema.errorContainer,
                child: Icon(
                  l.str('tipo') == 'entrada'
                      ? Icons.arrow_downward
                      : Icons.arrow_upward,
                  color: l.str('tipo') == 'entrada'
                      ? const Color(0xFF14532D)
                      : esquema.onErrorContainer,
                ),
              ),
              title: Text(
                  l.strN('descricao') ??
                      rotuloCategoria(l.str('categoria', 'Lançamento'))),
              subtitle: Text(
                  '${formatarDataIso(_dia(l))}${l.strN('categoria') == null ? '' : ' · ${rotuloCategoria(l.str('categoria'))}'}'
                  '${contas.length > 1 ? ' · ${nomes[l.str('conta_id')] ?? 'Conta'}' : ''}'),
              trailing: Text(
                '${l.str('tipo') == 'entrada' ? '+' : '-'} ${formatarMoeda(l.inteiro('valor_centavos'))}',
                style: texto.titleSmall?.copyWith(
                  color: l.str('tipo') == 'entrada'
                      ? corEntrada(esquema.brightness)
                      : esquema.error,
                ),
              ),
            ),
      ],
    );
  }
}

class _Resumo extends StatelessWidget {
  const _Resumo(this.rotulo, this.valor, this.cor);

  final String rotulo;
  final String valor;
  final Color cor;

  @override
  Widget build(BuildContext context) {
    final texto = Theme.of(context).textTheme;
    return Cartao(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(rotulo, style: texto.bodySmall),
          const SizedBox(height: 4),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(valor,
                style: texto.titleMedium
                    ?.copyWith(color: cor, fontWeight: FontWeight.w600)),
          ),
        ],
      ),
    );
  }
}

class _FechamentoTab extends ConsumerStatefulWidget {
  const _FechamentoTab({required this.perfil});

  final Perfil perfil;

  @override
  ConsumerState<_FechamentoTab> createState() => _FechamentoTabState();
}

class _FechamentoTabState extends ConsumerState<_FechamentoTab> {
  final _contado = TextEditingController();
  String? _contaId;
  DateTime _data = DateTime.now();

  @override
  void dispose() {
    _contado.dispose();
    super.dispose();
  }

  Future<void> _escolherData() async {
    final hoje = DateTime.now();
    final d = await showDatePicker(
      context: context,
      initialDate: _data,
      firstDate: DateTime(hoje.year - 1),
      lastDate: hoje,
    );
    if (d != null) setState(() => _data = d);
  }

  @override
  Widget build(BuildContext context) {
    final todasContas = lerTabela(ref, 'contas_financeiras');
    final contas = contasAtivas(todasContas);
    final nomes = {for (final c in todasContas) c.str('id'): c.str('nome')};
    final contaEfetiva = _contaId ?? contaPadrao(contas);
    final lancamentos = lerTabela(ref, 'lancamentos');
    final fechamentos = [...lerTabela(ref, 'fechamentos_caixa')]
      ..sort((a, b) => b.str('data').compareTo(a.str('data')));
    final limite = dataSql(_data);

    var saldoSistema = 0;
    for (final l in lancamentos) {
      if (l.str('conta_id') != contaEfetiva || !_realizado(l)) continue;
      if ((_dia(l) ?? '').compareTo(limite) > 0) continue;
      final v = l.inteiro('valor_centavos');
      saldoSistema += l.str('tipo') == 'entrada' ? v : -v;
    }
    final contado = lerMoeda(_contado.text);
    final diferenca = contado == null ? null : contado - saldoSistema;
    final texto = Theme.of(context).textTheme;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
      children: [
        CampoEscolha<String>(
          rotulo: 'Conta',
          icone: Icons.account_balance_wallet_outlined,
          opcoes: [
            for (final c in contas) Opcao<String>(c.str('id'), c.str('nome'))
          ],
          valor: contaEfetiva,
          aoEscolher: (v) => setState(() => _contaId = v),
        ),
        InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: _escolherData,
          child: InputDecorator(
            decoration: decoracaoCampo(context, 'Data do fechamento',
                icone: Icons.event),
            child: Text(formatarData(_data)),
          ),
        ),
        const SizedBox(height: 12),
        Cartao(
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text('Saldo no sistema', style: texto.titleSmall),
              Text(formatarMoeda(saldoSistema),
                  style:
                      texto.titleMedium?.copyWith(fontWeight: FontWeight.w600)),
            ],
          ),
        ),
        const SizedBox(height: 12),
        CampoMoeda(
            controlador: _contado,
            rotulo: 'Saldo contado',
            aoMudar: (_) => setState(() {})),
        if (diferenca != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Etiqueta(
              diferenca == 0
                  ? 'O saldo bate'
                  : 'Diferença: ${formatarMoeda(diferenca)}',
              tom: diferenca == 0 ? TomEtiqueta.sucesso : TomEtiqueta.alerta,
            ),
          ),
        FilledButton(
          onPressed: (contaEfetiva == null || contado == null)
              ? null
              : () async {
                  final ok = await confirmar(context,
                      titulo: 'Registrar o fechamento do caixa?',
                      mensagem:
                          '${nomes[contaEfetiva] ?? 'Conta'} · dia ${formatarData(_data)} · contado ${formatarMoeda(contado)} · '
                          'sistema ${formatarMoeda(saldoSistema)}. '
                          'Você pode desfazer depois.',
                      confirmacao: 'Registrar');
                  if (!ok) return;
                  await ref.read(armazemProvider).inserir('fechamentos_caixa', {
                    'oficina_id': widget.perfil.oficinaId,
                    'data': limite,
                    'conta_id': contaEfetiva,
                    'saldo_contado_centavos': contado,
                    'saldo_sistema_centavos': saldoSistema,
                  });
                  _contado.clear();
                  if (context.mounted) {
                    avisar(context, 'Fechamento registrado.');
                  }
                },
          child: const Text('Registrar fechamento'),
        ),
        const TituloSecao('Fechamentos anteriores'),
        if (fechamentos.isEmpty)
          const Text('Nenhum fechamento registrado.')
        else
          for (final f in fechamentos)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.lock_clock_outlined),
              title: Text([
                formatarDataIso(f.strN('data')),
                if (todasContas.length > 1) nomes[f.str('conta_id')] ?? 'Conta',
              ].join(' · ')),
              subtitle: Text(
                  'Contado ${formatarMoeda(f.inteiro('saldo_contado_centavos'))} · '
                  'Sistema ${formatarMoeda(f.inteiro('saldo_sistema_centavos'))}'),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(formatarMoeda(f.inteiro('saldo_contado_centavos') -
                      f.inteiro('saldo_sistema_centavos'))),
                  IconButton(
                    icon: const Icon(Icons.undo),
                    tooltip: 'Desfazer fechamento',
                    onPressed: () async {
                      final ok = await confirmar(context,
                          titulo: 'Desfazer o fechamento?',
                          mensagem:
                              'O fechamento de ${formatarDataIso(f.strN('data'))} será removido '
                              'e o dia poderá ser fechado de novo.',
                          confirmacao: 'Desfazer');
                      if (!ok) return;
                      await ref
                          .read(armazemProvider)
                          .excluir('fechamentos_caixa', f.str('id'));
                      if (context.mounted) {
                        avisar(context, 'Fechamento desfeito.');
                      }
                    },
                  ),
                ],
              ),
            ),
      ],
    );
  }
}
