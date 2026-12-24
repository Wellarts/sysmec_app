import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/data/armazem.dart';
import '../../core/data/consultas.dart';
import '../../core/ui/campos.dart';
import '../../core/ui/selecionar.dart';
import '../../core/util/formatos.dart';
import '../../core/util/json.dart';
import '../auth/perfil.dart';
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
  final _marca = TextEditingController();
  final _modelo = TextEditingController();
  final _ano = TextEditingController();
  final _identificador = TextEditingController();
  final _cor = TextEditingController();
  final _medidor = TextEditingController();
  final _observacoes = TextEditingController();
  String? _clienteId;
  String _tipo = 'carro';
  String _unidade = 'km';
  bool _carregando = true;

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
        _marca.text = v.str('marca');
        _modelo.text = v.str('modelo');
        _ano.text = v.strN('ano') ?? '';
        _identificador.text = v.str('identificador');
        _cor.text = v.str('cor');
        _medidor.text = v.strN('medidor_atual') == null
            ? ''
            : formatarQuantidade(v.decimal('medidor_atual'));
        _observacoes.text = v.str('observacoes');
      }
    }
    if (mounted) setState(() => _carregando = false);
  }

  @override
  void dispose() {
    for (final c in [
      _marca,
      _modelo,
      _ano,
      _identificador,
      _cor,
      _medidor,
      _observacoes
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _salvar() async {
    if (!_chave.currentState!.validate()) return;
    final armazem = ref.read(armazemProvider);
    final dados = <String, dynamic>{
      'cliente_id': _clienteId,
      'tipo': _tipo,
      'marca': vazioParaNulo(_marca.text),
      'modelo': vazioParaNulo(_modelo.text),
      'ano': int.tryParse(_ano.text.trim()),
      'identificador': vazioParaNulo(_identificador.text),
      'cor': vazioParaNulo(_cor.text),
      'medidor_atual': lerNumeroComSinal(_medidor.text),
      'unidade_medidor': _unidade,
      'observacoes': vazioParaNulo(_observacoes.text),
    };
    String id;
    if (_novo) {
      id = await armazem.inserir(
          'veiculos', {'oficina_id': widget.perfil.oficinaId, ...dados});
    } else {
      id = widget.veiculoId!;
      await armazem.atualizar('veiculos', id, dados);
    }
    if (mounted) Navigator.of(context).pop(id);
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

  @override
  Widget build(BuildContext context) {
    final clientes = lerClientes(ref);
    final opcoesClientes = [
      for (final c in clientes.values)
        Opcao<String>(c.id, c.nome, c.whatsapp ?? c.telefone),
    ]..sort((a, b) => a.titulo.toLowerCase().compareTo(b.titulo.toLowerCase()));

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
              key: _chave,
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  CampoEscolha<String>(
                    rotulo: 'Cliente',
                    icone: Icons.person_outline,
                    obrigatorio: true,
                    habilitado: _podeEditar,
                    opcoes: opcoesClientes,
                    valor: _clienteId,
                    aoEscolher: (v) => setState(() => _clienteId = v),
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
                    aoEscolher: (v) => setState(() => _tipo = v),
                  ),
                  CampoTexto(
                      controlador: _marca,
                      rotulo: 'Marca',
                      habilitado: _podeEditar),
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
                    rotulo: _tipo == 'bicicleta' ? 'Número do quadro' : 'Placa',
                    habilitado: _podeEditar,
                  ),
                  CampoTexto(
                      controlador: _cor,
                      rotulo: 'Cor',
                      habilitado: _podeEditar),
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
                        'Somente admin e atendente podem editar veículos.'),
                ],
              ),
            ),
    );
  }
}
