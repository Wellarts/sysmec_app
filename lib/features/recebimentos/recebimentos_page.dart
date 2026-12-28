import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/data/armazem.dart';
import '../../core/data/consultas.dart';
import '../../core/data/contas.dart';
import '../../core/ui/campos.dart';
import '../../core/ui/cartao.dart';
import '../../core/ui/conta.dart';
import '../../core/util/calculos.dart';
import '../../core/util/formatos.dart';
import '../../core/util/json.dart';
import '../auth/perfil.dart';
import '../vendas/vendas_page.dart';
import '../../core/ui/seletor.dart';
import 'recebimento_avulso_sheet.dart';

/// Contas a receber e recebidos: OS, vendas e avulsos.
class RecebimentosPage extends ConsumerStatefulWidget {
  const RecebimentosPage({super.key, required this.perfil});

  final Perfil perfil;

  @override
  ConsumerState<RecebimentosPage> createState() => _RecebimentosPageState();
}

class _RecebimentosPageState extends ConsumerState<RecebimentosPage> {
  String _status = 'pendente';

  Future<void> _baixar(Json r, List<Json> contas) async {
    final escolha = await confirmarComConta(context,
        titulo: 'Confirmar o recebimento?',
        mensagem:
            '${formatarMoeda(r.inteiro('valor_centavos'))} entram na conta hoje. '
            'O administrador pode estornar depois.',
        confirmacao: 'Receber',
        rotuloConta: 'Entra em qual conta?',
        contas: contas,
        sugerida: contaPadrao(contas, r.str('forma')));
    if (escolha == null) return;
    await ref.read(armazemProvider).atualizar('recebimentos', r.str('id'), {
      'status': 'recebido',
      'data_recebimento': dataSql(DateTime.now()),
      if (escolha.conta != null) 'conta_id': escolha.conta,
    });
    if (mounted) avisar(context, 'Recebimento registrado.');
  }

  Future<void> _estornar(Json r) async {
    final ok = await confirmar(context,
        titulo: 'Estornar recebimento?',
        mensagem:
            'O valor sai da conta em que entrou e as comissões relacionadas serão revertidas.',
        confirmacao: 'Estornar');
    if (!ok) return;
    await ref
        .read(armazemProvider)
        .atualizar('recebimentos', r.str('id'), {'status': 'estornado'});
    if (mounted) avisar(context, 'Recebimento estornado.');
  }

  Future<void> _cancelar(Json r) async {
    final ok = await confirmar(context,
        titulo: 'Cancelar este recebimento?',
        mensagem:
            '${r.strN('descricao')} · ${formatarMoeda(r.inteiro('valor_centavos'))}\n'
            'Sai da lista "A receber" e não mexe no caixa. '
            'Não dá para reativar: se precisar, lance de novo.',
        confirmacao: 'Cancelar recebimento');
    if (!ok) return;
    await ref
        .read(armazemProvider)
        .atualizar('recebimentos', r.str('id'), {'status': 'estornado'});
    if (mounted) avisar(context, 'Recebimento cancelado.');
  }

  Future<void> _novo() {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => RecebimentoAvulsoSheet(perfil: widget.perfil),
    );
  }

  @override
  Widget build(BuildContext context) {
    final todos = lerTabela(ref, 'recebimentos');
    final ordens = porId(lerTabela(ref, 'ordens_servico'));
    final vendas = porId(lerTabela(ref, 'vendas'));
    final clientes = lerClientes(ref);
    final todasContas = lerTabela(ref, 'contas_financeiras');
    final contas = contasAtivas(todasContas);
    final contasPorId = porId(todasContas);
    final esquema = Theme.of(context).colorScheme;
    final texto = Theme.of(context).textTheme;
    final admin = widget.perfil.funcao == Funcao.admin;

    final lista = todos.where((r) => r.str('status') == _status).toList()
      ..sort((a, b) => _status == 'pendente'
          // A receber: o que vence primeiro aparece antes.
          ? (a.strN('data_prevista') ?? '9999')
              .compareTo(b.strN('data_prevista') ?? '9999')
          : (b.strN('data_recebimento') ?? b.strN('data_prevista') ?? '')
              .compareTo(
                  a.strN('data_recebimento') ?? a.strN('data_prevista') ?? ''));
    final hoje = dataSql(DateTime.now());
    final somaLista =
        lista.fold<int>(0, (s, r) => s + r.inteiro('valor_centavos'));

    bool avulso(Json r) =>
        r.strN('os_id') == null && r.strN('venda_id') == null;

    String origem(Json r) {
      if (avulso(r)) return r.strN('descricao') ?? 'Recebimento avulso';
      final os = ordens[r.strN('os_id') ?? ''];
      if (os != null) {
        return 'OS ${os.strN('numero') == null ? 'nova' : '#${os.str('numero')}'}';
      }
      final v = vendas[r.strN('venda_id') ?? ''];
      return v == null ? 'Venda' : 'Venda ${identificadorVenda(v)}';
    }

    String? nomeCliente(Json r) {
      final os = ordens[r.strN('os_id') ?? ''];
      final v = vendas[r.strN('venda_id') ?? ''];
      final id = r.strN('cliente_id') ??
          os?.strN('cliente_id') ??
          v?.strN('cliente_id');
      return id == null ? null : clientes[id]?.nome;
    }

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: double.infinity),
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
              child: SeletorComAcao(
                seletor: SegmentedButton<String>(
                  segments: const [
                    ButtonSegment(
                        value: 'pendente', label: RotuloSeletor('A receber')),
                    ButtonSegment(
                        value: 'recebido', label: RotuloSeletor('Recebidos')),
                    ButtonSegment(
                        value: 'estornado', label: RotuloSeletor('Estornados')),
                  ],
                  selected: {_status},
                  onSelectionChanged: (s) => setState(() => _status = s.first),
                ),
                acao: FilledButton.tonalIcon(
                  onPressed: _novo,
                  icon: const Icon(Icons.add),
                  label: const Text('Avulso'),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                    '${lista.length} registro(s) · ${formatarMoeda(somaLista)}',
                    style: texto.titleSmall),
              ),
            ),
            Expanded(
              child: lista.isEmpty
                  ? const EstadoVazio(
                      mensagem: 'Nada por aqui', icone: Icons.payments_outlined)
                  : ListView.separated(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
                      itemCount: lista.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 8),
                      itemBuilder: (_, i) {
                        final r = lista[i];
                        return Cartao(
                          padding: const EdgeInsets.all(14),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                        [
                                          origem(r),
                                          if (nomeCliente(r) != null)
                                            nomeCliente(r)!
                                          else if (!avulso(r))
                                            'Consumidor',
                                        ].join(' · '),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: texto.titleSmall),
                                  ),
                                  Text(
                                      formatarMoeda(
                                          r.inteiro('valor_centavos')),
                                      style: texto.titleSmall),
                                ],
                              ),
                              Text(
                                [
                                  if (avulso(r)) 'Avulso',
                                  rotulosForma[r.str('forma')] ??
                                      r.str('forma'),
                                  if (r.inteiro('parcelas_total') > 0)
                                    'parcela ${r.inteiro('parcela_numero')}/${r.inteiro('parcelas_total')}',
                                  if (r.str('status') != 'pendente')
                                    formatarDataIso(
                                        r.strN('data_recebimento') ??
                                            r.strN('data_prevista'))
                                  else if (r.strN('data_prevista') != null)
                                    'vence ${formatarDataIso(r.strN('data_prevista'))}',
                                  if (r.str('status') == 'recebido' &&
                                      todasContas.length > 1 &&
                                      contasPorId[r.strN('conta_id') ?? ''] !=
                                          null)
                                    contasPorId[r.str('conta_id')]!.str('nome'),
                                ].join(' · '),
                                style: texto.bodySmall
                                    ?.copyWith(color: esquema.onSurfaceVariant),
                              ),
                              if (r.str('status') == 'pendente' &&
                                  r.strN('data_prevista') != null &&
                                  r.str('data_prevista').compareTo(hoje) < 0)
                                const Padding(
                                    padding: EdgeInsets.only(top: 6),
                                    child: Etiqueta('Vencido',
                                        tom: TomEtiqueta.erro)),
                              if (r.str('status') == 'pendente' ||
                                  (admin && r.str('status') == 'recebido'))
                                Padding(
                                  padding: const EdgeInsets.only(top: 8),
                                  child: Wrap(
                                    crossAxisAlignment:
                                        WrapCrossAlignment.center,
                                    spacing: 8,
                                    children: [
                                      if (r.str('status') == 'pendente')
                                        FilledButton.tonalIcon(
                                          onPressed: () => _baixar(r, contas),
                                          icon: const Icon(Icons.check),
                                          label: const Text(
                                              'Marcar como recebido'),
                                        ),
                                      if (admin &&
                                          avulso(r) &&
                                          r.str('status') == 'pendente')
                                        TextButton(
                                          onPressed: () => _cancelar(r),
                                          child: const Text('Cancelar'),
                                        ),
                                      if (admin &&
                                          r.str('status') == 'recebido')
                                        OutlinedButton.icon(
                                          onPressed: () => _estornar(r),
                                          icon: const Icon(Icons.undo),
                                          label: const Text('Estornar'),
                                        ),
                                    ],
                                  ),
                                ),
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
