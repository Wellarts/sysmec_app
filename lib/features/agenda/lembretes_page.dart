import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/data/armazem.dart';
import '../../core/data/consultas.dart';
import '../../core/ui/campos.dart';
import '../../core/util/agenda.dart';
import '../../core/util/json.dart';
import '../auth/perfil.dart';
import 'agenda_dados.dart';
import 'agenda_page.dart';

/// Clientes de amanhã: um toque abre a mensagem pronta no WhatsApp.
class LembretesPage extends ConsumerWidget {
  const LembretesPage({super.key, required this.perfil});

  final Perfil perfil;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lista = agendadosPara(
        lerAgenda(ref, perfil), diaSeguinte(DateTime.now()));
    final clientes = lerClientes(ref);
    final veiculos = porId(lerTabela(ref, 'veiculos'));
    final mecanicos = porId(lerTabela(ref, 'mecanicos'));
    lerOficina(ref); // o nome da oficina vai na mensagem

    return Scaffold(
      appBar: AppBar(title: const Text('Lembretes de amanhã')),
      body: lista.isEmpty
          ? const EstadoVazio(
              mensagem: 'Nenhum agendamento para amanhã',
              icone: Icons.event_available_outlined)
          : ListView.separated(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
              itemCount: lista.length,
              separatorBuilder: (_, __) => const SizedBox(height: 8),
              itemBuilder: (_, i) {
                final a = lista[i];
                final lembrado = a.strN('lembrete_em') != null;
                void lembrar() => lembrarCliente(context, ref, a);
                return CartaoAgendamento(
                  agendamento: a,
                  cliente: clientes[a.str('cliente_id')]?.nome,
                  veiculo: rotuloVeiculo(veiculos[a.str('veiculo_id')]),
                  mecanico: mecanicos[a.str('mecanico_id')]?.strN('nome'),
                  acao: lembrado
                      ? TextButton.icon(
                          onPressed: lembrar,
                          icon: const Icon(Icons.send),
                          label: const Text('Enviar de novo'))
                      : FilledButton.tonalIcon(
                          onPressed: lembrar,
                          icon: const Icon(Icons.send),
                          label: const Text('Lembrar no WhatsApp')),
                );
              },
            ),
    );
  }
}
