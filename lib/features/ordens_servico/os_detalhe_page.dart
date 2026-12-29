import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/tema.dart';
import '../../core/data/armazem.dart';
import '../../core/data/consultas.dart';
import '../../core/data/contas.dart';
import '../../core/ui/campos.dart';
import '../../core/ui/conta.dart';
import '../../core/ui/desfazer.dart';
import '../../core/ui/cartao.dart';
import '../../core/ui/documento_pdf.dart';
import '../../core/ui/selecionar.dart';
import '../../core/util/calculos.dart';
import '../../core/util/checklist.dart';
import '../../core/util/formatos.dart';
import '../../core/util/json.dart';
import '../auth/perfil.dart';
import '../../core/ui/seletor.dart';
import 'checklist_page.dart';
import 'os_page.dart';

String _rotuloAcao(String atual, String novo) => switch (novo) {
      'aprovada' => 'Aprovar orçamento',
      'em_andamento' => atual == 'aprovada' || atual == 'orcamento'
          ? 'Iniciar serviço'
          : 'Retomar serviço',
      'aguardando_peca' => 'Aguardando peça',
      'concluida' => 'Concluir OS',
      'entregue' => 'Entregar veículo',
      'cancelada' => 'Cancelar OS',
      _ => novo,
    };

class OsDetalhePage extends ConsumerWidget {
  const OsDetalhePage({super.key, required this.perfil, required this.osId});

  final Perfil perfil;
  final String osId;

  bool get _balcao => perfil.funcao != Funcao.mecanico;

  Future<void> _mudarStatus(
      BuildContext context, WidgetRef ref, String atual, String novo,
      {DateTime? validade, String? checklistPendente, String? falta}) async {
    if (falta != null) return avisar(context, falta);
    if (checklistPendente != null) {
      avisar(
          context,
          'Responda todos os itens do checklist de '
          '${etapasChecklist[checklistPendente]!.toLowerCase()} antes de '
          '${checklistPendente == 'entrada' ? 'iniciar o serviço' : 'concluir a OS'}.');
      return abrirChecklist(context, perfil, osId, checklistPendente);
    }
    final avisoVencido = validade != null && orcamentoVencido(validade)
        ? 'Atenção: este orçamento venceu em ${formatarData(validade)}. '
        : '';
    final (titulo, mensagem, botao) = switch (novo) {
      'aprovada' => (
          'Aprovar o orçamento?',
          '${avisoVencido}As peças da OS ficam reservadas no estoque.',
          'Aprovar'
        ),
      'em_andamento' => (
          'Iniciar o serviço?',
          atual == 'orcamento'
              ? '${avisoVencido}O serviço começa sem a aprovação do orçamento, '
                  'e as peças da OS ficam reservadas no estoque.'
              : 'A OS passa para em andamento.',
          'Iniciar'
        ),
      'aguardando_peca' => (
          'Aguardar peça?',
          'A OS fica parada até a peça chegar.',
          'Confirmar'
        ),
      'concluida' => (
          'Concluir a OS?',
          'As peças são baixadas do estoque. O administrador pode desfazer depois.',
          'Concluir'
        ),
      'entregue' => (
          'Registrar a entrega?',
          'A OS é marcada como entregue ao cliente.',
          'Entregar'
        ),
      'cancelada' => (
          'Cancelar a OS?',
          'A reserva de peças é liberada (ou as peças voltam ao estoque, se já concluída). '
              'O administrador pode reabrir a OS depois.',
          'Cancelar OS'
        ),
      _ => (
          'Alterar a situação?',
          'A OS muda para "${rotulosStatusOs[novo] ?? novo}".',
          'Confirmar'
        ),
    };
    final ok = await confirmar(context,
        titulo: titulo, mensagem: mensagem, confirmacao: botao);
    if (!ok) return;
    await ref.read(armazemProvider).atualizar(
        'ordens_servico', osId, mudancaDeSituacaoOs(novo, DateTime.now()));
    if (context.mounted) avisar(context, 'OS atualizada.');
  }

  Future<void> _abrirItem(BuildContext context, WidgetRef ref,
      {Json? item, String? mecanicoPadrao}) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => ItemOsSheet(
          perfil: perfil,
          osId: osId,
          item: item,
          mecanicoPadraoId: mecanicoPadrao),
    );
  }

  Future<void> _desconto(BuildContext context, WidgetRef ref, Json os,
      List<Json> itens, List<Json> parametros) async {
    final controlador = TextEditingController(
      text: os.inteiro('desconto_centavos') == 0
          ? ''
          : formatarMoeda(os.inteiro('desconto_centavos'))
              .replaceFirst('R\$ ', ''),
    );
    final valor = await showDialog<int>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Desconto da OS'),
        content: TextField(
          controller: controlador,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: decoracaoCampo(ctx, 'Valor do desconto',
              icone: Icons.attach_money),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancelar')),
          FilledButton(
            onPressed: () =>
                Navigator.pop(ctx, lerMoeda(controlador.text) ?? 0),
            child: const Text('Aplicar'),
          ),
        ],
      ),
    );
    if (valor == null) return;
    // O limite vale para a soma do desconto geral com o dos itens.
    final totais = totaisOs(os, itens);
    final descontoItens = itens
        .where((i) => i['deleted_at'] == null)
        .fold<int>(0, (soma, i) => soma + i.inteiro('desconto_centavos'));
    final aviso = avisoDesconto(parametros, 'os.desconto_maximo_percentual',
        admin: perfil.funcao == Funcao.admin,
        bruto: totais.servicos + totais.pecas + descontoItens,
        desconto: valor == 0 ? 0 : valor + descontoItens);
    if (aviso != null) {
      if (context.mounted) avisar(context, aviso);
      return;
    }
    await ref
        .read(armazemProvider)
        .atualizar('ordens_servico', osId, {'desconto_centavos': valor});
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final os = lerTabela(ref, 'ordens_servico')
        .where((o) => o.str('id') == osId)
        .firstOrNull;
    if (os == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Ordem de serviço')),
        body: const EstadoVazio(
            mensagem:
                'Ordem de serviço não encontrada (aguarde a sincronização).'),
      );
    }

    final agora = DateTime.now();
    final itens = lerTabela(ref, 'os_itens')
        .where((i) => i.str('os_id') == osId && i['deleted_at'] == null)
        .toList()
      ..sort((a, b) => (a.data('created_at') ?? agora)
          .compareTo(b.data('created_at') ?? agora));
    final recebimentos = lerTabela(ref, 'recebimentos')
        .where((r) => r.str('os_id') == osId && r['deleted_at'] == null)
        .toList();
    final cliente = lerClientes(ref)[os.str('cliente_id')];
    final veiculo = porId(lerTabela(ref, 'veiculos'))[os.str('veiculo_id')];
    final mecanicos = porId(lerTabela(ref, 'mecanicos'));
    final esquema = Theme.of(context).colorScheme;
    final texto = Theme.of(context).textTheme;

    final status = os.str('status');
    final totais = totaisOs(os, itens);
    final recebido = recebimentos
        .where((r) => r.str('status') == 'recebido')
        .fold<int>(0, (soma, r) => soma + r.inteiro('valor_centavos'));
    final saldo = totais.total - recebido;

    final parametros = lerTabela(ref, 'parametros');
    final proximos = proximosStatusOs(status, perfil.funcao.name,
        exigirAprovacao: exigeAprovacao(parametros));
    final validade = validadeOrcamento(os, parametros);
    final checklist = lerTabela(ref, 'os_checklist');
    final tipoVeiculo = veiculo?.strN('tipo');
    final exigeEntrada =
        parametroLigado(parametros, 'os.exigir_checklist_entrada');
    final exigeSaida = parametroLigado(parametros, 'os.exigir_checklist_saida');
    String? pendente(String nova) => checklistPendente(
          atual: status,
          nova: nova,
          exigeEntrada: exigeEntrada,
          exigeSaida: exigeSaida,
          faltamEntrada:
              faltamNoChecklist(checklist, osId, tipoVeiculo, 'entrada'),
          faltamSaida: faltamNoChecklist(checklist, osId, tipoVeiculo, 'saida'),
        );
    final vencido = validade != null && orcamentoVencido(validade);

    final documento = documentoDaOs(
      os: os,
      itens: itens,
      recebimentos: recebimentos,
      oficina: lerOficina(ref),
      cliente: cliente?.nome,
      veiculo: veiculo == null ? null : rotuloVeiculo(veiculo),
      validade: validade,
    );

    return Scaffold(
      appBar: AppBar(title: Text('OS ${numeroOs(os)}')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: double.infinity),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
            children: [
              Cartao(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                            child: Text(cliente?.nome ?? '-',
                                style: texto.titleLarge)),
                        Etiqueta(rotulosStatusOs[status] ?? status,
                            tom: tomStatusOs(status)),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(rotuloVeiculo(veiculo)),
                    if (os.strN('mecanico_responsavel_id') != null)
                      Text(
                          'Responsável: ${mecanicos[os.str('mecanico_responsavel_id')]?.str('nome') ?? '-'}',
                          style: texto.bodySmall
                              ?.copyWith(color: esquema.onSurfaceVariant)),
                    if (os.strN('medidor_entrada') != null)
                      Text(
                          'Entrada: ${formatarQuantidade(os.decimal('medidor_entrada'))} ${veiculo?.str('unidade_medidor', 'km') ?? 'km'}',
                          style: texto.bodySmall
                              ?.copyWith(color: esquema.onSurfaceVariant)),
                    if (validade != null)
                      Text(
                          vencido
                              ? 'Orçamento vencido em ${formatarData(validade)}'
                              : 'Orçamento válido até ${formatarData(validade)}',
                          style: texto.bodySmall?.copyWith(
                              color: vencido
                                  ? esquema.error
                                  : esquema.onSurfaceVariant)),
                    if (os.strN('defeito_relatado') != null) ...[
                      const SizedBox(height: 8),
                      Text(os.str('defeito_relatado')),
                    ],
                  ],
                ),
              ),
              if (proximos.isNotEmpty) ...[
                const TituloSecao('Andamento'),
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final p in proximos)
                      p == 'cancelada'
                          ? OutlinedButton(
                              onPressed: () => _mudarStatus(
                                  context, ref, status, p,
                                  validade: validade),
                              child: Text(_rotuloAcao(status, p)),
                            )
                          : FilledButton.tonal(
                              onPressed: () => _mudarStatus(
                                  context, ref, status, p,
                                  validade: validade,
                                  checklistPendente: pendente(p),
                                  falta: p == 'aprovada'
                                      ? faltaParaAprovar(os, itens)
                                      : null),
                              child: Text(_rotuloAcao(status, p)),
                            ),
                  ],
                ),
              ],
              if (perfil.funcao == Funcao.admin &&
                  const ['entregue', 'concluida', 'cancelada']
                      .contains(status)) ...[
                const TituloSecao('Desfazer'),
                Align(
                  alignment: Alignment.centerLeft,
                  child: OutlinedButton.icon(
                    icon: const Icon(Icons.undo),
                    label: Text(switch (status) {
                      'entregue' => 'Desfazer entrega',
                      'concluida' => 'Desfazer conclusão',
                      _ => 'Reabrir OS',
                    }),
                    onPressed: () => desfazerOperacao(context, ref,
                        titulo: switch (status) {
                          'entregue' => 'Desfazer a entrega?',
                          'concluida' => 'Desfazer a conclusão?',
                          _ => 'Reabrir a OS?',
                        },
                        mensagem: switch (status) {
                          'entregue' => 'A OS volta para concluída.',
                          'concluida' =>
                            'A OS volta para em andamento, as peças voltam ao estoque e as comissões geradas ao concluir são revertidas.',
                          _ =>
                            'A OS cancelada volta ao estado anterior ao cancelamento.',
                        },
                        rpc: 'reabrir_os',
                        params: {'p_os': osId},
                        sucesso: 'OS reaberta.'),
                  ),
                ),
              ],
              const TituloSecao('Checklist'),
              for (final etapa in etapasChecklist.keys)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: CartaoChecklist(
                    perfil: perfil,
                    os: os,
                    tipoVeiculo: tipoVeiculo,
                    etapa: etapa,
                    exigido: etapa == 'entrada' ? exigeEntrada : exigeSaida,
                  ),
                ),
              TituloSecao(
                'Itens',
                acao: osEditavel(status)
                    ? TextButton.icon(
                        onPressed: () => _abrirItem(context, ref,
                            mecanicoPadrao: os.strN('mecanico_responsavel_id')),
                        icon: const Icon(Icons.add),
                        label: const Text('Adicionar'),
                      )
                    : null,
              ),
              if (itens.isEmpty)
                const Padding(
                    padding: EdgeInsets.all(8),
                    child: Text('Nenhum item lançado ainda.'))
              else
                for (final i in itens)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Cartao(
                      padding: const EdgeInsets.all(12),
                      onTap: osEditavel(status)
                          ? () => _abrirItem(context, ref,
                              item: i,
                              mecanicoPadrao:
                                  os.strN('mecanico_responsavel_id'))
                          : null,
                      child: Row(
                        children: [
                          Icon(i.str('tipo') == 'peca'
                              ? Icons.inventory_2_outlined
                              : Icons.build_outlined),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(i.str('descricao'),
                                    style: texto.titleSmall),
                                Text(
                                  '${formatarQuantidade(i.decimal('quantidade'))} x ${formatarMoeda(i.inteiro('valor_unitario_centavos'))}'
                                  '${i.inteiro('desconto_centavos') > 0 ? ' (desc. ${formatarMoeda(i.inteiro('desconto_centavos'))})' : ''}'
                                  '${i.strN('mecanico_id') == null ? '' : ' · ${mecanicos[i.str('mecanico_id')]?.str('nome') ?? ''}'}',
                                  style: texto.bodySmall?.copyWith(
                                      color: esquema.onSurfaceVariant),
                                ),
                                if (i.flag('aguardando_peca'))
                                  const Padding(
                                    padding: EdgeInsets.only(top: 4),
                                    child: Etiqueta('Sem estoque disponível',
                                        tom: TomEtiqueta.alerta),
                                  ),
                              ],
                            ),
                          ),
                          Text(formatarMoeda(valorItem(i)),
                              style: texto.titleSmall),
                        ],
                      ),
                    ),
                  ),
              const TituloSecao('Totais'),
              Cartao(
                child: Column(
                  children: [
                    _Linha('Serviços', formatarMoeda(totais.servicos)),
                    _Linha('Peças', formatarMoeda(totais.pecas)),
                    if (totais.desconto > 0)
                      _Linha('Desconto', '- ${formatarMoeda(totais.desconto)}'),
                    const Divider(),
                    _Linha('Total', formatarMoeda(totais.total), forte: true),
                    if (_balcao) ...[
                      _Linha('Recebido', formatarMoeda(recebido)),
                      _Linha('Saldo', formatarMoeda(saldo < 0 ? 0 : saldo),
                          forte: saldo > 0),
                    ],
                    if (_balcao && osEditavel(status))
                      Align(
                        alignment: Alignment.centerRight,
                        child: TextButton.icon(
                          onPressed: () =>
                              _desconto(context, ref, os, itens, parametros),
                          icon: const Icon(Icons.discount_outlined),
                          label: const Text('Desconto'),
                        ),
                      ),
                  ],
                ),
              ),
              const TituloSecao('Laudo'),
              // O rótulo do campo sobe para a borda; sem a folga, cola no título.
              const SizedBox(height: 8),
              _LaudoEditor(
                  osId: osId,
                  inicial: os.str('laudo'),
                  editavel: !osEncerrada(status)),
              if (_balcao) ...[
                TituloSecao(
                  'Recebimentos',
                  acao: status != 'cancelada'
                      ? TextButton.icon(
                          onPressed: () => showModalBottomSheet<void>(
                            context: context,
                            isScrollControlled: true,
                            showDragHandle: true,
                            builder: (_) => RecebimentoOsSheet(
                              perfil: perfil,
                              osId: osId,
                              sugestaoCentavos: saldo > 0 ? saldo : 0,
                            ),
                          ),
                          icon: const Icon(Icons.add),
                          label: const Text('Registrar'),
                        )
                      : null,
                ),
                if (recebimentos.isEmpty)
                  const Padding(
                      padding: EdgeInsets.all(8),
                      child: Text('Nenhum recebimento.'))
                else
                  for (final r in recebimentos)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.payments_outlined),
                      title: Text(
                          '${rotulosForma[r.str('forma')] ?? r.str('forma')} · ${formatarMoeda(r.inteiro('valor_centavos'))}'),
                      subtitle: Text(formatarDataIso(
                          r.strN('data_recebimento') ??
                              r.strN('data_prevista'))),
                      trailing: Etiqueta(
                        rotulosStatusRecebimento[r.str('status')] ??
                            r.str('status'),
                        tom: r.str('status') == 'recebido'
                            ? TomEtiqueta.sucesso
                            : (r.str('status') == 'estornado'
                                ? TomEtiqueta.erro
                                : TomEtiqueta.alerta),
                      ),
                    ),
              ],
              if (_balcao) ...[
                const TituloSecao('Enviar ao cliente'),
                BotoesDocumento(
                    documento: documento,
                    telefoneCliente: cliente?.whatsapp ?? cliente?.telefone),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _Linha extends StatelessWidget {
  const _Linha(this.rotulo, this.valor, {this.forte = false});

  final String rotulo;
  final String valor;
  final bool forte;

  @override
  Widget build(BuildContext context) {
    final estilo = forte
        ? Theme.of(context)
            .textTheme
            .titleMedium
            ?.copyWith(fontWeight: FontWeight.w700)
        : Theme.of(context).textTheme.bodyMedium;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [Text(rotulo, style: estilo), Text(valor, style: estilo)],
      ),
    );
  }
}

class _LaudoEditor extends ConsumerStatefulWidget {
  const _LaudoEditor(
      {required this.osId, required this.inicial, required this.editavel});

  final String osId;
  final String inicial;
  final bool editavel;

  @override
  ConsumerState<_LaudoEditor> createState() => _LaudoEditorState();
}

class _LaudoEditorState extends ConsumerState<_LaudoEditor> {
  late final TextEditingController _controlador =
      TextEditingController(text: widget.inicial);

  /// O laudo pode chegar de outro aparelho com a OS aberta. Sem isto, salvar
  /// aqui apagaria o texto novo. O que está sendo digitado não é trocado.
  @override
  void didUpdateWidget(_LaudoEditor anterior) {
    super.didUpdateWidget(anterior);
    if (widget.inicial != anterior.inicial &&
        _controlador.text == anterior.inicial) {
      _controlador.text = widget.inicial;
    }
  }

  @override
  void dispose() {
    _controlador.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        CampoTexto(
          controlador: _controlador,
          rotulo: 'Laudo do mecânico',
          linhas: 4,
          habilitado: widget.editavel,
        ),
        if (widget.editavel)
          FilledButton.tonalIcon(
            onPressed: () async {
              await ref.read(armazemProvider).atualizar('ordens_servico',
                  widget.osId, {'laudo': vazioParaNulo(_controlador.text)});
              if (context.mounted) avisar(context, 'Laudo salvo');
            },
            icon: const Icon(Icons.save_outlined),
            label: const Text('Salvar laudo'),
          ),
      ],
    );
  }
}

/// Adiciona ou edita um item (serviço ou peça) da OS.
class ItemOsSheet extends ConsumerStatefulWidget {
  const ItemOsSheet(
      {super.key,
      required this.perfil,
      required this.osId,
      this.item,
      this.mecanicoPadraoId});

  final Perfil perfil;
  final String osId;
  final Json? item;
  final String? mecanicoPadraoId;

  @override
  ConsumerState<ItemOsSheet> createState() => _ItemOsSheetState();
}

class _ItemOsSheetState extends ConsumerState<ItemOsSheet> {
  final _chave = GlobalKey<FormState>();
  final _descricao = TextEditingController();
  final _quantidade = TextEditingController(text: '1');
  final _valor = TextEditingController();
  final _desconto = TextEditingController();
  String _tipo = 'servico';
  String? _pecaId;
  String? _mecanicoId;
  Json _aoAbrir = const {};

  bool get _novo => widget.item == null;
  bool get _mostraDesconto => widget.perfil.funcao != Funcao.mecanico;

  @override
  void initState() {
    super.initState();
    final i = widget.item;
    if (i != null) {
      _tipo = i.str('tipo', 'servico');
      _pecaId = i.strN('peca_id');
      _mecanicoId = i.strN('mecanico_id');
      _descricao.text = i.str('descricao');
      _quantidade.text = formatarQuantidade(i.decimal('quantidade'));
      _valor.text = formatarMoeda(i.inteiro('valor_unitario_centavos'))
          .replaceFirst('R\$ ', '');
      final d = i.inteiro('desconto_centavos');
      _desconto.text = d == 0 ? '' : formatarMoeda(d).replaceFirst('R\$ ', '');
      _aoAbrir = _dados();
    } else {
      _mecanicoId = widget.mecanicoPadraoId;
    }
  }

  @override
  void dispose() {
    for (final c in [_descricao, _quantidade, _valor, _desconto]) {
      c.dispose();
    }
    super.dispose();
  }

  /// O que será gravado, conforme está na tela.
  Json _dados() => {
        'tipo': _tipo,
        'descricao': _descricao.text.trim(),
        'peca_id': _tipo == 'peca' ? _pecaId : null,
        'mecanico_id': _mecanicoId,
        'quantidade': lerQuantidade(_quantidade.text) ?? 1,
        'valor_unitario_centavos': lerMoeda(_valor.text) ?? 0,
        'desconto_centavos':
            _mostraDesconto ? (lerMoeda(_desconto.text) ?? 0) : 0,
      };

  Future<void> _salvar() async {
    if (!_chave.currentState!.validate()) return;
    final armazem = ref.read(armazemProvider);
    final dados = _dados();
    if (_novo) {
      await armazem.inserir('os_itens', {
        'oficina_id': widget.perfil.oficinaId,
        'os_id': widget.osId,
        ...dados,
      });
    } else {
      await armazem.atualizar(
          'os_itens', widget.item!.str('id'), camposAlterados(_aoAbrir, dados));
    }
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _remover() async {
    await ref.read(armazemProvider).excluir('os_itens', widget.item!.str('id'));
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final pecas =
        lerTabela(ref, 'pecas').where((p) => p.flag('ativo')).toList();
    final mecanicos =
        lerTabela(ref, 'mecanicos').where((m) => m.flag('ativo')).toList();

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
        child: Form(
          autovalidateMode: AutovalidateMode.onUserInteractionIfError,
          key: _chave,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(_novo ? 'Novo item' : 'Editar item',
                  style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 12),
              if (_novo)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: SegmentedButton<String>(
                    segments: const [
                      ButtonSegment(
                          value: 'servico',
                          label: RotuloSeletor('Serviço'),
                          icon: Icon(Icons.build_outlined)),
                      ButtonSegment(
                          value: 'peca',
                          label: RotuloSeletor('Peça'),
                          icon: Icon(Icons.inventory_2_outlined)),
                    ],
                    selected: {_tipo},
                    onSelectionChanged: (s) => setState(() => _tipo = s.first),
                  ),
                ),
              if (_tipo == 'peca')
                CampoEscolha<String>(
                  rotulo: 'Peça do estoque',
                  icone: Icons.inventory_2_outlined,
                  opcoes: [
                    for (final p in pecas)
                      Opcao<String>(
                        p.str('id'),
                        p.str('nome'),
                        '${formatarMoeda(p.inteiro('preco_venda_centavos'))} · disp. ${formatarQuantidade(p.decimal('estoque_atual') - p.decimal('estoque_reservado'))}',
                        p.strN('codigo_barras'),
                      ),
                  ],
                  valor: _pecaId,
                  aoEscolher: (id) => setState(() {
                    _pecaId = id;
                    final p = pecas.firstWhere((p) => p.str('id') == id);
                    _descricao.text = p.str('nome');
                    _valor.text =
                        formatarMoeda(p.inteiro('preco_venda_centavos'))
                            .replaceFirst('R\$ ', '');
                  }),
                ),
              CampoTexto(
                  controlador: _descricao,
                  rotulo: 'Descrição',
                  obrigatorio: true),
              CampoQuantidade(controlador: _quantidade, rotulo: 'Quantidade'),
              CampoMoeda(
                  controlador: _valor,
                  rotulo: 'Valor unitário',
                  obrigatorio: true),
              if (_mostraDesconto)
                CampoMoeda(controlador: _desconto, rotulo: 'Desconto no item'),
              CampoEscolha<String>(
                rotulo: 'Mecânico do item',
                icone: Icons.badge_outlined,
                opcoes: [
                  for (final m in mecanicos)
                    Opcao<String>(m.str('id'), m.str('nome'))
                ],
                valor: _mecanicoId,
                aoEscolher: (v) => setState(() => _mecanicoId = v),
                aoLimpar: () => setState(() => _mecanicoId = null),
              ),
              FilledButton(
                  onPressed: _salvar, child: const Text('Salvar item')),
              if (!_novo)
                TextButton.icon(
                  onPressed: _remover,
                  icon: const Icon(Icons.delete_outline),
                  label: const Text('Remover item'),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Registra um recebimento da OS (já recebido ou a receber).
class RecebimentoOsSheet extends ConsumerStatefulWidget {
  const RecebimentoOsSheet(
      {super.key,
      required this.perfil,
      required this.osId,
      required this.sugestaoCentavos});

  final Perfil perfil;
  final String osId;
  final int sugestaoCentavos;

  @override
  ConsumerState<RecebimentoOsSheet> createState() => _RecebimentoOsSheetState();
}

class _RecebimentoOsSheetState extends ConsumerState<RecebimentoOsSheet> {
  final _chave = GlobalKey<FormState>();
  late final TextEditingController _valor = TextEditingController(
    text: widget.sugestaoCentavos > 0
        ? formatarMoeda(widget.sugestaoCentavos).replaceFirst('R\$ ', '')
        : '',
  );
  final _taxa = TextEditingController();
  final _parcelas = TextEditingController(text: '1');
  String? _escolhida;
  String? _contaId;
  bool _jaRecebido = true;

  @override
  void dispose() {
    for (final c in [_valor, _taxa, _parcelas]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _salvar(String forma, Json? conta) async {
    if (!_chave.currentState!.validate()) return;
    final valor = lerMoeda(_valor.text) ?? 0;
    if (valor <= 0) {
      avisar(context, 'Informe um valor maior que zero.');
      return;
    }
    final recebido = _jaRecebido && forma != 'fiado';
    final confirmou = await confirmar(context,
        titulo: 'Registrar o recebimento?',
        mensagem: '${formatarMoeda(valor)} em ${rotulosForma[forma]}'
            '${recebido ? ', entra hoje em ${conta?.str('nome') ?? 'Caixa'}' : ', fica pendente'}. '
            'O administrador pode estornar depois.',
        confirmacao: 'Registrar');
    if (!confirmou) return;
    await ref.read(armazemProvider).inserir('recebimentos', {
      'oficina_id': widget.perfil.oficinaId,
      'os_id': widget.osId,
      'forma': forma,
      'valor_centavos': valor,
      'taxa_centavos': lerMoeda(_taxa.text) ?? 0,
      'parcelas': int.tryParse(_parcelas.text.trim()) ?? 1,
      if (recebido && conta != null) 'conta_id': conta.str('id'),
      'status': recebido ? 'recebido' : 'pendente',
      if (recebido) 'data_recebimento': dataSql(DateTime.now()),
    });
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final formas = formasAceitas(lerTabela(ref, 'parametros'));
    final forma = _escolhida ?? (formas.contains('pix') ? 'pix' : formas.first);
    final cartao = forma == 'credito' || forma == 'debito';
    final contas = contasAtivas(lerTabela(ref, 'contas_financeiras'));
    final contaId = _contaId ?? contaPadrao(contas, forma);
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
        child: Form(
          autovalidateMode: AutovalidateMode.onUserInteractionIfError,
          key: _chave,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Registrar recebimento',
                  style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 12),
              CampoEscolha<String>(
                rotulo: 'Forma de pagamento',
                icone: Icons.payments_outlined,
                obrigatorio: true,
                opcoes: [for (final f in formas) Opcao(f, rotulosForma[f]!)],
                valor: forma,
                aoEscolher: (v) => setState(() {
                  _escolhida = v;
                  _contaId = null;
                  if (v == 'fiado' || v == 'boleto') _jaRecebido = false;
                }),
              ),
              CampoMoeda(
                  controlador: _valor, rotulo: 'Valor', obrigatorio: true),
              if (cartao)
                CampoMoeda(
                    controlador: _taxa,
                    rotulo: 'Taxa da maquininha (opcional)'),
              if (forma == 'credito')
                CampoTexto(
                    controlador: _parcelas,
                    rotulo: 'Parcelas',
                    teclado: TextInputType.number),
              if (forma != 'fiado')
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Já recebido'),
                  value: _jaRecebido,
                  onChanged: (v) => setState(() => _jaRecebido = v),
                ),
              if (_jaRecebido && forma != 'fiado')
                CampoConta(
                  contas: contas,
                  valor: contaId,
                  rotulo: 'Entrou em qual conta?',
                  aoEscolher: (v) => setState(() => _contaId = v),
                ),
              FilledButton(
                  onPressed: () => _salvar(forma,
                      contas.where((c) => c.str('id') == contaId).firstOrNull),
                  child: const Text('Salvar recebimento')),
            ],
          ),
        ),
      ),
    );
  }
}
