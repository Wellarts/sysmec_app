import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/tema.dart';
import '../../core/data/armazem.dart';
import '../../core/ui/campos.dart';
import '../../core/ui/cartao.dart';
import '../../core/ui/selecionar.dart';
import '../../core/util/formatos.dart';
import '../../core/util/json.dart';
import '../auth/perfil.dart';

/// Financeiro (somente admin): fluxo de caixa, contas a pagar e fechamento do caixa.
class FinanceiroPage extends ConsumerWidget {
  const FinanceiroPage({super.key, required this.perfil});

  final Perfil perfil;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return DefaultTabController(
      length: 3,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 900),
          child: Column(
            children: [
              const TabBar(tabs: [
                Tab(text: 'Caixa'),
                Tab(text: 'A pagar'),
                Tab(text: 'Fechamento'),
              ]),
              Expanded(
                child: TabBarView(
                  children: [
                    const _CaixaTab(),
                    _PagarTab(perfil: perfil),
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
    final todos = lerTabela(ref, 'lancamentos').where(_realizado).where((l) {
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
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
                child: _Resumo('Entradas', formatarMoeda(entradas),
                    const Color(0xFF14532D))),
            const SizedBox(width: 8),
            Expanded(
                child: _Resumo('Saídas', formatarMoeda(saidas), esquema.error)),
            const SizedBox(width: 8),
            Expanded(
                child: _Resumo('Saldo', formatarMoeda(entradas - saidas),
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
                  l.strN('descricao') ?? l.strN('categoria') ?? 'Lançamento'),
              subtitle: Text(
                  '${formatarDataIso(_dia(l))}${l.strN('categoria') == null ? '' : ' · ${l.str('categoria')}'}'),
              trailing: Text(
                '${l.str('tipo') == 'entrada' ? '+' : '-'} ${formatarMoeda(l.inteiro('valor_centavos'))}',
                style: texto.titleSmall?.copyWith(
                  color: l.str('tipo') == 'entrada'
                      ? const Color(0xFF14532D)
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
                    ?.copyWith(color: cor, fontWeight: FontWeight.w700)),
          ),
        ],
      ),
    );
  }
}

class _PagarTab extends ConsumerStatefulWidget {
  const _PagarTab({required this.perfil});

  final Perfil perfil;

  @override
  ConsumerState<_PagarTab> createState() => _PagarTabState();
}

class _PagarTabState extends ConsumerState<_PagarTab> {
  String _status = 'pendente';

  Future<void> _nova() {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _DespesaSheet(perfil: widget.perfil),
    );
  }

  Future<void> _pagar(Json p) {
    return ref.read(armazemProvider).atualizar('pagamentos', p.str('id'), {
      'status': 'pago',
      'data_pagamento': dataSql(DateTime.now()),
    });
  }

  @override
  Widget build(BuildContext context) {
    final fornecedores = porId(lerTabela(ref, 'fornecedores'));
    final lista = lerTabela(ref, 'pagamentos')
        .where((p) => p.str('status') == _status)
        .toList()
      ..sort((a, b) => (a.strN('vencimento') ?? '9999')
          .compareTo(b.strN('vencimento') ?? '9999'));
    final hoje = dataSql(DateTime.now());
    final texto = Theme.of(context).textTheme;
    final esquema = Theme.of(context).colorScheme;
    final total = lista.fold<int>(0, (s, p) => s + p.inteiro('valor_centavos'));

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: Row(
            children: [
              Expanded(
                child: SegmentedButton<String>(
                  segments: const [
                    ButtonSegment(value: 'pendente', label: Text('Pendentes')),
                    ButtonSegment(value: 'pago', label: Text('Pagas')),
                  ],
                  selected: {_status},
                  onSelectionChanged: (s) => setState(() => _status = s.first),
                ),
              ),
              const SizedBox(width: 8),
              FilledButton.tonalIcon(
                onPressed: _nova,
                icon: const Icon(Icons.add),
                label: const Text('Despesa'),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Align(
            alignment: Alignment.centerLeft,
            child: Text('${lista.length} conta(s) · ${formatarMoeda(total)}',
                style: texto.titleSmall),
          ),
        ),
        Expanded(
          child: lista.isEmpty
              ? const EstadoVazio(
                  mensagem: 'Nenhuma conta', icone: Icons.receipt_long_outlined)
              : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
                  itemCount: lista.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 8),
                  itemBuilder: (_, i) {
                    final p = lista[i];
                    final vencida = p.str('status') == 'pendente' &&
                        p.strN('vencimento') != null &&
                        p.str('vencimento').compareTo(hoje) < 0;
                    return Cartao(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(p.strN('descricao') ?? 'Despesa',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: texto.titleSmall),
                              ),
                              Text(formatarMoeda(p.inteiro('valor_centavos')),
                                  style: texto.titleSmall),
                            ],
                          ),
                          Text(
                            [
                              if (p.strN('categoria') != null)
                                p.str('categoria'),
                              if (fornecedores[p.strN('fornecedor_id') ?? ''] !=
                                  null)
                                fornecedores[p.str('fornecedor_id')]!
                                    .str('nome'),
                              'vence ${formatarDataIso(p.strN('vencimento'))}',
                            ].join(' · '),
                            style: texto.bodySmall
                                ?.copyWith(color: esquema.onSurfaceVariant),
                          ),
                          if (vencida)
                            const Padding(
                                padding: EdgeInsets.only(top: 6),
                                child:
                                    Etiqueta('Vencida', tom: TomEtiqueta.erro)),
                          if (p.str('status') == 'pendente')
                            Padding(
                              padding: const EdgeInsets.only(top: 8),
                              child: FilledButton.tonalIcon(
                                onPressed: () => _pagar(p),
                                icon: const Icon(Icons.check),
                                label: const Text('Marcar como paga'),
                              ),
                            ),
                        ],
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }
}

class _DespesaSheet extends ConsumerStatefulWidget {
  const _DespesaSheet({required this.perfil});

  final Perfil perfil;

  @override
  ConsumerState<_DespesaSheet> createState() => _DespesaSheetState();
}

class _DespesaSheetState extends ConsumerState<_DespesaSheet> {
  final _chave = GlobalKey<FormState>();
  final _descricao = TextEditingController();
  final _categoria = TextEditingController();
  final _valor = TextEditingController();
  String? _fornecedorId;
  DateTime? _vencimento;
  bool _jaPaga = false;

  @override
  void dispose() {
    _descricao.dispose();
    _categoria.dispose();
    _valor.dispose();
    super.dispose();
  }

  Future<void> _data() async {
    final hoje = DateTime.now();
    final d = await showDatePicker(
      context: context,
      initialDate: _vencimento ?? hoje,
      firstDate: DateTime(hoje.year - 1),
      lastDate: DateTime(hoje.year + 3),
    );
    if (d != null) setState(() => _vencimento = d);
  }

  Future<void> _salvar() async {
    if (!_chave.currentState!.validate()) return;
    await ref.read(armazemProvider).inserir('pagamentos', {
      'oficina_id': widget.perfil.oficinaId,
      'descricao': _descricao.text.trim(),
      'categoria': vazioParaNulo(_categoria.text),
      'valor_centavos': lerMoeda(_valor.text) ?? 0,
      'vencimento': _vencimento == null ? null : dataSql(_vencimento!),
      'fornecedor_id': _fornecedorId,
      'status': _jaPaga ? 'pago' : 'pendente',
      'origem': 'manual',
    });
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final fornecedores = lerTabela(ref, 'fornecedores');
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
        child: Form(
          key: _chave,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Nova despesa',
                  style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 12),
              CampoTexto(
                  controlador: _descricao,
                  rotulo: 'Descrição',
                  obrigatorio: true),
              CampoTexto(
                  controlador: _categoria,
                  rotulo: 'Categoria (aluguel, energia...)'),
              CampoMoeda(
                  controlador: _valor, rotulo: 'Valor', obrigatorio: true),
              InkWell(
                borderRadius: BorderRadius.circular(16),
                onTap: _data,
                child: InputDecorator(
                  decoration:
                      decoracaoCampo(context, 'Vencimento', icone: Icons.event),
                  child: Text(_vencimento == null
                      ? 'Sem vencimento'
                      : formatarData(_vencimento!)),
                ),
              ),
              const SizedBox(height: 12),
              CampoEscolha<String>(
                rotulo: 'Fornecedor',
                icone: Icons.local_shipping_outlined,
                opcoes: [
                  for (final f in fornecedores)
                    Opcao<String>(f.str('id'), f.str('nome'))
                ],
                valor: _fornecedorId,
                aoEscolher: (v) => setState(() => _fornecedorId = v),
                aoLimpar: () => setState(() => _fornecedorId = null),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Já paga'),
                value: _jaPaga,
                onChanged: (v) => setState(() => _jaPaga = v),
              ),
              FilledButton(
                  onPressed: _salvar, child: const Text('Salvar despesa')),
            ],
          ),
        ),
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
    final contas = lerTabela(ref, 'contas_financeiras')
        .where((c) => c.flag('ativa'))
        .toList();
    final contaEfetiva = _contaId ??
        contas.where((c) => c.str('tipo') == 'caixa').firstOrNull?.strN('id');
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
                      texto.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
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
                  ? 'Caixa bate'
                  : 'Diferença: ${formatarMoeda(diferenca)}',
              tom: diferenca == 0 ? TomEtiqueta.sucesso : TomEtiqueta.alerta,
            ),
          ),
        FilledButton(
          onPressed: (contaEfetiva == null || contado == null)
              ? null
              : () async {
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
              title: Text(formatarDataIso(f.strN('data'))),
              subtitle: Text(
                  'Contado ${formatarMoeda(f.inteiro('saldo_contado_centavos'))} · '
                  'Sistema ${formatarMoeda(f.inteiro('saldo_sistema_centavos'))}'),
              trailing: Text(formatarMoeda(f.inteiro('saldo_contado_centavos') -
                  f.inteiro('saldo_sistema_centavos'))),
            ),
      ],
    );
  }
}
