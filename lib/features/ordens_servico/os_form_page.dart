import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/data/armazem.dart';
import '../../core/data/consultas.dart';
import '../../core/ui/campos.dart';
import '../../core/ui/selecionar.dart';
import '../../core/util/formatos.dart';
import '../../core/util/json.dart';
import '../auth/perfil.dart';
import '../veiculos/veiculo_form_page.dart';

/// Abre uma OS (nasce como orçamento). Devolve o id ao fechar.
class OsFormPage extends ConsumerStatefulWidget {
  const OsFormPage({super.key, required this.perfil});

  final Perfil perfil;

  @override
  ConsumerState<OsFormPage> createState() => _OsFormPageState();
}

class _OsFormPageState extends ConsumerState<OsFormPage> {
  final _chave = GlobalKey<FormState>();
  final _defeito = TextEditingController();
  final _medidor = TextEditingController();
  String? _clienteId;
  String? _veiculoId;
  String? _mecanicoId;
  bool _mecanicoEscolhido = false;

  @override
  void dispose() {
    _defeito.dispose();
    _medidor.dispose();
    super.dispose();
  }

  Future<void> _novoVeiculo() async {
    final id = await Navigator.of(context).push<String>(
      MaterialPageRoute(
        builder: (_) => VeiculoFormPage(
            perfil: widget.perfil, clienteInicialId: _clienteId),
      ),
    );
    if (id != null) setState(() => _veiculoId = id);
  }

  Future<void> _salvar(String? mecanicoEfetivo) async {
    if (!_chave.currentState!.validate()) return;
    final id = await ref.read(armazemProvider).inserir('ordens_servico', {
      'oficina_id': widget.perfil.oficinaId,
      'cliente_id': _clienteId,
      'veiculo_id': _veiculoId,
      'mecanico_responsavel_id': mecanicoEfetivo,
      'status': 'orcamento',
      'defeito_relatado': vazioParaNulo(_defeito.text),
      'medidor_entrada': lerNumeroComSinal(_medidor.text),
    });
    if (mounted) Navigator.of(context).pop(id);
  }

  @override
  Widget build(BuildContext context) {
    final clientes = lerClientes(ref);
    final veiculos = lerTabela(ref, 'veiculos');
    final mecanicos =
        lerTabela(ref, 'mecanicos').where((m) => m.flag('ativo')).toList();

    // Mecânico logado já vem como responsável, a menos que escolha outro.
    final meu = widget.perfil.funcao == Funcao.mecanico
        ? mecanicoDoUsuario(mecanicos, widget.perfil)
        : null;
    final mecanicoEfetivo =
        _mecanicoEscolhido ? _mecanicoId : (_mecanicoId ?? meu?.strN('id'));

    final opcoesClientes = [
      for (final c in clientes.values)
        Opcao<String>(c.id, c.nome, c.whatsapp ?? c.telefone),
    ]..sort((a, b) => a.titulo.toLowerCase().compareTo(b.titulo.toLowerCase()));
    final opcoesVeiculos = [
      for (final v in veiculos.where((v) => v.str('cliente_id') == _clienteId))
        Opcao<String>(v.str('id'), rotuloVeiculo(v)),
    ];

    return Scaffold(
      appBar: AppBar(title: const Text('Nova ordem de serviço')),
      body: Form(
        key: _chave,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            CampoEscolha<String>(
              rotulo: 'Cliente',
              icone: Icons.person_outline,
              obrigatorio: true,
              opcoes: opcoesClientes,
              valor: _clienteId,
              aoEscolher: (v) => setState(() {
                _clienteId = v;
                _veiculoId = null;
              }),
            ),
            CampoEscolha<String>(
              rotulo: _clienteId == null
                  ? 'Veículo (escolha o cliente primeiro)'
                  : 'Veículo',
              icone: Icons.directions_car_outlined,
              obrigatorio: true,
              habilitado: _clienteId != null,
              opcoes: opcoesVeiculos,
              valor: _veiculoId,
              aoEscolher: (v) => setState(() => _veiculoId = v),
            ),
            if (_clienteId != null)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: _novoVeiculo,
                  icon: const Icon(Icons.add),
                  label: const Text('Cadastrar veículo deste cliente'),
                ),
              ),
            CampoEscolha<String>(
              rotulo: 'Mecânico responsável',
              icone: Icons.badge_outlined,
              opcoes: [
                for (final m in mecanicos)
                  Opcao<String>(
                      m.str('id'), m.str('nome'), m.strN('especialidade'))
              ],
              valor: mecanicoEfetivo,
              aoEscolher: (v) => setState(() {
                _mecanicoId = v;
                _mecanicoEscolhido = true;
              }),
              aoLimpar: () => setState(() {
                _mecanicoId = null;
                _mecanicoEscolhido = true;
              }),
            ),
            CampoTexto(
                controlador: _defeito, rotulo: 'Defeito relatado', linhas: 3),
            CampoQuantidade(
                controlador: _medidor,
                rotulo: 'Medidor na entrada (km ou horas)',
                obrigatorio: false),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                  onPressed: () => _salvar(mecanicoEfetivo),
                  child: const Text('Abrir OS')),
            ),
          ],
        ),
      ),
    );
  }
}
