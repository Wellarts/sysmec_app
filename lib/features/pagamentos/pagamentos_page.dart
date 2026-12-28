import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/tema.dart';
import '../../core/data/armazem.dart';
import '../../core/data/contas.dart';
import '../../core/ui/campos.dart';
import '../../core/ui/cartao.dart';
import '../../core/ui/conta.dart';
import '../../core/ui/desfazer.dart';
import '../../core/ui/selecionar.dart';
import '../../core/util/busca.dart';
import '../../core/util/calculos.dart';
import '../../core/util/formatos.dart';
import '../../core/util/json.dart';
import '../auth/perfil.dart';
import '../financeiro/categorias_despesa_page.dart';
import '../../core/ui/seletor.dart';
import 'comprovante.dart';

/// Contas a pagar e pagas (somente admin): despesas, compras e comissões.
class PagamentosPage extends ConsumerStatefulWidget {
  const PagamentosPage({super.key, required this.perfil});

  final Perfil perfil;

  @override
  ConsumerState<PagamentosPage> createState() => _PagamentosPageState();
}

class _PagamentosPageState extends ConsumerState<PagamentosPage> {
  String _status = 'pendente';

  Future<void> _nova() {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _DespesaSheet(perfil: widget.perfil),
    );
  }

  Future<void> _pagar(Json p, List<Json> contas) async {
    final r = await confirmarComConta(context,
        titulo: 'Registrar o pagamento?',
        mensagem:
            '${p.strN('descricao') ?? 'Despesa'} · ${formatarMoeda(p.inteiro('valor_centavos'))}\n'
            'Será baixada hoje e o valor sai da conta. Você pode estornar depois.',
        confirmacao: 'Pagar',
        rotuloConta: 'Sai de qual conta?',
        contas: contas,
        sugerida: contaPadrao(contas));
    if (r == null) return;
    await ref.read(armazemProvider).atualizar('pagamentos', p.str('id'), {
      'status': 'pago',
      'data_pagamento': dataSql(DateTime.now()),
      if (r.conta != null) 'conta_id': r.conta,
    });
    if (mounted) avisar(context, 'Pagamento registrado.');
  }

  Future<void> _cancelar(Json p) async {
    final ok = await confirmar(context,
        titulo: 'Cancelar a despesa?',
        mensagem:
            'Ela sai das contas pendentes. Dá para reativar em "Cancelados".',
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
            '${p.strN('descricao') ?? 'Despesa'} volta para pendente e o valor volta para a conta.',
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
    final todasContas = lerTabela(ref, 'contas_financeiras');
    final contas = contasAtivas(todasContas);
    final contasPorId = porId(todasContas);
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
          child: SeletorComAcao(
            seletor: SegmentedButton<String>(
              segments: const [
                ButtonSegment(
                    value: 'pendente', label: RotuloSeletor('A pagar')),
                ButtonSegment(value: 'pago', label: RotuloSeletor('Pagos')),
                ButtonSegment(
                    value: 'cancelado', label: RotuloSeletor('Cancelados')),
              ],
              selected: {_status},
              onSelectionChanged: (s) => setState(() => _status = s.first),
            ),
            acao: FilledButton.tonalIcon(
              onPressed: _nova,
              icon: const Icon(Icons.add),
              label: const Text('Nova despesa'),
            ),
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
                                rotuloCategoria(p.str('categoria')),
                              if (fornecedores[p.strN('fornecedor_id') ?? ''] !=
                                  null)
                                fornecedores[p.str('fornecedor_id')]!
                                    .str('nome'),
                              if (p.inteiro('parcelas_total') > 0)
                                '${p.flag('recorrente') ? 'fixa' : 'parcela'} ${p.inteiro('parcela_numero')}/${p.inteiro('parcelas_total')}',
                              'vence ${formatarDataIso(p.strN('vencimento'))}',
                              if (p.str('status') == 'pago' &&
                                  todasContas.length > 1 &&
                                  contasPorId[p.strN('conta_id') ?? ''] != null)
                                'pago com ${contasPorId[p.str('conta_id')]!.str('nome')}',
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
                              crossAxisAlignment: WrapCrossAlignment.center,
                              spacing: 8,
                              runSpacing: 4,
                              children: [
                                if (p.str('status') == 'pendente') ...[
                                  FilledButton.tonalIcon(
                                    onPressed: () => _pagar(p, contas),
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
                                  Text(
                                      'Para desfazer, reabra o fechamento em Comissões.',
                                      style: texto.bodySmall?.copyWith(
                                          color: esquema.onSurfaceVariant)),
                                if (p.str('status') == 'pago' ||
                                    p.strN('foto') != null)
                                  BotaoComprovante(
                                      perfil: widget.perfil, pagamento: p),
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
                                    icon:
                                        const Icon(Icons.inventory_2_outlined),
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
  String? _contaId;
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

  int get _qtdParcelas => int.tryParse(_parcelas.text.trim()) ?? 0;
  int get _qtdMeses => int.tryParse(_meses.text.trim()) ?? 0;

  String? _validarQuantidade(String? v, int minimo, int maximo) {
    final n = int.tryParse((v ?? '').trim());
    if (n == null || n < minimo || n > maximo) {
      return 'Informe de $minimo a $maximo';
    }
    return null;
  }

  Future<void> _salvar(String? conta) async {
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
        if (_jaPaga && conta != null) 'conta_id': conta,
      });
    } else {
      // Parcelada: o valor total é dividido (as sobras de centavos vão para as primeiras).
      final valores = _tipo == 'parcelada'
          ? dividirParcelas(valor, total)
          : List.filled(total, valor);
      await armazem.emLote(() async {
        for (var i = 0; i < total; i++) {
          await armazem.inserir('pagamentos', {
            ...base,
            'valor_centavos': valores[i],
            'vencimento': dataSql(somarMeses(_vencimento!, i)),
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
    final contas = contasAtivas(lerTabela(ref, 'contas_financeiras'));
    final conta = _contaId ?? contaPadrao(contas);
    final nomes = <String>{
      for (final c in lerTabela(ref, 'categorias_despesa')) c.str('nome'),
      if (_categoria != null) _categoria!,
    }.toList()
      ..sort((a, b) => normalizar(a).compareTo(normalizar(b)));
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
          autovalidateMode: AutovalidateMode.onUserInteractionIfError,
          key: _chave,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Nova despesa', style: texto.titleLarge),
              const SizedBox(height: 12),
              SegmentedButton<String>(
                segments: const [
                  ButtonSegment(value: 'unica', label: RotuloSeletor('Única')),
                  ButtonSegment(
                      value: 'parcelada', label: RotuloSeletor('Parcelada')),
                  ButtonSegment(
                      value: 'fixa', label: RotuloSeletor('Fixa mensal')),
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
                            builder: (_) =>
                                CategoriasDespesaPage(perfil: widget.perfil)),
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
                  decoration: decoracaoCampo(context,
                      _tipo == 'unica' ? 'Vencimento' : 'Primeiro vencimento',
                      icone: Icons.event),
                  child: Text(_vencimento == null
                      ? (_tipo == 'unica' ? 'Sem vencimento' : 'Escolha a data')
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
              if (_tipo == 'unica' && _jaPaga)
                CampoConta(
                  contas: contas,
                  valor: conta,
                  rotulo: 'Saiu de qual conta?',
                  aoEscolher: (v) => setState(() => _contaId = v),
                ),
              const SizedBox(height: 4),
              FilledButton(
                  onPressed: _salvando ? null : () => _salvar(conta),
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
