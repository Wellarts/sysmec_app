import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../app/tema.dart';
import '../../core/data/armazem.dart';
import '../../core/providers.dart';
import '../../core/sync/sync_providers.dart';
import '../../core/ui/campos.dart';
import '../../core/ui/cartao.dart';
import '../../core/ui/selecionar.dart';
import '../../core/util/calculos.dart';
import '../../core/util/erros.dart';
import '../../core/util/formatos.dart';
import '../../core/util/json.dart';
import '../auth/perfil.dart';

class _ItemCompra {
  _ItemCompra(this.pecaId, this.nome, this.quantidade, this.custoCentavos);

  final String pecaId;
  final String nome;
  final double quantidade;
  final int custoCentavos;

  int get total => totalItemCentavos(quantidade, custoCentavos, 0);
}

/// Registra a compra de peças (entrada no estoque + conta a pagar). Só o admin, e
/// precisa de internet: a operação é feita de uma vez no servidor.
class CompraPage extends ConsumerStatefulWidget {
  const CompraPage({super.key, required this.perfil});

  final Perfil perfil;

  @override
  ConsumerState<CompraPage> createState() => _CompraPageState();
}

class _CompraPageState extends ConsumerState<CompraPage> {
  final _descricao = TextEditingController();
  final _itens = <_ItemCompra>[];
  String? _fornecedorId;
  DateTime? _vencimento;
  bool _salvando = false;

  @override
  void dispose() {
    _descricao.dispose();
    super.dispose();
  }

  int get _total => _itens.fold(0, (soma, i) => soma + i.total);

  Future<void> _adicionarItem(List<Json> pecas) async {
    final pecaId = await escolher<String>(
      context,
      titulo: 'Peça comprada',
      opcoes: [
        for (final p in pecas)
          Opcao<String>(p.str('id'), p.str('nome'), p.strN('sku'),
              p.strN('codigo_barras'))
      ],
    );
    if (pecaId == null || !mounted) return;
    final peca = pecas.firstWhere((p) => p.str('id') == pecaId);
    final quantidade = TextEditingController(text: '1');
    final custo = TextEditingController();
    final chave = GlobalKey<FormState>();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(peca.str('nome')),
        content: Form(
          autovalidateMode: AutovalidateMode.onUserInteractionIfError,
          key: chave,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CampoQuantidade(controlador: quantidade, rotulo: 'Quantidade'),
              CampoMoeda(
                  controlador: custo,
                  rotulo: 'Custo unitário',
                  obrigatorio: true),
            ],
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancelar')),
          FilledButton(
            onPressed: () {
              if (chave.currentState!.validate()) Navigator.pop(ctx, true);
            },
            child: const Text('Adicionar'),
          ),
        ],
      ),
    );
    final q = lerQuantidade(quantidade.text);
    final c = lerMoeda(custo.text);
    if (ok == true && q != null && c != null) {
      setState(() => _itens.add(_ItemCompra(pecaId, peca.str('nome'), q, c)));
    }
  }

  Future<void> _escolherData() async {
    final hoje = DateTime.now();
    final data = await showDatePicker(
      context: context,
      initialDate: _vencimento ?? hoje,
      firstDate: DateTime(hoje.year - 1),
      lastDate: DateTime(hoje.year + 3),
    );
    if (data != null) setState(() => _vencimento = data);
  }

  Future<void> _salvar() async {
    if (_itens.isEmpty) {
      avisar(context, 'Adicione ao menos um item.');
      return;
    }
    final total = _total;
    final confirmou = await confirmar(context,
        titulo: 'Registrar a compra?',
        mensagem:
            '${_itens.length} item(ns), total ${formatarMoeda(total)}. As peças entram no estoque '
            'e a despesa é lançada. O administrador pode desfazer depois.',
        confirmacao: 'Registrar');
    if (!confirmou) return;
    setState(() => _salvando = true);
    try {
      await ref.read(supabaseProvider).rpc('registrar_compra', params: {
        'p_fornecedor': _fornecedorId,
        'p_itens': [
          for (final i in _itens)
            {
              'peca_id': i.pecaId,
              'quantidade': i.quantidade,
              'custo_unitario_centavos': i.custoCentavos,
            },
        ],
        'p_vencimento': _vencimento == null ? null : dataSql(_vencimento!),
        'p_descricao': vazioParaNulo(_descricao.text),
      });
      ref.read(syncEngineProvider).sincronizar();
      if (mounted) {
        avisar(context, 'Compra registrada.');
        Navigator.of(context).pop();
      }
    } on PostgrestException catch (e) {
      if (mounted) avisar(context, mensagemServidor(e));
    } catch (_) {
      if (mounted) {
        avisar(context,
            'Sem conexão: a compra precisa ser registrada com internet.');
      }
    } finally {
      if (mounted) setState(() => _salvando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final pecas =
        lerTabela(ref, 'pecas').where((p) => p.flag('ativo')).toList();
    final fornecedores = lerTabela(ref, 'fornecedores');
    final texto = Theme.of(context).textTheme;

    return Scaffold(
      appBar: AppBar(title: const Text('Registrar compra')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          CampoEscolha<String>(
            rotulo: 'Fornecedor',
            icone: Icons.local_shipping_outlined,
            opcoes: [
              for (final f in fornecedores)
                Opcao<String>(f.str('id'), f.str('nome'))
            ],
            valor: _fornecedorId,
            aoEscolher: (v) => setState(() => _fornecedorId = v),
            aoLimpar: () => setState(() => _fornecedorId = null),
          ),
          InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: _escolherData,
            child: InputDecorator(
              decoration: decoracaoCampo(context, 'Vencimento do pagamento',
                  icone: Icons.event),
              child: Text(_vencimento == null
                  ? 'Sem vencimento'
                  : formatarData(_vencimento!)),
            ),
          ),
          const SizedBox(height: 12),
          CampoTexto(controlador: _descricao, rotulo: 'Descrição (opcional)'),
          TituloSecao(
            'Itens',
            acao: TextButton.icon(
              onPressed: () => _adicionarItem(pecas),
              icon: const Icon(Icons.add),
              label: const Text('Adicionar'),
            ),
          ),
          if (_itens.isEmpty)
            const Padding(
                padding: EdgeInsets.all(8),
                child: Text('Nenhum item adicionado.'))
          else
            for (final (indice, i) in _itens.indexed)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Cartao(
                  padding: const EdgeInsets.all(12),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(i.nome, style: texto.titleSmall),
                            Text(
                                '${formatarQuantidade(i.quantidade)} x ${formatarMoeda(i.custoCentavos)}'),
                          ],
                        ),
                      ),
                      Text(formatarMoeda(i.total), style: texto.titleSmall),
                      IconButton(
                        icon: const Icon(Icons.close),
                        onPressed: () =>
                            setState(() => _itens.removeAt(indice)),
                      ),
                    ],
                  ),
                ),
              ),
          const Divider(),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text('Total da compra', style: texto.titleMedium),
              Text(formatarMoeda(_total),
                  style:
                      texto.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
            ],
          ),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: _salvando ? null : _salvar,
            child: _salvando
                ? const SizedBox(
                    height: 20,
                    width: 20,
                    child: CircularProgressIndicator(strokeWidth: 2))
                : const Text('Registrar compra'),
          ),
        ],
      ),
    );
  }
}
