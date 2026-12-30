// Regras do agendamento de serviços (sem dependência de Flutter).

import 'formatos.dart';
import 'json.dart';

const rotulosStatusAgendamento = {
  'agendado': 'Agendado',
  'concluido': 'Concluído',
  'cancelado': 'Cancelado',
};

/// Durações oferecidas no formulário, em minutos.
const duracoesAgendamento = [30, 60, 90, 120, 180, 240, 480];

/// "30 min", "1 h" ou "1 h 30 min".
String rotuloDuracao(int minutos) {
  final h = minutos ~/ 60;
  final m = minutos % 60;
  return [if (h > 0) '$h h', if (m > 0 || h == 0) '$m min'].join(' ');
}

DateTime inicioAgendamento(Json a) =>
    (a.data('inicio') ?? DateTime.fromMillisecondsSinceEpoch(0)).toLocal();

DateTime fimAgendamento(Json a) =>
    inicioAgendamento(a).add(Duration(minutes: a.inteiro('duracao_minutos')));

String formatarHora(DateTime d) => formatarDataHora(d).split(' ').last;

const _diasDaSemana = [
  'segunda', 'terça', 'quarta', 'quinta', 'sexta', 'sábado', 'domingo' //
];

/// "Hoje, 05/01/2027", "Amanhã, ..." ou "terça, 05/01/2027".
String rotuloDia(DateTime dia, DateTime agora) {
  final nome = mesmoDia(dia, agora)
      ? 'Hoje'
      : mesmoDia(dia, diaSeguinte(agora))
          ? 'Amanhã'
          : _diasDaSemana[dia.weekday - 1];
  return '$nome, ${formatarData(dia)}';
}

bool mesmoDia(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;

/// Pelo calendário, e não somando 24 horas.
DateTime diaSeguinte(DateTime d) => DateTime(d.year, d.month, d.day + 1);

/// Agendamentos de [dia], por horário.
List<Json> agendamentosDoDia(List<Json> todos, DateTime dia) =>
    todos.where((a) => mesmoDia(inicioAgendamento(a), dia)).toList()
      ..sort((a, b) => inicioAgendamento(a).compareTo(inicioAgendamento(b)));

bool _agendado(Json a) => a.str('status') == 'agendado';

/// Agendamentos ainda de pé em [dia].
List<Json> agendadosPara(List<Json> todos, DateTime dia) =>
    agendamentosDoDia(todos, dia).where(_agendado).toList();

/// Clientes de amanhã que ainda não foram lembrados.
List<Json> lembretesPendentes(List<Json> todos, DateTime agora) =>
    agendadosPara(todos, diaSeguinte(agora))
        .where((a) => a.strN('lembrete_em') == null)
        .toList();

/// Outros serviços do mesmo mecânico que se cruzam com este horário. Sem
/// mecânico escolhido não há conflito.
List<Json> conflitosDeHorario(
  List<Json> todos, {
  required String? mecanicoId,
  required DateTime inicio,
  required int duracao,
  String? exceto,
}) {
  if (mecanicoId == null) return const [];
  final fim = inicio.add(Duration(minutes: duracao));
  return todos
      .where((a) =>
          _agendado(a) &&
          a.str('id') != exceto &&
          a.strN('mecanico_id') == mecanicoId &&
          inicioAgendamento(a).isBefore(fim) &&
          fimAgendamento(a).isAfter(inicio))
      .toList()
    ..sort((a, b) => inicioAgendamento(a).compareTo(inicioAgendamento(b)));
}

Json conclusaoAgendamento(DateTime agora, {String? osId}) => {
      'status': 'concluido',
      'concluido_em': agora.toUtc().toIso8601String(),
      if (osId != null) 'os_id': osId,
    };

Json cancelamentoAgendamento(DateTime agora, String motivo) => {
      'status': 'cancelado',
      'cancelado_em': agora.toUtc().toIso8601String(),
      if (vazioParaNulo(motivo) case final m?) 'motivo_cancelamento': m,
    };

/// A OS que nasce deste agendamento. A observação é da oficina e não vai: o
/// defeito relatado sai no PDF do cliente.
Json osDoAgendamento(Json a, DateTime agora) => {
      'oficina_id': a['oficina_id'],
      'cliente_id': a['cliente_id'],
      'veiculo_id': a['veiculo_id'],
      'mecanico_responsavel_id': a['mecanico_id'],
      'status': 'orcamento',
      'created_at': agora.toUtc().toIso8601String(),
      'defeito_relatado': a['servico'],
    };

String mensagemAgendamento({
  required String? cliente,
  required String oficina,
  required String veiculo,
  required DateTime inicio,
  required String servico,
}) {
  final nome = (cliente ?? '').trim().split(' ').first;
  return 'Olá${nome.isEmpty ? '' : ', $nome'}! Aqui é da $oficina. '
      'Lembrando do seu horário em ${formatarData(inicio)} às '
      '${formatarHora(inicio)}, para o veículo $veiculo.\n'
      'Serviço: $servico.\n'
      'Podemos confirmar? Se precisar remarcar, é só avisar.';
}
