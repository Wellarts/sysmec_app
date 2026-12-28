import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/data/armazem.dart';
import '../../core/data/consultas.dart';
import '../../core/ui/campos.dart';
import '../../core/ui/selecionar.dart';
import '../../core/util/atributos_veiculo.dart';
import '../../core/util/busca.dart';
import '../../core/util/calculos.dart';
import '../../core/util/formatos.dart';
import '../../core/util/json.dart';
import '../../core/util/listas_veiculo.dart';
import '../auth/perfil.dart';
import '../clientes/cliente_form_page.dart';
import 'veiculos_page.dart';

/// Cadastro e edição de veículo. Devolve o id ao fechar (usado pela abertura de OS).
class VeiculoFormPage extends ConsumerStatefulWidget {
  const VeiculoFormPage(
      {super.key, required this.perfil, this.veiculoId, this.clienteInicialId});

  final Perfil perfil;
  final String? veiculoId;
  final String? clienteInicialId;

  @override
  ConsumerState<VeiculoFormPage> createState() => _VeiculoFormPageState();
}

class _VeiculoFormPageState extends ConsumerState<VeiculoFormPage> {
  final _chave = GlobalKey<FormState>();
  final _marcaOutra = TextEditingController();
  final _corOutra = TextEditingController();
  final _modelo = TextEditingController();
  final _ano = TextEditingController();
  final _identificador = TextEditingController();
  final _medidor = TextEditingController();
  final _observacoes = TextEditingController();
  String? _clienteId;
  String? _marcaSel;
  String? _corSel;
  String _tipo = 'carro';
  String _unidade = 'km';
  bool _carregando = true;
  Json _aoAbrir = const {};

  /// Campos próprios de cada tipo. O texto fica guardado ao trocar de tipo.
  final _atributos = {
    for (final chave in chavesAtributos) chave: TextEditingController()
  };
  Map<String, Json> _atributosAoAbrir = const {};

  bool get _novo => widget.veiculoId == null;
  bool get _podeEditar => _novo || widget.perfil.funcao != Funcao.mecanico;

  @override
  void initState() {
    super.initState();
    _clienteId = widget.clienteInicialId;
    _carregar();
  }

  Future<void> _carregar() async {
    if (!_novo) {
      final v =
          await ref.read(armazemProvider).obter('veiculos', widget.veiculoId!);
      if (v != null) {
        _clienteId = v.strN('cliente_id');
        _tipo = v.str('tipo', 'carro');
        _unidade = v.str('unidade_medidor', 'km');
        final marca = v.str('marca').trim();
        if (marca.isNotEmpty) {
          if (marcasDoTipo(_tipo).contains(marca) && marca != marcaOutros) {
            _marcaSel = marca;
          } else {
            _marcaSel = marcaOutros;
            _marcaOutra.text = marca == marcaOutros ? '' : marca;
          }
        }
        _modelo.text = v.str('modelo');
        _ano.text = v.strN('ano') ?? '';
        _identificador.text = v.str('identificador');
        final cor = v.str('cor').trim();
        if (cor.isNotEmpty) {
          final igual = coresVeiculo
              .where((c) => c != corOutra && c.toLowerCase() == cor.toLowerCase())
              .firstOrNull;
          if (igual != null) {
            _corSel = igual;
          } else {
            _corSel = corOutra;
            _corOutra.text = cor == corOutra ? '' : cor;
          }
        }
        _medidor.text = v.strN('medidor_atual') == null
            ? ''
            : formatarQuantidade(v.decimal('medidor_atual'));
        _observacoes.text = v.str('observacoes');
        _aoAbrir = _dados();
        _atributosAoAbrir =
            await lerAtributos(ref.read(armazemProvider), widget.veiculoId!);
        for (final a in _atributosAoAbrir.entries) {
          _atributos[a.key]?.text = a.value.str('valor');
        }
      }
    }
    if (mounted) setState(() => _carregando = false);
  }

  @override
  void dispose() {
    for (final c in [
      _marcaOutra,
      _modelo,
      _ano,
      _identificador,
      _corOutra,
      _medidor,
      _observacoes,
      ..._atributos.values,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  /// O que será gravado, conforme está na tela.
  Json _dados() => {
        'cliente_id': _clienteId,
        'tipo': _tipo,
        'marca': _marcaSel == null
            ? null
            : (_marcaSel == marcaOutros
              ? vazioParaNulo(_marcaOutra.text)
              : _marcaSel),
        'modelo': vazioParaNulo(_modelo.text),
        'ano': int.tryParse(_ano.text.trim()),
        'identificador': vazioParaNulo(_identificador.text),
        'cor': _corSel == null
            ? null
            : (_corSel == corOutra ? vazioParaNulo(_corOutra.text) : _corSel),
        'medidor_atual': lerNumeroComSinal(_medidor.text),
        'unidade_medidor': _unidade,
        'observacoes': vazioParaNulo(_observacoes.text),
      };

  Future<void> _salvar() async {
    if (!_chave.currentState!.validate()) return;
    final repetido = veiculoComIdentificador(
        ref.read(tabelaProvider('veiculos')).valueOrNull ?? const [],
        _identificador.text,
        exceto: widget.veiculoId);
    if (repetido != null) {
      final dono =
          ref.read(clientesMapaProvider).valueOrNull?[repetido.str('cliente_id')];
      final nome = [repetido.str('marca'), repetido.str('modelo')]
          .where((t) => t.isNotEmpty)
          .join(' ');
      final continuar = await confirmar(context,
          titulo: 'Veículo já cadastrado?',
          mensagem: '${_identificador.text.trim()} já está em '
              '${nome.isEmpty ? 'outro veículo' : nome}'
              '${dono == null ? '' : ', de ${dono.nome}'}. '
              'Se for o mesmo veículo, cancele e edite o cadastro dele.',
          confirmacao: 'Salvar mesmo assim');
      if (!continuar || !mounted) return;
    }
    final armazem = ref.read(armazemProvider);
    final dados = _dados();
    final id = await armazem.emLote(() async {
      final String id;
      if (_novo) {
        id = await armazem.inserir(
            'veiculos', {'oficina_id': widget.perfil.oficinaId, ...dados});
      } else {
        id = widget.veiculoId!;
        await armazem.atualizar(
            'veiculos', id, camposAlterados(_aoAbrir, dados));
      }
      await gravarAtributos(
        armazem,
        oficinaId: widget.perfil.oficinaId,
        veiculoId: id,
        antes: _atributosAoAbrir,
        valores: {
          for (final a in atributosDoTipo(_tipo))
            a.chave: vazioParaNulo(_atributos[a.chave]!.text)
        },
      );
      return id;
    });
    if (mounted) Navigator.of(context).pop(id);
  }

  Future<void> _novoCliente() async {
    final id = await Navigator.of(context).push<String>(MaterialPageRoute(
        builder: (_) => ClienteFormPage(perfil: widget.perfil)));
    if (id != null && mounted) setState(() => _clienteId = id);
  }

  Future<void> _excluir() async {
    final ok = await confirmar(context,
        titulo: 'Excluir veículo?',
        mensagem: 'O veículo deixará de aparecer na lista.',
        confirmacao: 'Excluir');
    if (!ok) return;
    await ref.read(armazemProvider).excluir('veiculos', widget.veiculoId!);
    if (mounted) Navigator.of(context).pop();
  }

  Widget _campoAtributo(AtributoVeiculo a) {
    final controlador = _atributos[a.chave]!;
    final opcoes = a.opcoes;
    if (opcoes != null) {
      return CampoEscolha<String>(
        key: ValueKey(a.chave),
        rotulo: a.rotulo,
        habilitado: _podeEditar,
        opcoes: [for (final o in opcoes) Opcao(o, o)],
        valor: vazioParaNulo(controlador.text),
        aoEscolher: (v) => setState(() => controlador.text = v),
        aoLimpar: () => setState(controlador.clear),
      );
    }
    return CampoTexto(
      key: ValueKey(a.chave),
      controlador: controlador,
      rotulo: a.rotulo,
      dica: a.dica,
      habilitado: _podeEditar,
      teclado: a.inteiro ? TextInputType.number : null,
      validador: (v) {
        if (!a.inteiro || v == null || v.trim().isEmpty) return null;
        return (int.tryParse(v.trim()) ?? 0) > 0 ? null : 'Número inválido';
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final clientes = lerClientes(ref);
    final opcoesClientes = [
      for (final c in clientes.values)
        Opcao<String>(c.id, c.nome, c.whatsapp ?? c.telefone),
    ]..sort((a, b) => normalizar(a.titulo).compareTo(normalizar(b.titulo)));

    return Scaffold(
      appBar: AppBar(
        title: Text(_novo ? 'Novo veículo' : 'Veículo'),
        actions: [
          if (!_novo && _podeEditar)
            IconButton(
                icon: const Icon(Icons.delete_outline),
                tooltip: 'Excluir',
                onPressed: _excluir),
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
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: CampoEscolha<String>(
                          rotulo: 'Cliente',
                          icone: Icons.person_outline,
                          obrigatorio: true,
                          habilitado: _podeEditar,
                          opcoes: opcoesClientes,
                          valor: _clienteId,
                          aoEscolher: (v) => setState(() => _clienteId = v),
                        ),
                      ),
                      if (_podeEditar)
                        Padding(
                          padding: const EdgeInsets.only(left: 8, top: 4),
                          child: IconButton.filledTonal(
                            tooltip: 'Cadastrar novo cliente',
                            icon: const Icon(Icons.person_add_alt_1_outlined),
                            onPressed: _novoCliente,
                          ),
                        ),
                    ],
                  ),
                  CampoEscolha<String>(
                    rotulo: 'Tipo',
                    icone: iconeVeiculo(_tipo),
                    obrigatorio: true,
                    habilitado: _podeEditar,
                    opcoes: [
                      for (final e in rotulosTipoVeiculo.entries)
                        Opcao(e.key, e.value)
                    ],
                    valor: _tipo,
                    aoEscolher: (v) => setState(() {
                      _tipo = v;
                      // Marca de lista de outro tipo deixa de valer.
                      if (_marcaSel != null &&
                          _marcaSel != marcaOutros &&
                          !marcasDoTipo(v).contains(_marcaSel)) {
                        _marcaSel = null;
                      }
                    }),
                  ),
                  CampoEscolha<String>(
                    rotulo: 'Marca',
                    icone: Icons.sell_outlined,
                    habilitado: _podeEditar,
                    opcoes: [for (final m in marcasDoTipo(_tipo)) Opcao(m, m)],
                    valor: _marcaSel,
                    aoEscolher: (v) => setState(() => _marcaSel = v),
                    aoLimpar: () => setState(() => _marcaSel = null),
                  ),
                  if (_marcaSel == marcaOutros)
                    CampoTexto(
                      controlador: _marcaOutra,
                      rotulo: 'Qual é a marca?',
                      obrigatorio: true,
                      habilitado: _podeEditar,
                      capitalizacao: TextCapitalization.words,
                    ),
                  CampoTexto(
                      controlador: _modelo,
                      rotulo: 'Modelo',
                      habilitado: _podeEditar),
                  CampoTexto(
                    controlador: _ano,
                    rotulo: 'Ano',
                    habilitado: _podeEditar,
                    teclado: TextInputType.number,
                    validador: (v) {
                      if (v == null || v.trim().isEmpty) return null;
                      final n = int.tryParse(v.trim());
                      return (n == null || n < 1900 || n > 2100)
                          ? 'Ano inválido'
                          : null;
                    },
                  ),
                  CampoTexto(
                    controlador: _identificador,
                    rotulo: switch (_tipo) {
                      'bicicleta' => 'Número do quadro',
                      'eletrico' => 'Placa ou número de série',
                      _ => 'Placa',
                    },
                    habilitado: _podeEditar,
                  ),
                  for (final a in atributosDoTipo(_tipo)) _campoAtributo(a),
                  CampoEscolha<String>(
                    rotulo: 'Cor',
                    icone: Icons.palette_outlined,
                    habilitado: _podeEditar,
                    opcoes: [for (final c in coresVeiculo) Opcao(c, c)],
                    valor: _corSel,
                    aoEscolher: (v) => setState(() => _corSel = v),
                    aoLimpar: () => setState(() => _corSel = null),
                  ),
                  if (_corSel == corOutra)
                    CampoTexto(
                      controlador: _corOutra,
                      rotulo: 'Qual é a cor?',
                      obrigatorio: true,
                      habilitado: _podeEditar,
                      capitalizacao: TextCapitalization.words,
                    ),
                  CampoQuantidade(
                    controlador: _medidor,
                    rotulo: 'Medidor atual ($_unidade)',
                    obrigatorio: false,
                    habilitado: _podeEditar,
                  ),
                  CampoEscolha<String>(
                    rotulo: 'Unidade do medidor',
                    habilitado: _podeEditar,
                    opcoes: const [
                      Opcao('km', 'Quilômetros'),
                      Opcao('horas', 'Horas de uso')
                    ],
                    valor: _unidade,
                    aoEscolher: (v) => setState(() => _unidade = v),
                  ),
                  CampoTexto(
                      controlador: _observacoes,
                      rotulo: 'Observações',
                      linhas: 3,
                      habilitado: _podeEditar),
                  if (_podeEditar)
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton(
                          onPressed: _salvar, child: const Text('Salvar')),
                    )
                  else
                    const Text(
                        'Somente administrador e atendente podem editar veículos.'),
                ],
              ),
            ),
    );
  }
}
