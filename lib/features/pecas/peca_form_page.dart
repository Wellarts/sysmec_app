import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/data/armazem.dart';
import '../../core/ui/campos.dart';
import '../../core/ui/cartao.dart';
import '../../core/ui/desfazer.dart';
import '../../core/ui/leitor_codigo.dart';
import '../../core/ui/selecionar.dart';
import '../../core/util/formatos.dart';
import '../../core/util/json.dart';
import '../auth/perfil.dart';
import 'pecas_page.dart';

/// Cadastro e edição de peça. O saldo é do servidor: aqui só se faz ajuste de estoque.
class PecaFormPage extends ConsumerStatefulWidget {
  const PecaFormPage({super.key, required this.perfil, this.pecaId});

  final Perfil perfil;
  final String? pecaId;

  @override
  ConsumerState<PecaFormPage> createState() => _PecaFormPageState();
}

class _PecaFormPageState extends ConsumerState<PecaFormPage> {
  final _chave = GlobalKey<FormState>();
  final _nome = TextEditingController();
  final _sku = TextEditingController();
  final _barras = TextEditingController();
  final _unidade = TextEditingController(text: 'un');
  final _preco = TextEditingController();
  final _minimo = TextEditingController();
  final _local = TextEditingController();
  String? _fornecedorId;
  bool _ativo = true;
  bool _carregando = true;
  Json _aoAbrir = const {};

  bool get _novo => widget.pecaId == null;
  bool get _podeEditar => widget.perfil.funcao != Funcao.mecanico;

  @override
  void initState() {
    super.initState();
    _carregar();
  }

  Future<void> _carregar() async {
    if (!_novo) {
      final p = await ref.read(armazemProvider).obter('pecas', widget.pecaId!);
      if (p != null) {
        _nome.text = p.str('nome');
        _sku.text = p.str('sku');
        _barras.text = p.str('codigo_barras');
        _unidade.text = p.str('unidade', 'un');
        _preco.text = formatarMoeda(p.inteiro('preco_venda_centavos'))
            .replaceFirst('R\$ ', '');
        _minimo.text = p.decimal('estoque_minimo') == 0
            ? ''
            : formatarQuantidade(p.decimal('estoque_minimo'));
        _local.text = p.str('localizacao');
        _fornecedorId = p.strN('fornecedor_id');
        _ativo = p.flag('ativo');
        _aoAbrir = _dados();
      }
    }
    if (mounted) setState(() => _carregando = false);
  }

  @override
  void dispose() {
    for (final c in [_nome, _sku, _barras, _unidade, _preco, _minimo, _local]) {
      c.dispose();
    }
    super.dispose();
  }

  /// O que será gravado, conforme está na tela.
  /// Nunca enviar estoque_atual nem estoque_reservado: o servidor controla os saldos.
  Json _dados() => {
        'nome': _nome.text.trim(),
        'sku': vazioParaNulo(_sku.text),
        'codigo_barras': vazioParaNulo(_barras.text),
        'unidade': vazioParaNulo(_unidade.text) ?? 'un',
        'preco_venda_centavos': lerMoeda(_preco.text) ?? 0,
        'estoque_minimo': lerNumeroComSinal(_minimo.text) ?? 0,
        'localizacao': vazioParaNulo(_local.text),
        'fornecedor_id': _fornecedorId,
        'ativo': _ativo,
      };

  Future<void> _salvar() async {
    if (!_chave.currentState!.validate()) return;
    final armazem = ref.read(armazemProvider);
    final dados = _dados();
    if (_novo) {
      await armazem
          .inserir('pecas', {'oficina_id': widget.perfil.oficinaId, ...dados});
    } else {
      await armazem.atualizar(
          'pecas', widget.pecaId!, camposAlterados(_aoAbrir, dados));
    }
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _ajustar(Json peca) async {
    final quantidade = TextEditingController();
    final motivo = TextEditingController();
    final chave = GlobalKey<FormState>();
    final confirmou = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Ajustar estoque'),
        content: Form(
          autovalidateMode: AutovalidateMode.onUserInteractionIfError,
          key: chave,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                  'Saldo atual: ${formatarQuantidade(peca.decimal('estoque_atual'))}'),
              const Text('Para retirar, use o sinal de menos. Ex.: -2'),
              const SizedBox(height: 12),
              CampoQuantidade(
                controlador: quantidade,
                rotulo: 'Quantidade',
                comSinal: true,
              ),
              CampoTexto(
                  controlador: motivo, rotulo: 'Motivo', obrigatorio: true),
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
            child: const Text('Ajustar'),
          ),
        ],
      ),
    );
    final valor = lerNumeroComSinal(quantidade.text);
    final texto = motivo.text.trim();
    if (confirmou != true || valor == null || valor == 0) return;
    await ref.read(armazemProvider).inserir('movimentos_estoque', {
      'oficina_id': widget.perfil.oficinaId,
      'peca_id': widget.pecaId,
      'tipo': 'ajuste',
      'quantidade': valor,
      'observacao': texto,
    });
    if (mounted) {
      avisar(context, 'Ajuste enviado. O saldo atualiza após a sincronização.');
    }
  }

  /// Últimos movimentos da peça; o administrador desfaz ajustes lançados à mão.
  List<Widget> _historico(BuildContext context) {
    final texto = Theme.of(context).textTheme;
    final agora = DateTime.now();
    final movs = lerTabela(ref, 'movimentos_estoque')
        .where((m) => m.str('peca_id') == widget.pecaId)
        .toList()
      ..sort((a, b) => (b.data('created_at') ?? agora)
          .compareTo(a.data('created_at') ?? agora));
    const rotulos = {
      'entrada': 'Entrada',
      'saida': 'Saída',
      'ajuste': 'Ajuste',
      'devolucao': 'Devolução',
    };
    bool desfazivel(Json m) =>
        m.str('tipo') == 'ajuste' &&
        m.strN('os_id') == null &&
        m.strN('venda_id') == null &&
        m.strN('pagamento_id') == null &&
        m.strN('desfeito_em') == null &&
        !(m.strN('observacao') ?? '').startsWith('Desfazer');
    return [
      const TituloSecao('Últimos movimentos'),
      if (movs.isEmpty) const Text('Nenhum movimento registrado.'),
      for (final m in movs.take(15))
        ListTile(
          contentPadding: EdgeInsets.zero,
          dense: true,
          title: Text(
              '${rotulos[m.str('tipo')] ?? m.str('tipo')} · ${formatarQuantidade(m.decimal('quantidade'))}'
              '${m.strN('desfeito_em') != null ? ' (desfeito)' : ''}',
              style: texto.titleSmall),
          subtitle: Text([
            if (m.data('created_at') != null)
              formatarDataHora(m.data('created_at')!),
            if (m.strN('observacao') != null) m.str('observacao'),
          ].join(' · ')),
          trailing: desfazivel(m)
              ? IconButton(
                  icon: const Icon(Icons.undo),
                  tooltip: 'Desfazer ajuste',
                  onPressed: () => desfazerOperacao(context, ref,
                      titulo: 'Desfazer este ajuste?',
                      mensagem:
                          'Será lançado um ajuste contrário para devolver o saldo.',
                      rpc: 'desfazer_movimento',
                      params: {'p_mov': m.str('id')},
                      sucesso: 'Ajuste desfeito.'),
                )
              : null,
        ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final fornecedores = lerTabela(ref, 'fornecedores');
    final peca = _novo
        ? null
        : lerTabela(ref, 'pecas')
            .where((p) => p.str('id') == widget.pecaId)
            .firstOrNull;

    return Scaffold(
      appBar: AppBar(
        title: Text(_novo ? 'Nova peça' : 'Peça'),
        actions: [
          if (!_novo && _podeEditar)
            IconButton(
              icon: const Icon(Icons.delete_outline),
              tooltip: 'Excluir',
              onPressed: () async {
                final ok = await confirmar(context,
                    titulo: 'Excluir peça?',
                    mensagem: 'A peça deixará de aparecer na lista.',
                    confirmacao: 'Excluir');
                if (!ok) return;
                await ref
                    .read(armazemProvider)
                    .excluir('pecas', widget.pecaId!);
                if (context.mounted) Navigator.of(context).pop();
              },
            ),
        ],
      ),
      body: _carregando
          ? const Center(child: CircularProgressIndicator())
          : Form(
              autovalidateMode: AutovalidateMode.onUserInteractionIfError,
              key: _chave,
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  if (peca != null)
                    Cartao(
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceAround,
                        children: [
                          _Saldo(
                              'Em estoque',
                              formatarQuantidade(
                                  peca.decimal('estoque_atual'))),
                          _Saldo(
                              'Reservado',
                              formatarQuantidade(
                                  peca.decimal('estoque_reservado'))),
                          _Saldo('Disponível',
                              formatarQuantidade(disponivel(peca))),
                        ],
                      ),
                    ),
                  const SizedBox(height: 12),
                  CampoTexto(
                      controlador: _nome,
                      rotulo: 'Nome',
                      obrigatorio: true,
                      habilitado: _podeEditar),
                  CampoTexto(
                      controlador: _sku,
                      rotulo: 'Código (SKU)',
                      habilitado: _podeEditar),
                  CampoTexto(
                      controlador: _barras,
                      rotulo: 'Código de barras',
                      acao: _podeEditar
                          ? BotaoLerCodigo(aoLer: (c) => _barras.text = c)
                          : null,
                      habilitado: _podeEditar),
                  CampoTexto(
                      controlador: _unidade,
                      rotulo: 'Unidade (un, L, kg...)',
                      habilitado: _podeEditar),
                  CampoMoeda(
                      controlador: _preco,
                      rotulo: 'Preço de venda',
                      obrigatorio: true,
                      habilitado: _podeEditar),
                  CampoTexto(
                    controlador: _minimo,
                    rotulo: 'Estoque mínimo',
                    habilitado: _podeEditar,
                    teclado:
                        const TextInputType.numberWithOptions(decimal: true),
                    validador: (v) {
                      if (v == null || v.trim().isEmpty) return null;
                      final n = lerNumeroComSinal(v);
                      return (n == null || n < 0) ? 'Valor inválido' : null;
                    },
                  ),
                  CampoTexto(
                      controlador: _local,
                      rotulo: 'Localização',
                      habilitado: _podeEditar),
                  CampoEscolha<String>(
                    rotulo: 'Fornecedor',
                    icone: Icons.local_shipping_outlined,
                    habilitado: _podeEditar,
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
                    title: const Text('Peça ativa'),
                    value: _ativo,
                    onChanged:
                        _podeEditar ? (v) => setState(() => _ativo = v) : null,
                  ),
                  if (_podeEditar) ...[
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton(
                          onPressed: _salvar, child: const Text('Salvar')),
                    ),
                    if (!_novo && peca != null) ...[
                      const SizedBox(height: 8),
                      SizedBox(
                        width: double.infinity,
                        child: OutlinedButton.icon(
                          onPressed: () => _ajustar(peca),
                          icon: const Icon(Icons.tune),
                          label: const Text('Ajustar estoque'),
                        ),
                      ),
                    ],
                  ] else
                    const Text('Somente administrador e atendente podem editar peças.'),
                  if (!_novo && widget.perfil.funcao == Funcao.admin)
                    ..._historico(context),
                ],
              ),
            ),
    );
  }
}

class _Saldo extends StatelessWidget {
  const _Saldo(this.rotulo, this.valor);

  final String rotulo;
  final String valor;

  @override
  Widget build(BuildContext context) {
    final texto = Theme.of(context).textTheme;
    return Column(
      children: [
        Text(valor,
            style: texto.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
        Text(rotulo, style: texto.bodySmall),
      ],
    );
  }
}
