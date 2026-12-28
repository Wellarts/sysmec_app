import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/data/armazem.dart';
import '../../core/ui/campos.dart';
import '../../core/ui/cartao.dart';
import '../../core/util/busca.dart';
import '../../core/util/json.dart';
import '../../core/util/mascaras.dart';
import '../auth/perfil.dart';

class FornecedoresPage extends ConsumerWidget {
  const FornecedoresPage({super.key, required this.perfil});

  final Perfil perfil;

  Future<void> _abrir(BuildContext context, {Json? fornecedor}) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _FornecedorSheet(perfil: perfil, fornecedor: fornecedor),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lista = [...lerTabela(ref, 'fornecedores')]..sort((a, b) =>
        normalizar(a.str('nome')).compareTo(normalizar(b.str('nome'))));
    return Scaffold(
      appBar: AppBar(title: const Text('Fornecedores')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _abrir(context),
        icon: const Icon(Icons.add),
        label: const Text('Novo fornecedor'),
      ),
      body: lista.isEmpty
          ? const EstadoVazio(
              mensagem: 'Nenhum fornecedor cadastrado',
              icone: Icons.local_shipping_outlined)
          : ListView.separated(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
              itemCount: lista.length,
              separatorBuilder: (_, __) => const SizedBox(height: 8),
              itemBuilder: (_, i) {
                final f = lista[i];
                return Cartao(
                  onTap: () => _abrir(context, fornecedor: f),
                  child: Row(
                    children: [
                      const Icon(Icons.local_shipping_outlined),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(f.str('nome'),
                                style: Theme.of(context).textTheme.titleMedium),
                            if (f.strN('telefone') != null)
                              Text(f.str('telefone')),
                          ],
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
    );
  }
}

class _FornecedorSheet extends ConsumerStatefulWidget {
  const _FornecedorSheet({required this.perfil, this.fornecedor});

  final Perfil perfil;
  final Json? fornecedor;

  @override
  ConsumerState<_FornecedorSheet> createState() => _FornecedorSheetState();
}

class _FornecedorSheetState extends ConsumerState<_FornecedorSheet> {
  final _chave = GlobalKey<FormState>();
  late final _nome =
      TextEditingController(text: widget.fornecedor?.str('nome') ?? '');
  late final _telefone =
      TextEditingController(
          text: formatarTelefone(widget.fornecedor?.str('telefone') ?? ''));
  late final _documento = TextEditingController(
      text: formatarCpfCnpj(widget.fornecedor?.str('documento') ?? ''));
  late final _observacoes =
      TextEditingController(text: widget.fornecedor?.str('observacoes') ?? '');

  late final Json _aoAbrir;

  @override
  void initState() {
    super.initState();
    _aoAbrir = _dados();
  }

  @override
  void dispose() {
    _nome.dispose();
    _telefone.dispose();
    _documento.dispose();
    _observacoes.dispose();
    super.dispose();
  }

  /// O que será gravado, conforme está na tela.
  Json _dados() => {
        'nome': _nome.text.trim(),
        'telefone': vazioParaNulo(_telefone.text),
        'documento': vazioParaNulo(_documento.text),
        'observacoes': vazioParaNulo(_observacoes.text),
      };

  Future<void> _salvar() async {
    if (!_chave.currentState!.validate()) return;
    final armazem = ref.read(armazemProvider);
    final dados = _dados();
    if (widget.fornecedor == null) {
      await armazem.inserir(
          'fornecedores', {'oficina_id': widget.perfil.oficinaId, ...dados});
    } else {
      await armazem.atualizar('fornecedores', widget.fornecedor!.str('id'),
          camposAlterados(_aoAbrir, dados));
    }
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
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
              Text(widget.fornecedor == null ? 'Novo fornecedor' : 'Fornecedor',
                  style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 12),
              CampoTexto(controlador: _nome, rotulo: 'Nome', obrigatorio: true),
              CampoTexto(
                  controlador: _telefone,
                  rotulo: 'Telefone',
                  dica: '(00) 00000-0000',
                  teclado: TextInputType.phone,
                  formatadores: [telefoneFormatter],
                  validador: validarTelefone),
              CampoTexto(
                  controlador: _documento,
                  rotulo: 'CNPJ ou CPF',
                  dica: '00.000.000/0000-00',
                  teclado: TextInputType.number,
                  formatadores: [cpfCnpjFormatter],
                  validador: validarCpfCnpj),
              CampoTexto(
                  controlador: _observacoes,
                  rotulo: 'Observações',
                  linhas: 3),
              FilledButton(onPressed: _salvar, child: const Text('Salvar')),
              if (widget.fornecedor != null)
                TextButton.icon(
                  onPressed: () async {
                    await ref
                        .read(armazemProvider)
                        .excluir('fornecedores', widget.fornecedor!.str('id'));
                    if (context.mounted) Navigator.of(context).pop();
                  },
                  icon: const Icon(Icons.delete_outline),
                  label: const Text('Excluir'),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
