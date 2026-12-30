import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/data/armazem.dart';
import '../../core/data/consultas.dart';
import '../../core/ui/seletor.dart';
import '../../core/ui/campos.dart';
import '../../core/ui/selecionar.dart';
import '../../core/util/agenda.dart';
import '../../core/util/busca.dart';
import '../../core/util/formatos.dart';
import '../../core/util/json.dart';
import '../../core/util/lembretes.dart';
import '../auth/perfil.dart';
import '../veiculos/veiculo_form_page.dart';

/// Abre uma OS (nasce como orçamento). Devolve o id ao fechar.
class OsFormPage extends ConsumerStatefulWidget {
  const OsFormPage({super.key, required this.perfil, this.agendamento});

  final Perfil perfil;

  /// Agendamento que vira esta OS: preenche os campos e é concluído ao salvar.
  final Json? agendamento;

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
  void initState() {
    super.initState();
    if (widget.agendamento case final a?) {
      _clienteId = a.strN('cliente_id');
      _veiculoId = a.strN('veiculo_id');
      _mecanicoId = a.strN('mecanico_id');
      _defeito.text = a.str('servico');
    }
  }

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
    final armazem = ref.read(armazemProvider);
    final agora = DateTime.now();
    final os = {
      'oficina_id': widget.perfil.oficinaId,
      'cliente_id': _clienteId,
      'veiculo_id': _veiculoId,
      'mecanico_responsavel_id': mecanicoEfetivo,
      'status': 'orcamento',
      // Sem internet, a OS só chega ao servidor depois: a data vai junto.
      'created_at': agora.toUtc().toIso8601String(),
      'defeito_relatado': vazioParaNulo(_defeito.text),
      'medidor_entrada': lerMedidor(_medidor.text),
    };
    final id = await armazem.emLote(() async {
      final id = await armazem.inserir('ordens_servico', os);
      if (widget.agendamento case final a?) {
        await armazem.atualizar('agendamentos', a.str('id'),
            conclusaoAgendamento(agora, osId: id));
      }
      return id;
    });
    if (mounted) Navigator.of(context).pop(id);
  }

  @override
  Widget build(BuildContext context) {
    final clientes = lerClientes(ref);
    final veiculos = lerTabela(ref, 'veiculos');
    final veiculo = porId(veiculos)[_veiculoId];
    final parametros = lerTabela(ref, 'parametros');
    final medidorObrigatorio =
        exigeMedidor(parametros, veiculo);
    final unidade = switch (veiculo?.strN('unidade_medidor')) {
      'km' => 'km',
      'horas' => 'horas',
      _ => 'km ou horas',
    };
    final limiteUso = parametroNumero(parametros, 'lembrete.revisao_medidor');
    final servico = _veiculoId == null || limiteUso <= 0
        ? null
        : ultimoServico(_veiculoId!, lerTabela(ref, 'ordens_servico'));
    final rodou = rodouDesde(servico, lerMedidor(_medidor.text));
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
    ]..sort((a, b) => normalizar(a.titulo).compareTo(normalizar(b.titulo)));
    final opcoesVeiculos = [
      for (final v in veiculos.where((v) => v.str('cliente_id') == _clienteId))
        Opcao<String>(v.str('id'), rotuloVeiculo(v)),
    ];

    return Scaffold(
      appBar: AppBar(title: const RotuloSeletor('Nova ordem de serviço')),
      body: Form(
        autovalidateMode: AutovalidateMode.onUserInteractionIfError,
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
            CampoTexto(
              controlador: _medidor,
              rotulo: 'Medidor na entrada ($unidade)'
                  '${medidorObrigatorio ? '' : ' - opcional'}',
              obrigatorio: medidorObrigatorio,
              aoMudar: (_) => setState(() {}),
              teclado: const TextInputType.numberWithOptions(decimal: true),
              validador: (v) =>
                  v == null || v.trim().isEmpty || lerMedidor(v) != null
                      ? null
                      : 'Valor inválido',
            ),
            if (rodou != null && rodou >= limiteUso)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Text(
                    'Já rodou ${formatarQuantidade(rodou)} $unidade desde o último '
                    'serviço: sugira a revisão ao cliente.',
                    style: TextStyle(
                        color: Theme.of(context).colorScheme.primary,
                        fontWeight: FontWeight.w600)),
              ),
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
