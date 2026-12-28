import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/tema.dart';
import '../../core/ui/cartao.dart';
import '../auth/perfil.dart';
import 'cliente_form_page.dart';
import 'clientes_repository.dart';

/// Lista de clientes. O título e a barra superior ficam por conta da tela principal.
class ClientesPage extends ConsumerStatefulWidget {
  const ClientesPage({super.key, required this.perfil});

  final Perfil perfil;

  @override
  ConsumerState<ClientesPage> createState() => _ClientesPageState();
}

class _ClientesPageState extends ConsumerState<ClientesPage> {
  String _busca = '';

  void _abrirForm([String? clienteId]) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) =>
            ClienteFormPage(perfil: widget.perfil, clienteId: clienteId),
      ),
    );
  }

  String _iniciais(String nome) {
    final partes = nome.trim().split(RegExp(r'\s+'));
    final a = partes.first.isEmpty ? '?' : partes.first[0];
    final b = partes.length > 1 ? partes.last[0] : '';
    return (a + b).toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    final clientes = ref.watch(clientesProvider(_busca));
    final esquema = Theme.of(context).colorScheme;
    final texto = Theme.of(context).textTheme;

    return Scaffold(
      backgroundColor: Colors.transparent,
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _abrirForm(),
        icon: const Icon(Icons.add),
        label: const Text('Novo cliente'),
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: double.infinity),
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                child: TextField(
                  decoration: decoracaoCampo(
                    context,
                    'Buscar',
                    icone: Icons.search,
                    dica: 'Nome, telefone ou WhatsApp',
                  ),
                  onChanged: (v) => setState(() => _busca = v),
                ),
              ),
              Expanded(
                child: clientes.when(
                  loading: () =>
                      const Center(child: CircularProgressIndicator()),
                  error: (_, __) => const Center(
                      child:
                          Text('Não foi possível abrir a lista de clientes.')),
                  data: (lista) => lista.isEmpty
                      ? Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.people_outline,
                                  size: 64, color: esquema.onSurfaceVariant),
                              const SizedBox(height: 8),
                              Text('Nenhum cliente encontrado',
                                  style: texto.bodyLarge),
                            ],
                          ),
                        )
                      : ListView.separated(
                          padding: const EdgeInsets.fromLTRB(16, 4, 16, 96),
                          itemCount: lista.length,
                          separatorBuilder: (_, __) =>
                              const SizedBox(height: 8),
                          itemBuilder: (_, i) {
                            final c = lista[i];
                            final contato = c.whatsapp ?? c.telefone;
                            return Cartao(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 16, vertical: 12),
                              onTap: () => _abrirForm(c.id),
                              child: Row(
                                children: [
                                  CircleAvatar(
                                    backgroundColor: esquema.primaryContainer,
                                    foregroundColor: esquema.onPrimaryContainer,
                                    child: Text(_iniciais(c.nome)),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(c.nome,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: texto.titleMedium),
                                        if (contato != null)
                                          Text(contato,
                                              style: texto.bodySmall?.copyWith(
                                                  color: esquema
                                                      .onSurfaceVariant)),
                                      ],
                                    ),
                                  ),
                                  const Icon(Icons.chevron_right),
                                ],
                              ),
                            );
                          },
                        ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
