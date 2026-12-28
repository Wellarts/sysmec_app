import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/data/armazem.dart';
import '../../core/ui/campos.dart';
import '../../core/ui/cartao.dart';
import '../../core/util/busca.dart';
import '../../core/util/json.dart';
import '../auth/perfil.dart';

/// Categorias de despesa da oficina (aparecem na lista suspensa de "Nova despesa").
class CategoriasDespesaPage extends ConsumerWidget {
  const CategoriasDespesaPage({super.key, required this.perfil});

  final Perfil perfil;

  List<Json> _ordenadas(WidgetRef ref) => [...lerTabela(ref, 'categorias_despesa')]
    ..sort((a, b) =>
        normalizar(a.str('nome')).compareTo(normalizar(b.str('nome'))));

  Future<void> _editar(BuildContext context, WidgetRef ref, [Json? atual]) async {
    final nome = await showDialog<String>(
      context: context,
      builder: (_) => _DialogoNome(
        titulo: atual == null ? 'Nova categoria' : 'Renomear categoria',
        inicial: atual?.str('nome') ?? '',
      ),
    );
    if (nome == null || !context.mounted) return;
    final repetida = _ordenadas(ref).any((c) =>
        c.str('id') != atual?.str('id') &&
        c.str('nome').toLowerCase() == nome.toLowerCase());
    if (repetida) {
      avisar(context, 'Já existe uma categoria com esse nome.');
      return;
    }
    final armazem = ref.read(armazemProvider);
    if (atual == null) {
      await armazem.inserir(
          'categorias_despesa', {'oficina_id': perfil.oficinaId, 'nome': nome});
    } else {
      await armazem.atualizar('categorias_despesa', atual.str('id'), {'nome': nome});
    }
  }

  Future<void> _excluir(BuildContext context, WidgetRef ref, Json c) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Excluir "${c.str('nome')}"?'),
        content: const Text(
            'As despesas já lançadas continuam com o nome desta categoria.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancelar')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Excluir')),
        ],
      ),
    );
    if (ok == true) {
      await ref.read(armazemProvider).excluir('categorias_despesa', c.str('id'));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lista = _ordenadas(ref);
    final texto = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Categorias de despesa')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _editar(context, ref),
        icon: const Icon(Icons.add),
        label: const Text('Nova categoria'),
      ),
      body: lista.isEmpty
          ? const EstadoVazio(
              mensagem: 'Nenhuma categoria cadastrada',
              icone: Icons.category_outlined)
          : Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 700),
                child: ListView.separated(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
                  itemCount: lista.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 8),
                  itemBuilder: (_, i) {
                    final c = lista[i];
                    return Cartao(
                      padding: const EdgeInsets.fromLTRB(16, 4, 4, 4),
                      child: Row(
                        children: [
                          Expanded(
                              child:
                                  Text(c.str('nome'), style: texto.titleSmall)),
                          IconButton(
                            icon: const Icon(Icons.edit_outlined),
                            tooltip: 'Renomear',
                            onPressed: () => _editar(context, ref, c),
                          ),
                          IconButton(
                            icon: const Icon(Icons.delete_outline),
                            tooltip: 'Excluir',
                            onPressed: () => _excluir(context, ref, c),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
            ),
    );
  }
}

/// Diálogo que guarda o próprio controlador (evita descartá-lo antes do fim da animação).
class _DialogoNome extends StatefulWidget {
  const _DialogoNome({required this.titulo, required this.inicial});

  final String titulo;
  final String inicial;

  @override
  State<_DialogoNome> createState() => _DialogoNomeState();
}

class _DialogoNomeState extends State<_DialogoNome> {
  late final TextEditingController _nome =
      TextEditingController(text: widget.inicial);
  final _chave = GlobalKey<FormState>();

  @override
  void dispose() {
    _nome.dispose();
    super.dispose();
  }

  void _salvar() {
    if (_chave.currentState!.validate()) {
      Navigator.pop(context, _nome.text.trim());
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.titulo),
      content: Form(
        autovalidateMode: AutovalidateMode.onUserInteractionIfError,
        key: _chave,
        child: TextFormField(
          controller: _nome,
          autofocus: true,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(labelText: 'Nome da categoria'),
          validator: (v) =>
              (v == null || v.trim().isEmpty) ? 'Informe o nome' : null,
          onFieldSubmitted: (_) => _salvar(),
        ),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancelar')),
        FilledButton(onPressed: _salvar, child: const Text('Salvar')),
      ],
    );
  }
}
