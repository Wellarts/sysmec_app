import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/database/app_database.dart';
import '../../core/providers.dart';
import '../../core/ui/seletor.dart';
import '../../core/ui/campos.dart';
import '../../core/ui/selecionar.dart';
import '../../core/util/localidades.dart';
import '../../core/util/mascaras.dart';
import '../auth/perfil.dart';
import 'cliente_historico.dart';
import 'clientes_repository.dart';

/// Cadastro e edição de cliente. O mecânico pode cadastrar, mas só admin e
/// atendente editam ou excluem (mesma regra do banco). Ao salvar, devolve o id
/// do cliente (usado pelo cadastro de veículo para já selecionar o novo cliente).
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
  String? _estado;
  String? _cidade;
  bool _carregando = true;
  Cliente? _aoAbrir;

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
        _aoAbrir = c;
        _nome.text = c.nome;
        _telefone.text = formatarTelefone(c.telefone ?? '');
        _whatsapp.text = formatarTelefone(c.whatsapp ?? '');
        _documento.text = formatarCpfCnpj(c.documento ?? '');
        _email.text = c.email ?? '';
        _endereco.text = c.endereco ?? '';
        _estado = c.estado;
        _cidade = c.cidade;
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
    final id = await ref.read(clientesRepositoryProvider).salvar(
          id: widget.clienteId,
          antes: _aoAbrir,
          oficinaId: widget.perfil.oficinaId,
          nome: _nome.text,
          telefone: _telefone.text,
          whatsapp: _whatsapp.text,
          documento: _documento.text,
          email: _email.text,
          endereco: _endereco.text,
          cidade: _cidade,
          estado: _estado,
          observacoes: _observacoes.text,
        );
    if (mounted) Navigator.of(context).pop(id);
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

  @override
  Widget build(BuildContext context) {
    final loc = ref.watch(localidadesProvider).valueOrNull;
    final opcoesEstados = [
      for (final e in loc?.estados ?? const <Map<String, String>>[])
        Opcao<String>(e['uf']!, e['nome']!, e['uf']),
    ];
    final opcoesCidades = [
      for (final c in loc?.cidadesDe(_estado) ?? const <String>[])
        Opcao<String>(c, c),
    ];

    final cadastro = _cadastro(opcoesEstados, opcoesCidades);
    final pagina = Scaffold(
      appBar: AppBar(
        title: Text(_novo ? 'Novo cliente' : 'Cliente'),
        actions: [
          if (!_novo && _podeEditar)
            IconButton(
                icon: const Icon(Icons.delete_outline),
                tooltip: 'Excluir',
                onPressed: _excluir),
        ],
        bottom: _novo
            ? null
            : const TabBar(
                tabs: [Tab(child: RotuloSeletor('Cadastro')), Tab(child: RotuloSeletor('Histórico'))]),
      ),
      body: _carregando
          ? const Center(child: CircularProgressIndicator())
          : _novo
              ? cadastro
              : TabBarView(children: [
                  cadastro,
                  ClienteHistorico(
                      perfil: widget.perfil, clienteId: widget.clienteId!),
                ]),
    );
    return _novo ? pagina : DefaultTabController(length: 2, child: pagina);
  }

  Widget _cadastro(
      List<Opcao<String>> opcoesEstados, List<Opcao<String>> opcoesCidades) {
    return Form(
      autovalidateMode: AutovalidateMode.onUserInteractionIfError,
      key: _chave,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          CampoTexto(
            controlador: _nome,
            rotulo: 'Nome',
            icone: Icons.person_outline,
            obrigatorio: true,
            habilitado: _podeEditar,
            capitalizacao: TextCapitalization.words,
          ),
          CampoTexto(
            controlador: _telefone,
            rotulo: 'Telefone',
            icone: Icons.phone_outlined,
            dica: '(00) 00000-0000',
            habilitado: _podeEditar,
            teclado: TextInputType.phone,
            formatadores: [telefoneFormatter],
            validador: validarTelefone,
          ),
          CampoTexto(
            controlador: _whatsapp,
            rotulo: 'WhatsApp',
            icone: Icons.chat_outlined,
            dica: '(00) 00000-0000',
            habilitado: _podeEditar,
            teclado: TextInputType.phone,
            formatadores: [telefoneFormatter],
            validador: validarTelefone,
          ),
          CampoTexto(
            controlador: _documento,
            rotulo: 'CPF ou CNPJ',
            icone: Icons.badge_outlined,
            dica: '000.000.000-00',
            habilitado: _podeEditar,
            teclado: TextInputType.number,
            formatadores: [cpfCnpjFormatter],
            validador: validarCpfCnpj,
          ),
          CampoTexto(
            controlador: _email,
            rotulo: 'E-mail',
            icone: Icons.mail_outline,
            dica: 'nome@exemplo.com',
            habilitado: _podeEditar,
            teclado: TextInputType.emailAddress,
            formatadores: [emailFormatter],
            validador: validarEmailCampo,
          ),
          CampoTexto(
            controlador: _endereco,
            rotulo: 'Endereço',
            icone: Icons.home_outlined,
            habilitado: _podeEditar,
            capitalizacao: TextCapitalization.words,
          ),
          CampoEscolha<String>(
            rotulo: 'Estado',
            icone: Icons.map_outlined,
            habilitado: _podeEditar,
            opcoes: opcoesEstados,
            valor: _estado,
            aoEscolher: (uf) => setState(() {
              if (uf != _estado) _cidade = null;
              _estado = uf;
            }),
            aoLimpar: () => setState(() {
              _estado = null;
              _cidade = null;
            }),
          ),
          CampoEscolha<String>(
            rotulo: _estado == null
                ? 'Cidade (escolha o estado primeiro)'
                : 'Cidade',
            icone: Icons.location_city_outlined,
            habilitado: _podeEditar && _estado != null,
            opcoes: opcoesCidades,
            valor: _cidade,
            aoEscolher: (c) => setState(() => _cidade = c),
            aoLimpar: () => setState(() => _cidade = null),
          ),
          CampoTexto(
            controlador: _observacoes,
            rotulo: 'Observações',
            icone: Icons.notes_outlined,
            linhas: 3,
            habilitado: _podeEditar,
          ),
          if (_podeEditar)
            FilledButton(onPressed: _salvar, child: const Text('Salvar'))
          else
            const Text(
                'Somente administrador e atendente podem editar clientes.'),
        ],
      ),
    );
  }
}
