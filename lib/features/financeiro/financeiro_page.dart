import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/tema.dart';
import '../../core/data/armazem.dart';
import '../../core/ui/campos.dart';
import '../../core/ui/cartao.dart';
import '../../core/ui/desfazer.dart';
import '../../core/ui/selecionar.dart';
import '../../core/util/formatos.dart';
import '../../core/util/json.dart';
import '../auth/perfil.dart';
import 'categorias_despesa_page.dart';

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
          constraints: const BoxConstraints(maxWidth: double.infinity),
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

  Future<void> _pagar(Json p) async {
    final ok = await confirmar(context,
        titulo: 'Registrar o pagamento?',
        mensagem:
            '${p.strN('descricao') ?? 'Despesa'} · ${formatarMoeda(p.inteiro('valor_centavos'))}\n'
            'Será baixada hoje e sairá do caixa. Você pode estornar depois.',
        confirmacao: 'Pagar');
    if (!ok) return;
    await ref.read(armazemProvider).atualizar('pagamentos', p.str('id'), {
      'status': 'pago',
      'data_pagamento': dataSql(DateTime.now()),
    });
    if (mounted) avisar(context, 'Pagamento registrado.');
  }

  Future<void> _cancelar(Json p) async {
    final ok = await confirmar(context,
        titulo: 'Cancelar a despesa?',
        mensagem:
            'Ela sai das contas pendentes. Dá para reativar em "Canceladas".',
        confirmacao: 'Cancelar despesa');
    if (!ok) return;
    await ref
        .read(armazemProvider)
        .atualizar('pagamentos', p.str('id'), {'status': 'cancelado'});
    if (mounted) avisar(context, 'Despesa cancelada.');
  }

  Future<void> _reativar(Json p) async {
    final ok = await confirmar(context,
        titulo: 'Reativar a despesa?',
        mensagem: 'Ela volta para as contas pendentes.',
        confirmacao: 'Reativar');
    if (!ok) return;
    await ref
        .read(armazemProvider)
        .atualizar('pagamentos', p.str('id'), {'status': 'pendente'});
    if (mounted) avisar(context, 'Despesa reativada.');
  }

  Future<void> _estornar(Json p) {
    return desfazerOperacao(context, ref,
        titulo: 'Estornar o pagamento?',
        mensagem:
            '${p.strN('descricao') ?? 'Despesa'} volta para pendente e a saída é retirada do caixa.',
        confirmacao: 'Estornar',
        rpc: 'estornar_pagamento',
        params: {'p_id': p.str('id')},
        sucesso: 'Pagamento estornado. A despesa voltou para pendente.');
  }

  Future<void> _desfazerCompra(Json p) {
    return desfazerOperacao(context, ref,
        titulo: 'Desfazer a compra?',
        mensagem:
            'As peças desta compra saem do estoque e a despesa é cancelada. '
            'Se já foi paga, o pagamento também é estornado.',
        confirmacao: 'Desfazer compra',
        rpc: 'desfazer_compra',
        params: {'p_pagamento': p.str('id')},
        sucesso: 'Compra desfeita.');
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
                    ButtonSegment(
                        value: 'cancelado', label: Text('Canceladas')),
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
                              if (p.inteiro('parcelas_total') > 0)
                                '${p.flag('recorrente') ? 'fixa' : 'parcela'} ${p.inteiro('parcela_numero')}/${p.inteiro('parcelas_total')}',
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
                          Padding(
                            padding: const EdgeInsets.only(top: 8),
                            child: Wrap(
                              spacing: 8,
                              runSpacing: 4,
                              children: [
                                if (p.str('status') == 'pendente') ...[
                                  FilledButton.tonalIcon(
                                    onPressed: () => _pagar(p),
                                    icon: const Icon(Icons.check),
                                    label: const Text('Marcar como paga'),
                                  ),
                                  TextButton(
                                    onPressed: () => _cancelar(p),
                                    child: const Text('Cancelar despesa'),
                                  ),
                                ],
                                if (p.str('status') == 'pago' &&
                                    p.str('origem') != 'comissao')
                                  OutlinedButton.icon(
                                    onPressed: () => _estornar(p),
                                    icon: const Icon(Icons.undo),
                                    label: const Text('Estornar pagamento'),
                                  ),
                                if (p.str('status') == 'pago' &&
                                    p.str('origem') == 'comissao')
                                  Text('Para desfazer, reabra o fechamento em Comissões.',
                                      style: texto.bodySmall?.copyWith(
                                          color: esquema.onSurfaceVariant)),
                                if (p.str('status') == 'cancelado')
                                  TextButton.icon(
                                    onPressed: () => _reativar(p),
                                    icon: const Icon(Icons.restore),
                                    label: const Text('Reativar'),
                                  ),
                                if (p.str('origem') == 'compra' &&
                                    p.str('status') != 'cancelado')
                                  TextButton.icon(
                                    onPressed: () => _desfazerCompra(p),
                                    icon: const Icon(Icons.inventory_2_outlined),
                                    label: const Text('Desfazer compra'),
                                  ),
                              ],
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
  final _valor = TextEditingController();
  final _parcelas = TextEditingController(text: '2');
  final _meses = TextEditingController(text: '12');
  String? _categoria;
  String? _fornecedorId;
  DateTime? _vencimento;
  bool _jaPaga = false;
  bool _salvando = false;
  String _tipo = 'unica'; // unica | parcelada | fixa

  @override
  void dispose() {
    _descricao.dispose();
    _valor.dispose();
    _parcelas.dispose();
    _meses.dispose();
    super.dispose();
  }

  Future<void> _data() async {
    final hoje = DateTime.now();
    final d = await showDatePicker(
      context: context,
      initialDate: _vencimento ?? hoje,
      firstDate: DateTime(hoje.year - 1),
      lastDate: DateTime(hoje.year + 6),
    );
    if (d != null) setState(() => _vencimento = d);
  }

  /// Soma meses mantendo o dia (ou o último dia do mês, se não existir).
  DateTime _somarMeses(DateTime d, int meses) {
    final total = d.year * 12 + (d.month - 1) + meses;
    final ano = total ~/ 12;
    final mes = total % 12 + 1;
    final ultimo = DateTime(ano, mes + 1, 0).day;
    return DateTime(ano, mes, d.day > ultimo ? ultimo : d.day);
  }

  int get _qtdParcelas => int.tryParse(_parcelas.text.trim()) ?? 0;
  int get _qtdMeses => int.tryParse(_meses.text.trim()) ?? 0;

  String? _validarQuantidade(String? v, int minimo, int maximo) {
    final n = int.tryParse((v ?? '').trim());
    if (n == null || n < minimo || n > maximo) {
      return 'Informe de $minimo a $maximo';
    }
    return null;
  }

  Future<void> _salvar() async {
    if (!_chave.currentState!.validate()) return;
    final valor = lerMoeda(_valor.text) ?? 0;
    if (valor <= 0) {
      avisar(context, 'Informe um valor maior que zero.');
      return;
    }
    if (_tipo != 'unica' && _vencimento == null) {
      avisar(context, 'Escolha a data do primeiro vencimento.');
      return;
    }
    final total = switch (_tipo) {
      'parcelada' => _qtdParcelas,
      'fixa' => _qtdMeses,
      _ => 1,
    };
    if (_tipo == 'parcelada' && valor < total) {
      avisar(context, 'O valor é pequeno demais para $total parcelas.');
      return;
    }

    setState(() => _salvando = true);
    final base = <String, dynamic>{
      'oficina_id': widget.perfil.oficinaId,
      'descricao': _descricao.text.trim(),
      'categoria': _categoria,
      'fornecedor_id': _fornecedorId,
      'origem': 'manual',
    };
    final armazem = ref.read(armazemProvider);
    if (_tipo == 'unica') {
      await armazem.inserir('pagamentos', {
        ...base,
        'valor_centavos': valor,
        'vencimento': _vencimento == null ? null : dataSql(_vencimento!),
        'status': _jaPaga ? 'pago' : 'pendente',
      });
    } else {
      // Parcelada: o valor total é dividido (as sobras de centavos vão para as primeiras).
      final porParcela = valor ~/ total;
      final sobra = valor % total;
      await armazem.emLote(() async {
        for (var i = 0; i < total; i++) {
          await armazem.inserir('pagamentos', {
            ...base,
            'valor_centavos': _tipo == 'parcelada'
                ? porParcela + (i < sobra ? 1 : 0)
                : valor,
            'vencimento': dataSql(_somarMeses(_vencimento!, i)),
            'status': 'pendente',
            'recorrente': _tipo == 'fixa',
            'parcela_numero': i + 1,
            'parcelas_total': total,
          });
        }
      });
    }
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final fornecedores = lerTabela(ref, 'fornecedores');
    final nomes = <String>{
      for (final c in lerTabela(ref, 'categorias_despesa')) c.str('nome'),
      if (_categoria != null) _categoria!,
    }.toList()
      ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    final texto = Theme.of(context).textTheme;
    final esquema = Theme.of(context).colorScheme;

    final valor = lerMoeda(_valor.text) ?? 0;
    final n = _qtdParcelas;
    final previa = (_tipo == 'parcelada' && n >= 2 && valor > 0)
        ? '$n parcelas de ${formatarMoeda(valor ~/ n)}'
            '${valor % n == 0 ? '' : ' (sobras de centavos nas primeiras)'}'
        : (_tipo == 'fixa' && _qtdMeses >= 1 && valor > 0)
            ? '$_qtdMeses lançamentos mensais de ${formatarMoeda(valor)}'
            : null;

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
        child: Form(
          key: _chave,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Nova despesa', style: texto.titleLarge),
              const SizedBox(height: 12),
              SegmentedButton<String>(
                segments: const [
                  ButtonSegment(value: 'unica', label: Text('Única')),
                  ButtonSegment(value: 'parcelada', label: Text('Parcelada')),
                  ButtonSegment(value: 'fixa', label: Text('Fixa mensal')),
                ],
                selected: {_tipo},
                onSelectionChanged: (s) => setState(() {
                  _tipo = s.first;
                  if (_tipo != 'unica') _jaPaga = false;
                }),
              ),
              const SizedBox(height: 12),
              CampoTexto(
                  controlador: _descricao,
                  rotulo: 'Descrição',
                  obrigatorio: true),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: CampoEscolha<String>(
                      rotulo: 'Categoria',
                      icone: Icons.category_outlined,
                      opcoes: [for (final c in nomes) Opcao<String>(c, c)],
                      valor: _categoria,
                      aoEscolher: (v) => setState(() => _categoria = v),
                      aoLimpar: () => setState(() => _categoria = null),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(left: 8, top: 6),
                    child: IconButton.filledTonal(
                      icon: const Icon(Icons.playlist_add),
                      tooltip: 'Cadastrar e gerenciar categorias',
                      onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute(
                            builder: (_) => CategoriasDespesaPage(
                                perfil: widget.perfil)),
                      ),
                    ),
                  ),
                ],
              ),
              CampoMoeda(
                  controlador: _valor,
                  rotulo: switch (_tipo) {
                    'parcelada' => 'Valor total',
                    'fixa' => 'Valor de cada mês',
                    _ => 'Valor',
                  },
                  obrigatorio: true,
                  aoMudar: (_) => setState(() {})),
              if (_tipo == 'parcelada')
                CampoTexto(
                  controlador: _parcelas,
                  rotulo: 'Número de parcelas',
                  teclado: TextInputType.number,
                  formatadores: [FilteringTextInputFormatter.digitsOnly],
                  validador: (v) => _validarQuantidade(v, 2, 60),
                  aoMudar: (_) => setState(() {}),
                ),
              if (_tipo == 'fixa')
                CampoTexto(
                  controlador: _meses,
                  rotulo: 'Repetir por quantos meses',
                  teclado: TextInputType.number,
                  formatadores: [FilteringTextInputFormatter.digitsOnly],
                  dica: 'Ex.: 12 para um ano',
                  validador: (v) => _validarQuantidade(v, 1, 60),
                  aoMudar: (_) => setState(() {}),
                ),
              InkWell(
                borderRadius: BorderRadius.circular(16),
                onTap: _data,
                child: InputDecorator(
                  decoration: decoracaoCampo(
                      context,
                      _tipo == 'unica' ? 'Vencimento' : 'Primeiro vencimento',
                      icone: Icons.event),
                  child: Text(_vencimento == null
                      ? (_tipo == 'unica'
                          ? 'Sem vencimento'
                          : 'Escolha a data')
                      : formatarData(_vencimento!)),
                ),
              ),
              if (previa != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text('$previa, todo mês no mesmo dia.',
                      style: texto.bodySmall
                          ?.copyWith(color: esquema.onSurfaceVariant)),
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
              if (_tipo == 'unica')
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Já paga'),
                  value: _jaPaga,
                  onChanged: (v) => setState(() => _jaPaga = v),
                ),
              const SizedBox(height: 4),
              FilledButton(
                  onPressed: _salvando ? null : _salvar,
                  child: Text(switch (_tipo) {
                    'parcelada' => 'Gerar parcelas',
                    'fixa' => 'Gerar despesas mensais',
                    _ => 'Salvar despesa',
                  })),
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
                  final ok = await confirmar(context,
                      titulo: 'Registrar o fechamento do caixa?',
                      mensagem:
                          'Dia ${formatarData(_data)} · contado ${formatarMoeda(contado)} · '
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
                  if (context.mounted)
                    avisar(context, 'Fechamento registrado.');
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
