import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';
import '../auth/perfil.dart';
import 'clientes_repository.dart';

/// Cadastro e edição de cliente. O mecânico pode cadastrar, mas só admin e
/// atendente editam ou excluem (mesma regra do banco).
class ClienteFormPage extends ConsumerStatefulWidget {
  const ClienteFormPage({super.key, required this.perfil, this.clienteId});

  final Perfil perfil;
  final String? clienteId;

  @override
  ConsumerState<ClienteFormPage> createState() => _ClienteFormPageState();
}

class _ClienteFormPageState extends ConsumerState<ClienteFormPage> {
  final _chave = GlobalKey<FormState>();
  final _nome = TextEditingController();
  final _telefone = TextEditingController();
  final _whatsapp = TextEditingController();
  final _documento = TextEditingController();
  final _email = TextEditingController();
  final _endereco = TextEditingController();
  final _observacoes = TextEditingController();
  bool _carregando = true;

  bool get _novo => widget.clienteId == null;
  bool get _podeEditar => _novo || widget.perfil.funcao != Funcao.mecanico;

  @override
  void initState() {
    super.initState();
    _carregar();
  }

  Future<void> _carregar() async {
    if (!_novo) {
      final db = ref.read(databaseProvider);
      final c = await (db.select(db.clientes)
            ..where((t) => t.id.equals(widget.clienteId!)))
          .getSingleOrNull();
      if (c != null) {
        _nome.text = c.nome;
        _telefone.text = c.telefone ?? '';
        _whatsapp.text = c.whatsapp ?? '';
        _documento.text = c.documento ?? '';
        _email.text = c.email ?? '';
        _endereco.text = c.endereco ?? '';
        _observacoes.text = c.observacoes ?? '';
      }
    }
    if (mounted) setState(() => _carregando = false);
  }

  @override
  void dispose() {
    for (final c in [
      _nome,
      _telefone,
      _whatsapp,
      _documento,
      _email,
      _endereco,
      _observacoes
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _salvar() async {
    if (!_chave.currentState!.validate()) return;
    await ref.read(clientesRepositoryProvider).salvar(
          id: widget.clienteId,
          oficinaId: widget.perfil.oficinaId,
          nome: _nome.text,
          telefone: _telefone.text,
          whatsapp: _whatsapp.text,
          documento: _documento.text,
          email: _email.text,
          endereco: _endereco.text,
          observacoes: _observacoes.text,
        );
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _excluir() async {
    final confirmou = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Excluir cliente?'),
        content: const Text('O cliente deixará de aparecer na lista.'),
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
    if (confirmou != true) return;
    await ref.read(clientesRepositoryProvider).excluir(widget.clienteId!);
    if (mounted) Navigator.of(context).pop();
  }

  Widget _campo(String rotulo, TextEditingController c,
      {bool obrigatorio = false, TextInputType? teclado, int linhas = 1}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: TextFormField(
        controller: c,
        enabled: _podeEditar,
        keyboardType: teclado,
        minLines: linhas,
        maxLines: linhas,
        decoration: InputDecoration(
            labelText: rotulo, border: const OutlineInputBorder()),
        validator: obrigatorio
            ? (v) =>
                (v == null || v.trim().isEmpty) ? 'Campo obrigatório' : null
            : null,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(_novo ? 'Novo cliente' : 'Cliente'),
        actions: [
          if (!_novo && _podeEditar)
            IconButton(
                icon: const Icon(Icons.delete_outline),
                tooltip: 'Excluir',
                onPressed: _excluir),
        ],
      ),
      body: _carregando
          ? const Center(child: CircularProgressIndicator())
          : Form(
              key: _chave,
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  _campo('Nome', _nome, obrigatorio: true),
                  _campo('Telefone', _telefone, teclado: TextInputType.phone),
                  _campo('WhatsApp', _whatsapp, teclado: TextInputType.phone),
                  _campo('CPF ou CNPJ', _documento,
                      teclado: TextInputType.number),
                  _campo('E-mail', _email, teclado: TextInputType.emailAddress),
                  _campo('Endereço', _endereco),
                  _campo('Observações', _observacoes, linhas: 3),
                  if (_podeEditar)
                    FilledButton(
                        onPressed: _salvar, child: const Text('Salvar'))
                  else
                    const Text(
                        'Somente admin e atendente podem editar clientes.'),
                ],
              ),
            ),
    );
  }
}
