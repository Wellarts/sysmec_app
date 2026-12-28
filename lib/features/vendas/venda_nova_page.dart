import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/data/armazem.dart';
import '../../core/data/consultas.dart';
import '../../core/data/contas.dart';
import '../../core/ui/campos.dart';
import '../../core/ui/cartao.dart';
import '../../core/ui/selecionar.dart';
import '../../core/util/calculos.dart';
import '../../core/util/formatos.dart';
import '../../core/util/json.dart';
import '../auth/perfil.dart';
import '../pecas/pecas_page.dart';
import 'pagamento_dialog.dart';
import 'venda_detalhe_page.dart';

class _ItemCarrinho {
  _ItemCarrinho(this.peca, this.quantidade, this.preco);

  final Json peca;
  double quantidade;
  int preco;

  int get total => totalItemCentavos(quantidade, preco, 0);
}

class _Pagamento {
  _Pagamento(this.forma, this.valor);

  final String forma;
  final int valor;

  /// null = a sugerida para a forma.
  String? contaId;
}

/// Venda de balcão: carrinho de peças, cliente opcional, desconto e pagamentos.
/// Tudo vai ao servidor em uma única operação (registrar_venda), que valida e dá
/// baixa no estoque; se ele recusar, nada da venda fica gravado.
class VendaNovaPage extends ConsumerStatefulWidget {
  const VendaNovaPage({super.key, required this.perfil});

  final Perfil perfil;

  @override
  ConsumerState<VendaNovaPage> createState() => _VendaNovaPageState();
}

class _VendaNovaPageState extends ConsumerState<VendaNovaPage> {
  final _itens = <_ItemCarrinho>[];
  final _pagamentos = <_Pagamento>[];
  final _desconto = TextEditingController();
  String? _clienteId;
  bool _salvando = false;

  bool get _admin => widget.perfil.funcao == Funcao.admin;

  @override
  void dispose() {
    _desconto.dispose();
    super.dispose();
  }

  int get _subtotal => _itens.fold(0, (s, i) => s + i.total);
  int get _descontoCentavos => lerMoeda(_desconto.text) ?? 0;
  int get _total => (_subtotal - _descontoCentavos).clamp(0, 1 << 40).toInt();
  int get _pago => _pagamentos.fold(0, (s, p) => s + p.valor);
  int get _restante => _total - _pago;

  Future<void> _adicionarPeca(List<Json> pecas) async {
    final id = await escolher<String>(
      context,
      titulo: 'Adicionar peça',
      opcoes: [
        for (final p in pecas)
          Opcao<String>(
            p.str('id'),
            p.str('nome'),
            '${formatarMoeda(p.inteiro('preco_venda_centavos'))} · disp. ${formatarQuantidade(disponivel(p))}',
            p.strN('codigo_barras'),
          ),
      ],
    );
    if (id == null) return;
    final peca = pecas.firstWhere((p) => p.str('id') == id);
    setState(() {
      final existente = _itens.where((i) => i.peca.str('id') == id).firstOrNull;
      if (existente != null) {
        existente.quantidade += 1;
      } else {
        _itens
            .add(_ItemCarrinho(peca, 1, peca.inteiro('preco_venda_centavos')));
      }
      _pagamentos.clear();
    });
  }

  Future<void> _editarItem(_ItemCarrinho item) async {
    final quantidade =
        TextEditingController(text: formatarQuantidade(item.quantidade));
    final preco = TextEditingController(
        text: formatarMoeda(item.preco).replaceFirst('R\$ ', ''));
    final chave = GlobalKey<FormState>();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(item.peca.str('nome')),
        content: Form(
          autovalidateMode: AutovalidateMode.onUserInteractionIfError,
          key: chave,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CampoQuantidade(controlador: quantidade, rotulo: 'Quantidade'),
              if (_admin)
                CampoMoeda(
                    controlador: preco,
                    rotulo: 'Preço unitário',
                    obrigatorio: true),
            ],
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancelar')),
          FilledButton(
            onPressed: () {
              if (chave.currentState!.validate()) Navigator.pop(ctx, true);
            },
            child: const Text('Salvar'),
          ),
        ],
      ),
    );
    final q = lerQuantidade(quantidade.text);
    final p = lerMoeda(preco.text);
    if (ok == true && q != null) {
      setState(() {
        item.quantidade = q;
        if (_admin && p != null) item.preco = p;
        _pagamentos.clear();
      });
    }
  }

  Future<void> _adicionarPagamento(String forma, List<Json> contas) async {
    final r = await pedirPagamento(context,
        forma: forma, restante: _restante, contas: contas);
    if (r == null || !mounted) return;
    setState(
        () => _pagamentos.add(_Pagamento(forma, r.valor)..contaId = r.conta));
  }

  /// Usa o saldo atual da peça: a do carrinho é uma cópia de quando foi adicionada.
  bool _semEstoque(_ItemCarrinho i, Map<String, Json> pecas) =>
      i.quantidade > disponivel(pecas[i.peca.str('id')] ?? i.peca);

  Future<void> _trocarConta(_Pagamento p, List<Json> contas) async {
    final id = await escolher<String>(context,
        titulo: 'Entra em qual conta?',
        opcoes: [
          for (final c in contas)
            Opcao<String>(
                c.str('id'), c.str('nome'), rotulosTipoConta[c.str('tipo')])
        ]);
    if (id != null && mounted) setState(() => p.contaId = id);
  }

  Future<void> _concluir(Map<String, Json> pecas, List<Json> parametros,
      List<Json> contas) async {
    if (_itens.isEmpty) return avisar(context, 'Adicione ao menos uma peça.');
    if (_restante != 0) {
      return avisar(context, 'Os pagamentos precisam somar o total da venda.');
    }
    final aviso = avisoDesconto(parametros, 'venda.desconto_maximo_percentual',
        admin: _admin, bruto: _subtotal, desconto: _descontoCentavos);
    if (aviso != null) return avisar(context, aviso);
    final falta = _itens.where((i) => _semEstoque(i, pecas)).firstOrNull;
    if (falta != null &&
        !parametroLigado(parametros, 'estoque.permitir_saldo_negativo')) {
      return avisar(context,
          'Estoque disponível insuficiente para "${falta.peca.str('nome')}".');
    }
    if (_pagamentos.any((p) => p.forma == 'fiado') && _clienteId == null) {
      return avisar(context, 'Venda no fiado exige cliente.');
    }
    final confirmou = await confirmar(context,
        titulo: 'Concluir a venda?',
        mensagem:
            'As peças saem do estoque e os recebimentos são lançados. '
            'O administrador pode cancelar a venda depois.',
        confirmacao: 'Concluir venda');
    if (!confirmou) return;
    setState(() => _salvando = true);
    final armazem = ref.read(armazemProvider);
    final oficinaId = widget.perfil.oficinaId;
    try {
      final vendaId = armazem.novoId();
      // Sem internet, a venda só chega ao servidor depois: a data vai junto.
      final agora = DateTime.now().toUtc().toIso8601String();
      final itens = [
        for (final i in _itens)
          {
            'id': armazem.novoId(),
            'peca_id': i.peca.str('id'),
            'quantidade': i.quantidade,
            'preco_unitario_centavos': i.preco,
            'desconto_centavos': 0,
          }
      ];
      final recebimentos = [
        for (final p in _pagamentos)
          {
            'id': armazem.novoId(),
            'forma': p.forma,
            'valor_centavos': p.valor,
            'parcelas': 1,
            'status': p.forma == 'fiado' ? 'pendente' : 'recebido',
            if (p.forma != 'fiado')
              'conta_id': p.contaId ?? contaPadrao(contas, p.forma),
          }
      ];
      final venda = {
        'id': vendaId,
        'cliente_id': _clienteId,
        'desconto_centavos': _descontoCentavos,
      };
      final vinculo = {'oficina_id': oficinaId, 'venda_id': vendaId};
      await armazem.executar(
        'registrar_venda',
        {
          'p_venda': {
            ...venda,
            'vendida_em': agora,
            'itens': itens,
            'recebimentos': recebimentos,
          }
        },
        registros: [
          (
            'vendas',
            {
              ...venda,
              'oficina_id': oficinaId,
              'status': 'concluida',
              'created_at': agora,
            }
          ),
          for (final i in itens) ('venda_itens', {...i, ...vinculo}),
          for (final r in recebimentos) ('recebimentos', {...r, ...vinculo}),
        ],
      );
      if (!mounted) return;
      avisar(context, 'Venda registrada.');
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(
            builder: (_) =>
                VendaDetalhePage(perfil: widget.perfil, vendaId: vendaId)),
      );
    } finally {
      if (mounted) setState(() => _salvando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final pecas =
        lerTabela(ref, 'pecas').where((p) => p.flag('ativo')).toList();
    final pecasPorId = porId(pecas);
    final parametros = lerTabela(ref, 'parametros');
    final contas = contasAtivas(lerTabela(ref, 'contas_financeiras'));
    final contasPorId = porId(contas);
    final clientes = lerClientes(ref);
    final texto = Theme.of(context).textTheme;
    final esquema = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(title: const Text('Nova venda')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: double.infinity),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
            children: [
              TituloSecao(
                'Peças',
                acao: FilledButton.tonalIcon(
                  onPressed: () => _adicionarPeca(pecas),
                  icon: const Icon(Icons.add),
                  label: const Text('Adicionar'),
                ),
              ),
              if (_itens.isEmpty)
                const Padding(
                    padding: EdgeInsets.all(8), child: Text('Carrinho vazio.'))
              else
                for (final (indice, i) in _itens.indexed)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Cartao(
                      padding: const EdgeInsets.all(12),
                      onTap: () => _editarItem(i),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(i.peca.str('nome'),
                                    style: texto.titleSmall),
                                Text(
                                    '${formatarQuantidade(i.quantidade)} x ${formatarMoeda(i.preco)}',
                                    style: texto.bodySmall?.copyWith(
                                        color: esquema.onSurfaceVariant)),
                                if (_semEstoque(i, pecasPorId))
                                  const Padding(
                                    padding: EdgeInsets.only(top: 4),
                                    child: Etiqueta(
                                        'Estoque disponível menor que a quantidade',
                                        tom: TomEtiqueta.alerta),
                                  ),
                              ],
                            ),
                          ),
                          Text(formatarMoeda(i.total), style: texto.titleSmall),
                          IconButton(
                            icon: const Icon(Icons.close),
                            tooltip: 'Remover',
                            onPressed: () => setState(() {
                              _itens.removeAt(indice);
                              _pagamentos.clear();
                            }),
                          ),
                        ],
                      ),
                    ),
                  ),
              const SizedBox(height: 8),
              CampoEscolha<String>(
                rotulo: 'Cliente (opcional)',
                icone: Icons.person_outline,
                opcoes: [
                  for (final c in clientes.values)
                    Opcao<String>(c.id, c.nome, c.whatsapp ?? c.telefone)
                ],
                valor: _clienteId,
                aoEscolher: (v) => setState(() => _clienteId = v),
                aoLimpar: () => setState(() => _clienteId = null),
              ),
              CampoMoeda(
                controlador: _desconto,
                rotulo: 'Desconto na venda',
                aoMudar: (_) => setState(_pagamentos.clear),
              ),
              Cartao(
                child: Column(
                  children: [
                    _Linha('Subtotal', formatarMoeda(_subtotal)),
                    if (_descontoCentavos > 0)
                      _Linha(
                          'Desconto', '- ${formatarMoeda(_descontoCentavos)}'),
                    const Divider(),
                    _Linha('Total', formatarMoeda(_total), forte: true),
                  ],
                ),
              ),
              const TituloSecao('Pagamento'),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final f in formasAceitas(parametros))
                    ActionChip(
                      label: Text(rotulosForma[f]!),
                      onPressed: _restante > 0
                          ? () => _adicionarPagamento(f, contas)
                          : null,
                    ),
                ],
              ),
              const Padding(
                padding: EdgeInsets.only(top: 6),
                child: Text(
                    'Escolha a forma e confirme o valor. Para dividir, informe só uma parte e depois escolha outra forma.',
                    style: TextStyle(fontSize: 12)),
              ),
              for (final (indice, p) in _pagamentos.indexed)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.payments_outlined),
                  title: Text(
                      '${rotulosForma[p.forma]} · ${formatarMoeda(p.valor)}'),
                  subtitle: contas.length < 2 || p.forma == 'fiado'
                      ? null
                      : Text(
                          'Entra em ${contasPorId[p.contaId ?? contaPadrao(contas, p.forma)]?.str('nome') ?? 'Caixa'} · toque para trocar'),
                  onTap: contas.length < 2 || p.forma == 'fiado'
                      ? null
                      : () => _trocarConta(p, contas),
                  trailing: IconButton(
                    icon: const Icon(Icons.close),
                    onPressed: () =>
                        setState(() => _pagamentos.removeAt(indice)),
                  ),
                ),
              const SizedBox(height: 4),
              _Linha('Restante', formatarMoeda(_restante < 0 ? 0 : _restante),
                  forte: _restante > 0),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: (_salvando || _itens.isEmpty || _restante != 0)
                    ? null
                    : () => _concluir(pecasPorId, parametros, contas),
                icon: _salvando
                    ? const SizedBox(
                        height: 18,
                        width: 18,
                        child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.check),
                label: const Text('Concluir venda'),
              ),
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
            ?.copyWith(fontWeight: FontWeight.w700)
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
