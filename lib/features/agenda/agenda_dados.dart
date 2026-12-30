import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/data/armazem.dart';
import '../../core/data/consultas.dart';
import '../../core/ui/campos.dart';
import '../../core/ui/documento_pdf.dart';
import '../../core/util/agenda.dart';
import '../../core/util/json.dart';
import '../auth/perfil.dart';

/// Agendamentos que o usuário pode ver. O mecânico só vê os dele: os que passaram
/// para outra pessoa ainda chegam ao aparelho, mas saem da lista.
List<Json> lerAgenda(WidgetRef ref, Perfil perfil) {
  final todos = lerTabela(ref, 'agendamentos');
  if (perfil.funcao != Funcao.mecanico) return todos;
  final meu = mecanicoDoUsuario(lerTabela(ref, 'mecanicos'), perfil);
  if (meu == null) return const [];
  return todos.where((a) => a.strN('mecanico_id') == meu.str('id')).toList();
}

/// Abre o WhatsApp. É um provider para os testes não saírem do app.
final whatsappProvider = Provider<
    Future<bool> Function(
        {String? telefone, required String texto})>((ref) => abrirWhatsapp);

/// Abre a mensagem pronta e marca o cliente como lembrado.
Future<void> lembrarCliente(
    BuildContext context, WidgetRef ref, Json agendamento) async {
  final cliente = ref
      .read(clientesMapaProvider)
      .valueOrNull?[agendamento.str('cliente_id')];
  final veiculos = ref.read(tabelaProvider('veiculos')).valueOrNull;
  final oficinas = ref.read(tabelaProvider('oficinas')).valueOrNull;
  final armazem = ref.read(armazemProvider);
  final abriu = await ref.read(whatsappProvider)(
    telefone: cliente?.whatsapp ?? cliente?.telefone,
    texto: mensagemAgendamento(
      cliente: cliente?.nome,
      oficina: dadosOficina(oficinas?.firstOrNull).nome,
      veiculo: rotuloVeiculo(porId(veiculos)[agendamento.str('veiculo_id')]),
      inicio: inicioAgendamento(agendamento),
      servico: agendamento.str('servico'),
    ),
  );
  if (!abriu) {
    if (context.mounted) avisar(context, 'Não foi possível abrir o WhatsApp.');
    return;
  }
  await armazem.atualizar('agendamentos', agendamento.str('id'),
      {'lembrete_em': DateTime.now().toUtc().toIso8601String()});
}

TomEtiqueta tomAgendamento(String status) => switch (status) {
      'concluido' => TomEtiqueta.sucesso,
      'cancelado' => TomEtiqueta.erro,
      _ => TomEtiqueta.destaque,
    };
