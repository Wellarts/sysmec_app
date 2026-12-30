import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/tema.dart';
import '../../core/data/armazem.dart';
import '../../core/data/consultas.dart';
import '../../core/ui/campos.dart';
import '../../core/ui/selecionar.dart';
import '../../core/util/agenda.dart';
import '../../core/util/busca.dart';
import '../../core/util/formatos.dart';
import '../../core/util/json.dart';
import '../auth/perfil.dart';
import '../veiculos/veiculo_form_page.dart';

/// Marca um serviço, ou remarca e corrige o que já existe. Ao salvar, devolve o
/// dia em que ele ficou.
class AgendamentoFormPage extends ConsumerStatefulWidget {
  const AgendamentoFormPage(
      {super.key, required this.perfil, this.agendamento, this.dia});

  final Perfil perfil;

  /// null = agendamento novo.
  final Json? agendamento;

  /// Dia sugerido para o agendamento novo.
  final DateTime? dia;

  @override
  ConsumerState<AgendamentoFormPage> createState() =>
      _AgendamentoFormPageState();
}

class _AgendamentoFormPageState extends ConsumerState<AgendamentoFormPage> {
  final _chave = GlobalKey<FormState>();
  final _servico = TextEditingController();
  final _observacao = TextEditingController();
  String? _clienteId;
  String? _veiculoId;
  String? _mecanicoId;
  late DateTime _inicio;
  int _duracao = 60;
  bool _salvando = false;

  @override
  void initState() {
    super.initState();
    final a = widget.agendamento;
    if (a != null) {
      _clienteId = a.strN('cliente_id');
      _veiculoId = a.strN('veiculo_id');
      _mecanicoId = a.strN('mecanico_id');
      _servico.text = a.str('servico');
      _observacao.text = a.str('observacao');
      _inicio = inicioAgendamento(a);
      _duracao = a.inteiro('duracao_minutos');
    } else {
      final agora = DateTime.now();
      final dia = widget.dia ?? agora;
      // Hoje, sugere a próxima hora cheia; nos outros dias, o começo da manhã.
      _inicio = mesmoDia(dia, agora) && agora.hour >= 8 && agora.hour < 23
          ? DateTime(dia.year, dia.month, dia.day, agora.hour + 1)
          : DateTime(dia.year, dia.month, dia.day, 8);
    }
  }

  @override
  void dispose() {
    _servico.dispose();
    _observacao.dispose();
    super.dispose();
  }

  Future<void> _escolherData() async {
    final hoje = DateTime.now();
    final d = await showDatePicker(
      context: context,
      initialDate: _inicio,
      firstDate:
          _inicio.isBefore(hoje) ? _inicio : DateTime(hoje.year, hoje.month, hoje.day),
      lastDate: DateTime((_inicio.isAfter(hoje) ? _inicio : hoje).year + 2, 12, 31),
    );
    if (d == null || !mounted) return;
    setState(() => _inicio =
        DateTime(d.year, d.month, d.day, _inicio.hour, _inicio.minute));
  }

  Future<void> _escolherHora() async {
    final h = await showTimePicker(
        context: context, initialTime: TimeOfDay.fromDateTime(_inicio));
    if (h == null || !mounted) return;
    setState(() => _inicio = DateTime(
        _inicio.year, _inicio.month, _inicio.day, h.hour, h.minute));
  }

  Future<void> _novoVeiculo() async {
    final id = await Navigator.of(context).push<String>(
      MaterialPageRoute(
        builder: (_) => VeiculoFormPage(
            perfil: widget.perfil, clienteInicialId: _clienteId),
      ),
    );
    if (id != null && mounted) setState(() => _veiculoId = id);
  }

  Future<void> _salvar(List<Json> conflitos) async {
    if (_salvando || !_chave.currentState!.validate()) return;
    if (conflitos.isNotEmpty) {
      final ok = await confirmar(context,
          titulo: 'Horário já ocupado',
          mensagem: 'O mecânico já tem outro serviço neste horário. '
              'Quer salvar mesmo assim?',
          confirmacao: 'Salvar mesmo assim');
      if (!ok || !mounted) return;
    }
    setState(() => _salvando = true);
    final armazem = ref.read(armazemProvider);
    final antes = widget.agendamento;
    final dados = <String, dynamic>{
      'cliente_id': _clienteId,
      'veiculo_id': _veiculoId,
      'mecanico_id': _mecanicoId,
      // O servidor escreve a mesma hora de outro jeito: só envia se mudou.
      'inicio': antes != null && _inicio.isAtSameMomentAs(inicioAgendamento(antes))
          ? antes['inicio']
          : _inicio.toUtc().toIso8601String(),
      'duracao_minutos': _duracao,
      'servico': _servico.text.trim(),
      'observacao': vazioParaNulo(_observacao.text),
    };
    try {
      if (antes == null) {
        await armazem.inserir('agendamentos', {
          ...dados,
          'oficina_id': widget.perfil.oficinaId,
          'status': 'agendado',
        });
      } else {
        final mudou = camposAlterados(antes, dados);
        // O lembrete enviado falava do horário antigo.
        if (mudou.containsKey('inicio') && antes['lembrete_em'] != null) {
          mudou['lembrete_em'] = null;
        }
        await armazem.atualizar('agendamentos', antes.str('id'), mudou);
      }
    } finally {
      if (mounted) setState(() => _salvando = false);
    }
    if (mounted) Navigator.of(context).pop(_inicio);
  }

  Widget _campoToque(
          String rotulo, IconData icone, String valor, VoidCallback aoTocar) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: aoTocar,
          child: InputDecorator(
            decoration: decoracaoCampo(context, rotulo, icone: icone),
            child: Text(valor),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final clientes = lerClientes(ref);
    final veiculos = lerTabela(ref, 'veiculos');
    // O mecânico já escolhido continua na lista mesmo se foi desativado.
    final mecanicos = lerTabela(ref, 'mecanicos')
        .where((m) => m.flag('ativo') || m.str('id') == _mecanicoId);
    final conflitos = conflitosDeHorario(
      lerTabela(ref, 'agendamentos'),
      mecanicoId: _mecanicoId,
      inicio: _inicio,
      duracao: _duracao,
      exceto: widget.agendamento?.str('id'),
    );
    final esquema = Theme.of(context).colorScheme;
    final passou = _inicio.isBefore(DateTime.now());

    Widget alerta(String mensagem) => Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Text(mensagem,
              style:
                  TextStyle(color: esquema.error, fontWeight: FontWeight.w600)),
        );

    return Scaffold(
      appBar: AppBar(
          title: Text(widget.agendamento == null
              ? 'Novo agendamento'
              : 'Remarcar ou editar')),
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
              opcoes: [
                for (final c in clientes.values)
                  Opcao<String>(c.id, c.nome, c.whatsapp ?? c.telefone),
              ]..sort((a, b) =>
                  normalizar(a.titulo).compareTo(normalizar(b.titulo))),
              valor: _clienteId,
              aoEscolher: (v) => setState(() {
                if (v != _clienteId) _veiculoId = null;
                _clienteId = v;
              }),
            ),
            CampoEscolha<String>(
              rotulo: _clienteId == null
                  ? 'Veículo (escolha o cliente primeiro)'
                  : 'Veículo',
              icone: Icons.directions_car_outlined,
              obrigatorio: true,
              habilitado: _clienteId != null,
              opcoes: [
                for (final v in veiculos)
                  if (v.str('cliente_id') == _clienteId)
                    Opcao<String>(v.str('id'), rotuloVeiculo(v)),
              ],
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
            _campoToque('Dia', Icons.calendar_month_outlined,
                formatarData(_inicio), _escolherData),
            _campoToque('Hora', Icons.schedule, formatarHora(_inicio),
                _escolherHora),
            if (passou) alerta('Este horário já passou.'),
            CampoEscolha<int>(
              rotulo: 'Duração prevista',
              icone: Icons.timelapse,
              obrigatorio: true,
              opcoes: [
                for (final m in {...duracoesAgendamento, _duracao}.toList()
                  ..sort())
                  Opcao<int>(m, rotuloDuracao(m)),
              ],
              valor: _duracao,
              aoEscolher: (v) => setState(() => _duracao = v),
            ),
            CampoTexto(
              controlador: _servico,
              rotulo: 'Serviço',
              obrigatorio: true,
              linhas: 2,
              capitalizacao: TextCapitalization.sentences,
              formatadores: [LengthLimitingTextInputFormatter(500)],
            ),
            CampoEscolha<String>(
              rotulo: 'Mecânico (opcional)',
              icone: Icons.badge_outlined,
              opcoes: [
                for (final m in mecanicos)
                  Opcao<String>(
                      m.str('id'), m.str('nome'), m.strN('especialidade')),
              ],
              valor: _mecanicoId,
              aoEscolher: (v) => setState(() => _mecanicoId = v),
              aoLimpar: () => setState(() => _mecanicoId = null),
            ),
            for (final c in conflitos)
              alerta('O mecânico já tem um serviço das '
                  '${formatarHora(inicioAgendamento(c))} às '
                  '${formatarHora(fimAgendamento(c))}: ${c.str('servico')}'),
            CampoTexto(
              controlador: _observacao,
              rotulo: 'Observação da oficina (opcional)',
              linhas: 2,
              capitalizacao: TextCapitalization.sentences,
              formatadores: [LengthLimitingTextInputFormatter(1000)],
            ),
            FilledButton(
              onPressed: _salvando ? null : () => _salvar(conflitos),
              child: Text(widget.agendamento == null ? 'Agendar' : 'Salvar'),
            ),
          ],
        ),
      ),
    );
  }
}
