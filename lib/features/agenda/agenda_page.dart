import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/data/armazem.dart';
import '../../core/data/consultas.dart';
import '../../core/ui/campos.dart';
import '../../core/ui/cartao.dart';
import '../../core/util/agenda.dart';
import '../../core/util/json.dart';
import '../auth/perfil.dart';
import 'agenda_dados.dart';
import 'agendamento_form_page.dart';
import 'agendamento_page.dart';
import 'lembretes_page.dart';

/// Agenda da oficina, um dia por vez.
class AgendaPage extends ConsumerStatefulWidget {
  const AgendaPage({super.key, required this.perfil});

  final Perfil perfil;

  @override
  ConsumerState<AgendaPage> createState() => _AgendaPageState();
}

class _AgendaPageState extends ConsumerState<AgendaPage> {
  /// null = hoje, mesmo que o app fique aberto de um dia para o outro.
  DateTime? _escolhido;

  void _mover(DateTime dia, int dias) => setState(
      () => _escolhido = DateTime(dia.year, dia.month, dia.day + dias));

  Future<void> _escolherDia(DateTime dia) async {
    final hoje = DateTime.now();
    final d = await showDatePicker(
      context: context,
      initialDate: dia,
      firstDate: DateTime(dia.year - 2),
      lastDate: DateTime(
          (dia.isAfter(hoje) ? dia : hoje).year + 2, 12, 31),
    );
    if (d != null && mounted) setState(() => _escolhido = d);
  }

  Future<void> _novo(DateTime dia) async {
    final gravado = await Navigator.of(context).push<DateTime>(
      MaterialPageRoute(
          builder: (_) =>
              AgendamentoFormPage(perfil: widget.perfil, dia: dia)),
    );
    // Mostra o dia em que o serviço ficou.
    if (gravado != null && mounted) setState(() => _escolhido = gravado);
  }

  @override
  Widget build(BuildContext context) {
    final balcao = widget.perfil.funcao != Funcao.mecanico;
    final agora = DateTime.now();
    final dia = _escolhido ?? agora;
    final agenda = lerAgenda(ref, widget.perfil);
    final lista = agendamentosDoDia(agenda, dia);
    final amanha = balcao
        ? agendadosPara(agenda, diaSeguinte(agora))
        : const <Json>[];
    final pendentes = lembretesPendentes(amanha, agora).length;
    final clientes = lerClientes(ref);
    final veiculos = porId(lerTabela(ref, 'veiculos'));
    final mecanicos = porId(lerTabela(ref, 'mecanicos'));

    return Scaffold(
      backgroundColor: Colors.transparent,
      floatingActionButton: balcao
          ? FloatingActionButton.extended(
              onPressed: () => _novo(dia),
              icon: const Icon(Icons.add),
              label: const Text('Agendar'),
            )
          : null,
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            child: Row(
              children: [
                IconButton(
                  icon: const Icon(Icons.chevron_left),
                  tooltip: 'Dia anterior',
                  onPressed: () => _mover(dia, -1),
                ),
                Expanded(
                  child: TextButton.icon(
                    onPressed: () => _escolherDia(dia),
                    icon: const Icon(Icons.calendar_month_outlined),
                    label: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(rotuloDia(dia, agora)),
                    ),
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.chevron_right),
                  tooltip: 'Próximo dia',
                  onPressed: () => _mover(dia, 1),
                ),
                if (!mesmoDia(dia, agora))
                  IconButton(
                    icon: const Icon(Icons.today_outlined),
                    tooltip: 'Voltar para hoje',
                    onPressed: () => setState(() => _escolhido = null),
                  ),
              ],
            ),
          ),
          if (amanha.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
              child: Cartao(
                padding: const EdgeInsets.all(14),
                onTap: () => Navigator.of(context).push(MaterialPageRoute(
                    builder: (_) => LembretesPage(perfil: widget.perfil))),
                child: Row(
                  children: [
                    const Icon(Icons.send_outlined),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(pendentes == 0
                          ? 'Lembretes de amanhã: todos enviados'
                          : 'Lembretes de amanhã: $pendentes para enviar'),
                    ),
                    const Icon(Icons.chevron_right),
                  ],
                ),
              ),
            ),
          Expanded(
            child: lista.isEmpty
                ? const EstadoVazio(
                    mensagem: 'Nenhum agendamento neste dia',
                    icone: Icons.event_available_outlined)
                : ListView.separated(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 96),
                    itemCount: lista.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 8),
                    itemBuilder: (_, i) {
                      final a = lista[i];
                      return CartaoAgendamento(
                        agendamento: a,
                        cliente: clientes[a.str('cliente_id')]?.nome,
                        veiculo: rotuloVeiculo(veiculos[a.str('veiculo_id')]),
                        mecanico:
                            mecanicos[a.str('mecanico_id')]?.strN('nome'),
                        aoTocar: () => Navigator.of(context).push(
                          MaterialPageRoute(
                              builder: (_) => AgendamentoPage(
                                  perfil: widget.perfil,
                                  agendamentoId: a.str('id'))),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

class CartaoAgendamento extends StatelessWidget {
  const CartaoAgendamento({
    super.key,
    required this.agendamento,
    required this.cliente,
    required this.veiculo,
    required this.mecanico,
    this.aoTocar,
    this.acao,
  });

  final Json agendamento;
  final String? cliente;
  final String veiculo;
  final String? mecanico;
  final VoidCallback? aoTocar;

  /// Botão no fim do cartão.
  final Widget? acao;

  @override
  Widget build(BuildContext context) {
    final esquema = Theme.of(context).colorScheme;
    final texto = Theme.of(context).textTheme;
    final a = agendamento;
    final status = a.str('status');
    final apoio = texto.bodySmall?.copyWith(color: esquema.onSurfaceVariant);
    return Cartao(
      padding: const EdgeInsets.all(14),
      onTap: aoTocar,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
              '${formatarHora(inicioAgendamento(a))} às '
              '${formatarHora(fimAgendamento(a))} · ${cliente ?? '-'}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: texto.titleMedium),
          Text(a.str('servico'), maxLines: 2, overflow: TextOverflow.ellipsis),
          Text([veiculo, if (mecanico != null) mecanico].join(' · '),
              maxLines: 1, overflow: TextOverflow.ellipsis, style: apoio),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              Etiqueta(rotulosStatusAgendamento[status] ?? status,
                  tom: tomAgendamento(status)),
              if (status == 'agendado' && a.strN('lembrete_em') != null)
                const Etiqueta('Cliente lembrado', tom: TomEtiqueta.sucesso),
            ],
          ),
          if (acao != null) ...[const SizedBox(height: 8), acao!],
        ],
      ),
    );
  }
}
