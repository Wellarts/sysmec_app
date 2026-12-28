import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/tema.dart';
import '../../core/data/armazem.dart';
import '../../core/data/consultas.dart';
import '../../core/data/fotos.dart';
import '../../core/ui/seletor.dart';
import '../../core/ui/campos.dart';
import '../../core/ui/cartao.dart';
import '../../core/ui/foto.dart';
import '../../core/util/checklist.dart';
import '../../core/util/comprimir_foto.dart';
import '../../core/util/formatos.dart';
import '../../core/util/json.dart';
import '../auth/perfil.dart';
import 'os_page.dart';

/// Checklist de entrada ou de saída de uma OS. Cada resposta é gravada na hora.
class ChecklistPage extends ConsumerWidget {
  const ChecklistPage(
      {super.key,
      required this.perfil,
      required this.osId,
      required this.etapa});

  final Perfil perfil;
  final String osId;
  final String etapa;

  Future<void> _responder(BuildContext context, WidgetRef ref,
      ItemChecklist item, Json? atual, String situacao) async {
    if (atual?.str('situacao') == situacao) return;
    if (situacao == 'problema' && etapa == 'entrada') {
      return _fotografar(context, ref, item, atual);
    }
    if (atual != null &&
        (atual.strN('foto') != null || atual.strN('observacao') != null)) {
      final ok = await confirmar(context,
          titulo: 'Mudar para "${situacoesChecklist[situacao]}"?',
          mensagem: 'A foto e a observação deste item saem do checklist.',
          confirmacao: 'Mudar');
      if (!ok) return;
    }
    await _gravar(ref.read(armazemProvider), item, atual,
        {'situacao': situacao, 'foto': null, 'observacao': null});
  }

  /// O problema só fica marcado depois da foto.
  Future<void> _fotografar(BuildContext context, WidgetRef ref,
      ItemChecklist item, Json? atual) async {
    final armazem = ref.read(armazemProvider);
    final bytes = await pedirFoto(context, ref,
        titulo: 'Foto do problema: ${item.rotulo}', tamanho: fotoOs);
    if (bytes == null) return;
    final caminho = novoCaminhoFoto(armazem,
        oficinaId: perfil.oficinaId, pasta: 'os', donoId: osId);
    // A foto entra na fila antes do item, que só é aceito com ela no servidor.
    await armazem.emLote(() async {
      await armazem.anexarFoto('os_checklist',
          idItemChecklist(osId, etapa, item.chave), caminho, bytes);
      await _gravar(
          armazem, item, atual, {'situacao': 'problema', 'foto': caminho});
    });
  }

  Future<void> _gravar(
      Armazem armazem, ItemChecklist item, Json? atual, Json dados) async {
    final completos = {
      ...dados,
      'preenchido_por': perfil.id,
      'preenchido_em': DateTime.now().toUtc().toIso8601String(),
    };
    if (atual != null) {
      await armazem.atualizar('os_checklist', atual.str('id'), completos);
    } else {
      await armazem.inserir('os_checklist', {
        'id': idItemChecklist(osId, etapa, item.chave),
        'oficina_id': perfil.oficinaId,
        'os_id': osId,
        'etapa': etapa,
        'item': item.chave,
        ...completos,
      });
    }
  }

  Future<void> _observar(BuildContext context, WidgetRef ref,
      ItemChecklist item, Json atual) async {
    final armazem = ref.read(armazemProvider);
    final texto = await showDialog<String>(
      context: context,
      builder: (_) => _ObservacaoDialog(
          titulo: item.rotulo, inicial: atual.str('observacao')),
    );
    if (texto == null) return;
    await _gravar(armazem, item, atual, {'observacao': vazioParaNulo(texto)});
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final os = porId(lerTabela(ref, 'ordens_servico'))[osId];
    final titulo = 'Checklist de ${etapasChecklist[etapa]!.toLowerCase()}';
    if (os == null) {
      return Scaffold(
        appBar: AppBar(title: Text(titulo)),
        body: const EstadoVazio(mensagem: 'Ordem de serviço não encontrada.'),
      );
    }
    final veiculo = porId(lerTabela(ref, 'veiculos'))[os.str('veiculo_id')];
    final itens = itensChecklist(veiculo?.strN('tipo'), etapa);
    final respostas =
        respostasChecklist(lerTabela(ref, 'os_checklist'), osId, etapa);
    final usuarios = porId(lerTabela(ref, 'usuarios'));
    final aberto = checklistAberto(os.str('status'), etapa);
    final feitos = itens.where((i) => respostas.containsKey(i.chave)).length;
    final texto = Theme.of(context).textTheme;
    final suave = texto.bodySmall
        ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant);

    return Scaffold(
      appBar: AppBar(
          title: RotuloSeletor('$titulo · OS ${numeroOs(os)}')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          Text(rotuloVeiculo(veiculo), style: texto.titleMedium),
          Text('$feitos de ${itens.length} itens respondidos', style: suave),
          if (!aberto)
            Text('Esta etapa já foi encerrada e não pode ser alterada.',
                style: suave)
          else if (etapa == 'entrada')
            Text('Item com problema pede uma foto.', style: suave),
          const SizedBox(height: 12),
          for (final item in itens)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: _Item(
                item: item,
                resposta: respostas[item.chave],
                autor: usuarios[
                        respostas[item.chave]?.strN('preenchido_por') ?? '']
                    ?.strN('nome'),
                aoResponder: aberto
                    ? (s) =>
                        _responder(context, ref, item, respostas[item.chave], s)
                    : null,
                aoFotografar: aberto && etapa == 'entrada'
                    ? () =>
                        _fotografar(context, ref, item, respostas[item.chave])
                    : null,
                aoObservar: aberto
                    ? () =>
                        _observar(context, ref, item, respostas[item.chave]!)
                    : null,
              ),
            ),
        ],
      ),
    );
  }
}

class _Item extends StatelessWidget {
  const _Item({
    required this.item,
    required this.resposta,
    required this.autor,
    required this.aoResponder,
    required this.aoFotografar,
    required this.aoObservar,
  });

  final ItemChecklist item;
  final Json? resposta;
  final String? autor;
  final ValueChanged<String>? aoResponder;
  final VoidCallback? aoFotografar;
  final VoidCallback? aoObservar;

  @override
  Widget build(BuildContext context) {
    final texto = Theme.of(context).textTheme;
    final esquema = Theme.of(context).colorScheme;
    final situacao = resposta?.strN('situacao');
    final foto = resposta?.strN('foto');
    final observacao = resposta?.strN('observacao');
    final quando = resposta?.data('preenchido_em');
    return Cartao(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(item.rotulo, style: texto.titleSmall),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            children: [
              for (final s in situacoesChecklist.entries)
                ChoiceChip(
                  label: Text(s.value),
                  selected: situacao == s.key,
                  // Sem o visto, o botão não cresce nem empurra o vizinho.
                  showCheckmark: false,
                  selectedColor:
                      s.key == 'problema' ? esquema.errorContainer : null,
                  onSelected:
                      aoResponder == null ? null : (_) => aoResponder!(s.key),
                ),
            ],
          ),
          if (situacao == 'problema') ...[
            const SizedBox(height: 8),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (foto != null) ...[
                  MiniaturaFoto(caminho: foto, titulo: item.rotulo),
                  const SizedBox(width: 12),
                ],
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (observacao != null) Text(observacao),
                      Wrap(
                        children: [
                          if (aoObservar != null)
                            TextButton(
                              onPressed: aoObservar,
                              child: Text(observacao == null
                                  ? 'Escrever observação'
                                  : 'Mudar observação'),
                            ),
                          if (aoFotografar != null)
                            TextButton(
                              onPressed: aoFotografar,
                              child: const Text('Trocar foto'),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ],
          if (quando != null)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                [
                  if (autor != null) autor!,
                  formatarDataHora(quando.toLocal()),
                ].join(' · '),
                style:
                    texto.bodySmall?.copyWith(color: esquema.onSurfaceVariant),
              ),
            ),
        ],
      ),
    );
  }
}

class _ObservacaoDialog extends StatefulWidget {
  const _ObservacaoDialog({required this.titulo, required this.inicial});

  final String titulo;
  final String inicial;

  @override
  State<_ObservacaoDialog> createState() => _ObservacaoDialogState();
}

class _ObservacaoDialogState extends State<_ObservacaoDialog> {
  late final _texto = TextEditingController(text: widget.inicial);

  @override
  void dispose() {
    _texto.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.titulo),
      content: TextField(
        controller: _texto,
        autofocus: true,
        maxLength: 500,
        minLines: 2,
        maxLines: 5,
        textCapitalization: TextCapitalization.sentences,
        decoration: decoracaoCampo(context, 'Observação'),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancelar')),
        FilledButton(
            onPressed: () => Navigator.pop(context, _texto.text),
            child: const Text('Salvar')),
      ],
    );
  }
}

/// Resumo de uma etapa na tela da OS; o toque abre o checklist.
class CartaoChecklist extends ConsumerWidget {
  const CartaoChecklist(
      {super.key,
      required this.perfil,
      required this.os,
      required this.tipoVeiculo,
      required this.etapa,
      required this.exigido});

  final Perfil perfil;
  final Json os;
  final String? tipoVeiculo;
  final String etapa;
  final bool exigido;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final osId = os.str('id');
    final total = itensChecklist(tipoVeiculo, etapa).length;
    final respostas =
        respostasChecklist(lerTabela(ref, 'os_checklist'), osId, etapa);
    final problemas =
        respostas.values.where((r) => r.str('situacao') == 'problema').length;
    final feitos = respostas.length;
    final texto = Theme.of(context).textTheme;
    return Cartao(
      padding: const EdgeInsets.all(12),
      onTap: () => abrirChecklist(context, perfil, osId, etapa),
      child: Row(
        children: [
          Icon(feitos >= total && total > 0
              ? Icons.fact_check
              : Icons.fact_check_outlined),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(etapasChecklist[etapa]!, style: texto.titleSmall),
                Text(
                  '$feitos de $total itens${exigido ? ' · obrigatório' : ''}',
                  style: texto.bodySmall?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant),
                ),
              ],
            ),
          ),
          if (problemas > 0)
            Etiqueta('$problemas com problema', tom: TomEtiqueta.erro),
          const Icon(Icons.chevron_right),
        ],
      ),
    );
  }
}

Future<void> abrirChecklist(
        BuildContext context, Perfil perfil, String osId, String etapa) =>
    Navigator.of(context).push(MaterialPageRoute(
        builder: (_) =>
            ChecklistPage(perfil: perfil, osId: osId, etapa: etapa)));
