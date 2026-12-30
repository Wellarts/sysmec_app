import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/data/armazem.dart';
import '../../core/data/consultas.dart';
import '../../core/ui/campos.dart';
import '../../core/ui/cartao.dart';
import '../../core/ui/desfazer.dart';
import '../../core/util/agenda.dart';
import '../../core/util/formatos.dart';
import '../../core/util/json.dart';
import '../auth/perfil.dart';
import '../ordens_servico/os_detalhe_page.dart';
import '../ordens_servico/os_form_page.dart';
import 'agenda_dados.dart';
import 'agendamento_form_page.dart';

/// Um agendamento e o que dá para fazer com ele. O mecânico só consulta.
class AgendamentoPage extends ConsumerStatefulWidget {
  const AgendamentoPage(
      {super.key, required this.perfil, required this.agendamentoId});

  final Perfil perfil;
  final String agendamentoId;

  @override
  ConsumerState<AgendamentoPage> createState() => _AgendamentoPageState();
}

class _AgendamentoPageState extends ConsumerState<AgendamentoPage> {
  bool _ocupado = false;

  /// Evita que dois toques seguidos façam a mesma coisa duas vezes.
  Future<void> _fazer(Future<void> Function() acao) async {
    if (_ocupado) return;
    setState(() => _ocupado = true);
    try {
      await acao();
    } finally {
      if (mounted) setState(() => _ocupado = false);
    }
  }

  void _verOs(String osId) => Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => OsDetalhePage(perfil: widget.perfil, osId: osId)));

  Future<void> _abrirOs(Json a, bool pedirMedidor) async {
    final String? osId;
    if (pedirMedidor) {
      // A oficina exige o medidor na entrada: a OS precisa do formulário.
      osId = await Navigator.of(context).push<String>(MaterialPageRoute(
          builder: (_) => OsFormPage(perfil: widget.perfil, agendamento: a)));
    } else {
      final armazem = ref.read(armazemProvider);
      final agora = DateTime.now();
      osId = await armazem.emLote(() async {
        final id = await armazem.inserir(
            'ordens_servico', osDoAgendamento(a, agora));
        await armazem.atualizar('agendamentos', a.str('id'),
            conclusaoAgendamento(agora, osId: id));
        return id;
      });
    }
    if (osId != null && mounted) _verOs(osId);
  }

  Future<void> _concluir(Json a) async {
    final ok = await confirmar(context,
        titulo: 'Concluir sem abrir OS?',
        mensagem: 'O agendamento é encerrado e não pode mais ser alterado.',
        confirmacao: 'Concluir');
    if (!ok) return;
    await ref.read(armazemProvider).atualizar('agendamentos', a.str('id'),
        conclusaoAgendamento(DateTime.now()));
    if (mounted) avisar(context, 'Agendamento concluído.');
  }

  Future<void> _cancelar(Json a) async {
    final motivo = await pedirMotivo(context,
        titulo: 'Cancelar o agendamento?',
        mensagem: 'O horário fica livre. Para voltar atrás, agende de novo.',
        confirmacao: 'Cancelar agendamento');
    if (motivo == null) return;
    await ref.read(armazemProvider).atualizar('agendamentos', a.str('id'),
        cancelamentoAgendamento(DateTime.now(), motivo));
    if (mounted) avisar(context, 'Agendamento cancelado.');
  }

  @override
  Widget build(BuildContext context) {
    final a = porId(lerAgenda(ref, widget.perfil))[widget.agendamentoId];
    final cliente = lerClientes(ref)[a?.str('cliente_id')];
    final veiculo = porId(lerTabela(ref, 'veiculos'))[a?.str('veiculo_id')];
    final mecanico = porId(lerTabela(ref, 'mecanicos'))[a?.str('mecanico_id')];
    final os = porId(lerTabela(ref, 'ordens_servico'))[a?.str('os_id')];
    final pedirMedidor = exigeMedidor(lerTabela(ref, 'parametros'), veiculo);
    lerOficina(ref); // o nome da oficina vai na mensagem
    if (a == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Agendamento')),
        body: const EstadoVazio(
            mensagem: 'Este agendamento não está mais disponível',
            icone: Icons.event_busy_outlined),
      );
    }

    final esquema = Theme.of(context).colorScheme;
    final texto = Theme.of(context).textTheme;
    final status = a.str('status');
    final balcao = widget.perfil.funcao != Funcao.mecanico;
    final aberto = status == 'agendado';
    final inicio = inicioAgendamento(a);
    final lembrete = a.data('lembrete_em');

    Widget linha(String rotulo, String? valor) => valor == null
        ? const SizedBox.shrink()
        : Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(rotulo,
                    style: texto.bodySmall
                        ?.copyWith(color: esquema.onSurfaceVariant)),
                Text(valor),
              ],
            ),
          );

    VoidCallback? se(Future<void> Function() acao) =>
        _ocupado ? null : () => _fazer(acao);

    return Scaffold(
      appBar: AppBar(title: const Text('Agendamento')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Cartao(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                    '${rotuloDia(inicio, DateTime.now())}, '
                    '${formatarHora(inicio)} às ${formatarHora(fimAgendamento(a))}',
                    style: texto.titleLarge),
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerLeft,
                  child: Etiqueta(rotulosStatusAgendamento[status] ?? status,
                      tom: tomAgendamento(status)),
                ),
                linha('Cliente', cliente?.nome ?? '-'),
                linha('Veículo', rotuloVeiculo(veiculo)),
                linha('Serviço', a.str('servico')),
                linha('Mecânico', mecanico?.strN('nome')),
                linha('Observação', a.strN('observacao')),
                linha('Motivo do cancelamento', a.strN('motivo_cancelamento')),
                if (aberto && lembrete != null)
                  linha('Cliente lembrado em', formatarDataHora(lembrete)),
              ],
            ),
          ),
          const SizedBox(height: 16),
          if (os != null)
            FilledButton.icon(
                onPressed: () => _verOs(os.str('id')),
                icon: const Icon(Icons.build_outlined),
                label: const Text('Ver ordem de serviço')),
          if (aberto && balcao) ...[
            FilledButton.icon(
                onPressed: se(() => _abrirOs(a, pedirMedidor)),
                icon: const Icon(Icons.build_outlined),
                label: const Text('Abrir OS')),
            const SizedBox(height: 8),
            OutlinedButton.icon(
                onPressed: se(() => lembrarCliente(context, ref, a)),
                icon: const Icon(Icons.send),
                label: const Text('Lembrar no WhatsApp')),
            const SizedBox(height: 8),
            OutlinedButton.icon(
                onPressed: se(() => Navigator.of(context).push<DateTime>(
                    MaterialPageRoute(
                        builder: (_) => AgendamentoFormPage(
                            perfil: widget.perfil, agendamento: a)))),
                icon: const Icon(Icons.edit_calendar_outlined),
                label: const Text('Remarcar ou editar')),
            const SizedBox(height: 8),
            OutlinedButton.icon(
                onPressed: se(() => _concluir(a)),
                icon: const Icon(Icons.check),
                label: const Text('Concluir sem OS')),
            const SizedBox(height: 8),
            TextButton.icon(
                onPressed: se(() => _cancelar(a)),
                style: TextButton.styleFrom(foregroundColor: esquema.error),
                icon: Icon(Icons.event_busy_outlined, color: esquema.error),
                label: const Text('Cancelar agendamento')),
          ],
        ],
      ),
    );
  }
}
