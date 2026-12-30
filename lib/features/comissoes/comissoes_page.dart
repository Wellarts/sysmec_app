import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../app/tema.dart';
import '../../core/data/armazem.dart';
import '../../core/data/consultas.dart';
import '../../core/data/contas.dart';
import '../../core/data/fotos.dart';
import '../../core/providers.dart';
import '../../core/sync/sync_providers.dart';
import '../../core/ui/campos.dart';
import '../../core/ui/desfazer.dart';
import '../../core/ui/cartao.dart';
import '../../core/ui/conta.dart';
import '../../core/ui/documento_pdf.dart';
import '../../core/ui/selecionar.dart';
import '../../core/util/calculos.dart';
import '../../core/util/erros.dart';
import '../../core/util/formatos.dart';
import '../../core/util/json.dart';
import '../auth/perfil.dart';
import '../vendas/vendas_page.dart';

/// Comissões. Admin aprova e fecha períodos; mecânico e vendedor veem só as próprias.
class ComissoesPage extends ConsumerStatefulWidget {
  const ComissoesPage({super.key, required this.perfil});

  final Perfil perfil;

  @override
  ConsumerState<ComissoesPage> createState() => _ComissoesPageState();
}

class _ComissoesPageState extends ConsumerState<ComissoesPage> {
  String _status = 'pendente';
  final _selecionadas = <String>{};
  bool _ocupado = false;

  bool get _admin => widget.perfil.funcao == Funcao.admin;

  Future<void> _rpc(
      String nome, Map<String, dynamic> params, String sucesso) async {
    setState(() => _ocupado = true);
    try {
      await ref.read(supabaseProvider).rpc(nome, params: params);
      ref.read(syncEngineProvider).sincronizar();
      if (mounted) avisar(context, sucesso);
    } on PostgrestException catch (e) {
      if (mounted) avisar(context, mensagemServidor(e));
    } catch (_) {
      if (mounted) {
        avisar(context, 'Sem conexão: esta ação precisa de internet.');
      }
    } finally {
      if (mounted) setState(() => _ocupado = false);
    }
  }

  Future<void> _aprovar() async {
    final ids = _selecionadas.toList();
    final ok = await confirmar(context,
        titulo: 'Aprovar comissões?',
        mensagem:
            '${ids.length} comissão(ões) ficam aprovadas para pagamento. '
            'Dá para desaprovar enquanto o período não for fechado.',
        confirmacao: 'Aprovar');
    if (!ok) return;
    await _rpc('aprovar_comissoes', {'p_ids': ids},
        '${ids.length} comissão(ões) aprovada(s).');
    if (mounted) setState(_selecionadas.clear);
  }

  Future<void> _desaprovar() async {
    final ids = _selecionadas.toList();
    final feito = await desfazerOperacao(context, ref,
        titulo: 'Desaprovar comissões?',
        mensagem: '${ids.length} comissão(ões) voltam para pendentes.',
        confirmacao: 'Desaprovar',
        rpc: 'desaprovar_comissoes',
        params: {'p_ids': ids},
        sucesso: '${ids.length} comissão(ões) voltaram para pendentes.');
    if (feito && mounted) setState(_selecionadas.clear);
  }

  Future<Json?> _escolherFechamento(String titulo, String seVazio,
      List<Json> todos, String Function(Json) nome) async {
    final fechamentos = [...todos]
      ..sort((a, b) => b.str('periodo_fim').compareTo(a.str('periodo_fim')));
    if (fechamentos.isEmpty) {
      avisar(context, seVazio);
      return null;
    }
    final id = await escolher<String>(context,
        titulo: titulo,
        opcoes: [
          for (final f in fechamentos)
            Opcao<String>(
                f.str('id'),
                '${nome(f)} · ${formatarDataIso(f.strN('periodo_inicio'))} a ${formatarDataIso(f.strN('periodo_fim'))}',
                formatarMoeda(f.inteiro('total_centavos'))),
        ]);
    return fechamentos.where((f) => f.str('id') == id).firstOrNull;
  }

  Future<void> _recibo(List<Json> fechamentos, List<Json> comissoes,
      Json? oficina, String Function(Json) nome, String Function(Json) origem) async {
    final f = await _escolherFechamento('Recibo de qual fechamento?',
        'Não há fechamentos pagos.', fechamentos, nome);
    if (f == null || !mounted) return;
    final recibo = reciboDaComissao(
        fechamento: f,
        comissoes: comissoes,
        oficina: oficina,
        beneficiario: nome(f),
        origem: origem);
    if (!recibo.completo) {
      avisar(context,
          'As comissões deste fechamento ainda não chegaram todas. Sincronize e tente de novo.');
      return;
    }
    Future<Uint8List> pdf() async => gerarPdfRecibo(recibo,
        logo: await carregarLogo(ref, recibo.logoOficina));
    await showDialog<void>(
      context: context,
      builder: (dialogo) => AlertDialog(
        title: const Text('Recibo de comissão'),
        actionsOverflowButtonSpacing: 8,
        content: Text('${recibo.beneficiario}\n'
            '${recibo.inicio} a ${recibo.fim}\n'
            '${recibo.itens.length} ${recibo.itens.length == 1 ? 'item' : 'itens'} · '
            '${formatarMoeda(recibo.totalCentavos)}'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(dialogo),
              child: const Text('Voltar')),
          FilledButton.tonalIcon(
            onPressed: () => imprimirPdf(dialogo, recibo.nomeArquivo, pdf),
            icon: const Icon(Icons.print_outlined),
            label: const Text('Imprimir'),
          ),
          FilledButton.tonalIcon(
            onPressed: () => compartilharPdf(dialogo, recibo.nomeArquivo, pdf),
            icon: const Icon(Icons.picture_as_pdf_outlined),
            label: const Text('PDF'),
          ),
        ],
      ),
    );
  }

  Future<void> _reabrirFechamento(
      List<Json> fechamentos, String Function(Json) nome) async {
    final f = await _escolherFechamento('Reabrir qual fechamento?',
        'Não há fechamentos para reabrir.', fechamentos, nome);
    if (f == null || !mounted) return;
    await desfazerOperacao(context, ref,
        titulo: 'Reabrir o fechamento?',
        mensagem:
            'O pagamento das comissões é cancelado e a saída sai do caixa. '
            'As comissões voltam para aprovadas.',
        confirmacao: 'Reabrir',
        rpc: 'reabrir_fechamento_comissao',
        params: {'p_fech': f.str('id')},
        sucesso: 'Fechamento reaberto.');
  }

  Future<void> _fechar(String? periodo, List<Json> comissoes, List<Json> contas,
      Map<String, Json> mecanicos, Map<String, Json> usuarios) async {
    final prontas = comissoes.where((c) =>
        c.str('status') == 'aprovada' && c.strN('fechamento_id') == null)
        .toList();
    final beneficiarios = <String, String>{};
    for (final c in prontas) {
      final m = c.strN('beneficiario_mecanico_id');
      final u = c.strN('beneficiario_usuario_id');
      if (m != null) {
        beneficiarios['m:$m'] = mecanicos[m]?.str('nome') ?? 'Mecânico';
      }
      if (u != null) {
        beneficiarios['u:$u'] = usuarios[u]?.str('nome') ?? 'Usuário';
      }
    }
    if (beneficiarios.isEmpty) {
      avisar(context, 'Não há comissões aprovadas para fechar.');
      return;
    }
    final r = await showDialog<_ParamsFechamento>(
      context: context,
      builder: (_) =>
          _FecharDialog(
              beneficiarios: beneficiarios,
              contas: contas,
              sugerir: (b) => periodoFechamento(
                  periodo,
                  prontas.where((c) =>
                      'm:${c.strN('beneficiario_mecanico_id')}' == b ||
                      'u:${c.strN('beneficiario_usuario_id')}' == b))),
    );
    if (r == null) return;
    await _rpc(
      'fechar_comissoes',
      {
        'p_mecanico': r.mecanico,
        'p_usuario': r.usuario,
        'p_inicio': dataSql(r.inicio),
        'p_fim': dataSql(r.fim),
        'p_conta': r.conta,
      },
      'Período fechado e pagamento lançado.',
    );
  }

  @override
  Widget build(BuildContext context) {
    final todas = lerTabela(ref, 'comissoes');
    final periodo = parametroValor(
        lerTabela(ref, 'parametros'), 'comissao.periodo_fechamento');
    final mecanicos = porId(lerTabela(ref, 'mecanicos'));
    final usuarios = porId(lerTabela(ref, 'usuarios'));
    final ordens = porId(lerTabela(ref, 'ordens_servico'));
    final vendas = porId(lerTabela(ref, 'vendas'));
    // Lidas aqui, e não no toque do botão: na primeira leitura a tabela ainda
    // está carregando e viria vazia.
    final fechamentos =
        _admin ? lerTabela(ref, 'fechamentos_comissao') : const <Json>[];
    final oficina = lerOficina(ref);
    final contas = _admin
        ? contasAtivas(lerTabela(ref, 'contas_financeiras'))
        : const <Json>[];
    final esquema = Theme.of(context).colorScheme;
    final texto = Theme.of(context).textTheme;

    int soma(String status) => todas
        .where((c) => c.str('status') == status)
        .fold<int>(0, (s, c) => s + c.inteiro('valor_centavos'));

    final lista = todas.where((c) => c.str('status') == _status).toList()
      ..sort((a, b) => b.str('competencia').compareTo(a.str('competencia')));

    String beneficiario(Json c) {
      final m = c.strN('beneficiario_mecanico_id');
      if (m != null) return mecanicos[m]?.str('nome') ?? 'Mecânico';
      return usuarios[c.strN('beneficiario_usuario_id') ?? '']?.str('nome') ??
          'Usuário';
    }

    String origem(Json c) {
      final os = ordens[c.strN('os_id') ?? ''];
      if (os != null) {
        return 'OS ${os.strN('numero') == null ? 'nova' : '#${os.str('numero')}'}';
      }
      final v = vendas[c.strN('venda_id') ?? ''];
      return v == null ? 'Venda' : 'Venda ${identificadorVenda(v)}';
    }

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: double.infinity),
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
              child: Row(
                children: [
                  for (final s in rotulosStatusComissao.keys) ...[
                    Expanded(
                      child: InkWell(
                        borderRadius: BorderRadius.circular(16),
                        onTap: () => setState(() {
                          _status = s;
                          _selecionadas.clear();
                        }),
                        child: Cartao(
                          cor: _status == s ? esquema.primaryContainer : null,
                          padding: const EdgeInsets.all(12),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(rotulosStatusComissao[s]!,
                                  style: texto.bodySmall),
                              const SizedBox(height: 4),
                              FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(formatarMoeda(soma(s)),
                                    style: texto.titleSmall?.copyWith(
                                        fontWeight: FontWeight.w600)),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    if (s != 'paga') const SizedBox(width: 8),
                  ],
                ],
              ),
            ),
            if (_admin)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    if (_status == 'pendente')
                      FilledButton.tonalIcon(
                        onPressed: (_ocupado || _selecionadas.isEmpty)
                            ? null
                            : _aprovar,
                        icon: const Icon(Icons.check),
                        label: Text(
                            'Aprovar selecionadas (${_selecionadas.length})'),
                      ),
                    if (_status == 'aprovada') ...[
                      FilledButton.tonalIcon(
                        onPressed: _ocupado
                            ? null
                            : () => _fechar(
                                periodo, todas, contas, mecanicos, usuarios),
                        icon: const Icon(Icons.lock_clock_outlined),
                        label: const Text('Fechar período e pagar'),
                      ),
                      OutlinedButton.icon(
                        onPressed: (_ocupado || _selecionadas.isEmpty)
                            ? null
                            : _desaprovar,
                        icon: const Icon(Icons.undo),
                        label: Text(
                            'Desaprovar selecionadas (${_selecionadas.length})'),
                      ),
                    ],
                    if (_status == 'paga') ...[
                      FilledButton.tonalIcon(
                        onPressed: _ocupado
                            ? null
                            : () => _recibo(fechamentos, todas, oficina,
                                beneficiario, origem),
                        icon: const Icon(Icons.receipt_long_outlined),
                        label: const Text('Recibo'),
                      ),
                      OutlinedButton.icon(
                        onPressed: _ocupado
                            ? null
                            : () =>
                                _reabrirFechamento(fechamentos, beneficiario),
                        icon: const Icon(Icons.undo),
                        label: const Text('Reabrir um fechamento'),
                      ),
                    ],
                  ],
                ),
              ),
            Expanded(
              child: lista.isEmpty
                  ? const EstadoVazio(
                      mensagem: 'Nenhuma comissão', icone: Icons.percent)
                  : ListView.separated(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
                      itemCount: lista.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 8),
                      itemBuilder: (_, i) {
                        final c = lista[i];
                        final id = c.str('id');
                        final valor = c.inteiro('valor_centavos');
                        final selecionavel = _admin &&
                            (c.str('status') == 'pendente' ||
                                (c.str('status') == 'aprovada' &&
                                    c.strN('fechamento_id') == null));
                        return Cartao(
                          padding: const EdgeInsets.all(12),
                          onTap: selecionavel
                              ? () => setState(() {
                                    if (!_selecionadas.add(id)) {
                                      _selecionadas.remove(id);
                                    }
                                  })
                              : null,
                          child: Row(
                            children: [
                              if (selecionavel)
                                Checkbox(
                                  value: _selecionadas.contains(id),
                                  onChanged: (v) => setState(() {
                                    if (v == true) {
                                      _selecionadas.add(id);
                                    } else {
                                      _selecionadas.remove(id);
                                    }
                                  }),
                                ),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(beneficiario(c),
                                        style: texto.titleSmall),
                                    Text(
                                      '${origem(c)} · ${formatarDataIso(c.strN('competencia'))}'
                                      '${c.str('tipo_registro') == 'estorno' ? ' · estorno' : ''}',
                                      style: texto.bodySmall?.copyWith(
                                          color: esquema.onSurfaceVariant),
                                    ),
                                  ],
                                ),
                              ),
                              Text(formatarMoeda(valor),
                                  style: texto.titleSmall?.copyWith(
                                      color: valor < 0 ? esquema.error : null)),
                            ],
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ParamsFechamento {
  const _ParamsFechamento(
      this.mecanico, this.usuario, this.inicio, this.fim, this.conta);

  final String? mecanico;
  final String? usuario;
  final DateTime inicio;
  final DateTime fim;
  final String? conta;
}

class _FecharDialog extends StatefulWidget {
  const _FecharDialog(
      {required this.beneficiarios,
      required this.contas,
      required this.sugerir});

  final Map<String, String> beneficiarios;
  final List<Json> contas;

  /// Período sugerido para o beneficiário escolhido.
  final ({DateTime inicio, DateTime fim}) Function(String beneficiario) sugerir;

  @override
  State<_FecharDialog> createState() => _FecharDialogState();
}

class _FecharDialogState extends State<_FecharDialog> {
  // Com um só beneficiário, ele já vem escolhido.
  late String? _beneficiario = widget.beneficiarios.length == 1
      ? widget.beneficiarios.keys.first
      : null;
  late String? _conta = contaPadrao(widget.contas);
  late DateTime _inicio;
  late DateTime _fim;

  @override
  void initState() {
    super.initState();
    _sugerir();
  }

  void _sugerir() {
    final p = widget.sugerir(_beneficiario ?? '');
    _inicio = p.inicio;
    _fim = p.fim;
  }

  Future<void> _data(bool inicio) async {
    final hoje = DateTime.now();
    final d = await showDatePicker(
      context: context,
      initialDate: inicio ? _inicio : _fim,
      firstDate: DateTime(hoje.year - 2),
      lastDate: DateTime(hoje.year + 1),
    );
    if (d == null) return;
    setState(() => inicio ? _inicio = d : _fim = d);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Fechar período'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CampoEscolha<String>(
              rotulo: 'Beneficiário',
              icone: Icons.person_outline,
              opcoes: [
                for (final e in widget.beneficiarios.entries)
                  Opcao(e.key, e.value)
              ],
              valor: _beneficiario,
              aoEscolher: (v) => setState(() {
                _beneficiario = v;
                _sugerir();
              }),
            ),
            InkWell(
              onTap: () => _data(true),
              child: InputDecorator(
                decoration: decoracaoCampo(context, 'De', icone: Icons.event),
                child: Text(formatarData(_inicio)),
              ),
            ),
            const SizedBox(height: 12),
            InkWell(
              onTap: () => _data(false),
              child: InputDecorator(
                decoration: decoracaoCampo(context, 'Até', icone: Icons.event),
                child: Text(formatarData(_fim)),
              ),
            ),
            const SizedBox(height: 12),
            CampoConta(
              contas: widget.contas,
              valor: _conta,
              rotulo: 'Sai de qual conta?',
              aoEscolher: (v) => setState(() => _conta = v),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancelar')),
        FilledButton(
          onPressed: _beneficiario == null
              ? null
              : () {
                  final eMecanico = _beneficiario!.startsWith('m:');
                  final id = _beneficiario!.substring(2);
                  Navigator.pop(
                    context,
                    _ParamsFechamento(eMecanico ? id : null,
                        eMecanico ? null : id, _inicio, _fim, _conta),
                  );
                },
          child: const Text('Fechar e pagar'),
        ),
      ],
    );
  }
}
