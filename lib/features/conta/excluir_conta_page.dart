import 'package:drift/drift.dart' show OrderingTerm;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/data/armazem.dart';
import '../../core/data/consultas.dart';
import '../../core/providers.dart';
import '../../core/sync/sync_providers.dart';
import '../../core/ui/campos.dart';
import '../../core/ui/cartao.dart';
import '../../core/ui/politica_privacidade.dart';
import '../../core/util/erros.dart';
import '../../core/util/exclusao.dart';
import '../../core/util/json.dart';
import '../auth/auth_ui.dart';
import '../auth/perfil.dart';

/// Exclusão pedida pelo próprio usuário (migração 034). O administrador marca a
/// exclusão da oficina, que acontece 7 dias depois; qualquer pessoa exclui só o
/// próprio acesso, na hora. Precisa de internet.
class ExcluirContaPage extends ConsumerStatefulWidget {
  const ExcluirContaPage({super.key, required this.perfil});

  /// null = a conta ainda não tem oficina.
  final Perfil? perfil;

  @override
  ConsumerState<ExcluirContaPage> createState() => _ExcluirContaPageState();
}

class _ExcluirContaPageState extends ConsumerState<ExcluirContaPage> {
  final _formOficina = GlobalKey<FormState>();
  final _formAcesso = GlobalKey<FormState>();
  final _nome = TextEditingController();
  final _senhaOficina = TextEditingController();
  final _senhaAcesso = TextEditingController();
  bool _ocupado = false;
  String? _erroOficina;
  String? _erroAcesso;

  /// Resposta do servidor, enquanto a sincronização não a traz.
  ({DateTime? em})? _resposta;

  @override
  void dispose() {
    _nome.dispose();
    _senhaOficina.dispose();
    _senhaAcesso.dispose();
    super.dispose();
  }

  /// Chama o servidor. Devolve a mensagem de erro, ou null se deu certo.
  Future<String?> _servidor(Future<void> Function(SupabaseClient) acao) async {
    setState(() => _ocupado = true);
    try {
      await acao(ref.read(supabaseProvider));
      return null;
    } on PostgrestException catch (e) {
      return mensagemServidor(e);
    } catch (_) {
      return 'Não foi possível conectar. Verifique a internet e tente de novo.';
    } finally {
      if (mounted) setState(() => _ocupado = false);
    }
  }

  Future<void> _pedirOficina() async {
    if (!_formOficina.currentState!.validate()) return;
    if (!await confirmar(context,
        titulo: 'Excluir a oficina inteira?',
        mensagem: 'Em 7 dias, todos os dados da oficina e o acesso de toda a '
            'equipe serão apagados. Depois disso, não há como recuperar.',
        confirmacao: 'Marcar exclusão')) {
      return;
    }
    DateTime? em;
    final erro = await _servidor((s) async {
      final r = await s.rpc('solicitar_exclusao_oficina', params: {
        'p_senha': _senhaOficina.text,
        'p_nome_oficina': _nome.text,
      });
      em = DateTime.parse(r as String).toLocal();
    });
    if (!mounted) return;
    setState(() {
      _erroOficina = erro;
      if (erro == null) {
        _resposta = (em: em);
        _senhaOficina.clear();
        _nome.clear();
      }
    });
    if (erro == null) ref.read(syncEngineProvider).sincronizar();
  }

  Future<void> _cancelar() async {
    final erro =
        await _servidor((s) => s.rpc<void>('cancelar_exclusao_oficina'));
    if (!mounted) return;
    setState(() {
      _erroOficina = erro;
      if (erro == null) _resposta = (em: null);
    });
    if (erro == null) {
      avisar(context, 'Exclusão cancelada. Nada foi apagado.');
      ref.read(syncEngineProvider).sincronizar();
    }
  }

  Future<void> _excluirAcesso() async {
    if (!_formAcesso.currentState!.validate()) return;
    final db = ref.read(databaseProvider);
    final auth = ref.read(supabaseProvider).auth;
    final pendentes = await (db.select(db.syncOutbox)
          ..where((o) => o.status.equals('pendente'))
          ..orderBy([(o) => OrderingTerm.asc(o.id)]))
        .get();
    if (!mounted) return;
    final aviso = pendentes.isEmpty
        ? ''
        : ' Há ${pendentes.length} alteração(ões) ainda não enviadas neste '
            'aparelho, que serão perdidas.';
    if (!await confirmar(context,
        titulo: 'Excluir o seu acesso agora?',
        mensagem: 'O seu login será apagado e não há como desfazer.$aviso',
        confirmacao: 'Excluir meu acesso')) {
      return;
    }
    final erro = await _servidor((s) => s.rpc<void>('excluir_minha_conta',
        params: {'p_senha': _senhaAcesso.text}));
    if (erro != null) {
      if (mounted) setState(() => _erroAcesso = erro);
      return;
    }
    await db.limparTudo();
    // A conta já não existe no servidor: basta encerrar a sessão no aparelho.
    await auth.signOut(scope: SignOutScope.local).catchError((_) {});
  }

  Widget _senha(TextEditingController controlador) => CampoAuth(
        controlador: controlador,
        rotulo: 'Sua senha',
        icone: Icons.lock_outline,
        senha: true,
        acao: TextInputAction.done,
        validador: (v) =>
            (v == null || v.isEmpty) ? 'Informe a sua senha' : null,
      );

  ButtonStyle get _perigo {
    final cores = Theme.of(context).colorScheme;
    return FilledButton.styleFrom(
        backgroundColor: cores.error, foregroundColor: cores.onError);
  }

  Widget _cartao(String titulo, List<Widget> filhos) => Cartao(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(titulo,
                style: Theme.of(context)
                    .textTheme
                    .titleMedium
                    ?.copyWith(fontWeight: FontWeight.w600)),
            const SizedBox(height: 8),
            ...filhos,
          ],
        ),
      );

  Widget _oficinaMarcada(DateTime em) => _cartao('Exclusão marcada', [
        Text(avisoExclusao(em, DateTime.now())),
        const SizedBox(height: 8),
        const Text('Até lá, o app funciona normalmente e qualquer administrador '
            'pode cancelar.'),
        const SizedBox(height: 16),
        if (_erroOficina != null) AvisoErro(_erroOficina!),
        FilledButton(
          onPressed: _ocupado || !em.isAfter(DateTime.now()) ? null : _cancelar,
          child: const Text('Cancelar a exclusão'),
        ),
      ]);

  Widget _oficinaPedido(String nome) => Form(
        key: _formOficina,
        autovalidateMode: AutovalidateMode.onUserInteractionIfError,
        child: _cartao('Excluir a oficina e todos os dados', [
          const Text('Apaga clientes, veículos, OS, agenda, peças, vendas, '
              'caixa, comissões e fotos, além do acesso de toda a equipe.'),
          const SizedBox(height: 8),
          const Text('A exclusão acontece 7 dias depois do pedido. Até lá, o app '
              'funciona normalmente e você pode cancelar. Depois, não há como '
              'recuperar.'),
          const SizedBox(height: 16),
          if (nome.isNotEmpty) ...[
            Text('Para confirmar, digite: $nome'),
            const SizedBox(height: 12),
          ],
          CampoTexto(
            controlador: _nome,
            rotulo: 'Digite o nome da oficina',
            obrigatorio: true,
            // Sem o nome no aparelho, quem confere é só o servidor.
            validador: (v) => nome.isEmpty ||
                    v!.trim().toLowerCase() == nome.trim().toLowerCase()
                ? null
                : 'O nome não confere: $nome',
          ),
          _senha(_senhaOficina),
          if (_erroOficina != null) AvisoErro(_erroOficina!),
          FilledButton(
            style: _perigo,
            onPressed: _ocupado ? null : _pedirOficina,
            child: const Text('Excluir a oficina'),
          ),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final perfil = widget.perfil;
    final admin = perfil?.funcao == Funcao.admin;
    final outroAdmin = !admin ||
        lerTabela(ref, 'usuarios').any((u) =>
            u.str('id') != perfil!.id &&
            u.str('funcao') == 'admin' &&
            u.flag('ativo'));
    final resposta = _resposta;
    final em = !admin
        ? null
        : resposta != null
            ? resposta.em
            : exclusaoMarcada(lerTabela(ref, 'exclusoes_oficina'));

    return Scaffold(
      appBar: AppBar(title: const Text('Excluir conta')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              if (admin) ...[
                em != null
                    ? _oficinaMarcada(em)
                    : _oficinaPedido(lerOficina(ref)?.str('nome') ?? ''),
                const SizedBox(height: 16),
              ],
              if (!outroAdmin)
                _cartao('Excluir só o meu acesso', [
                  const Text('Você é o único administrador. Para sair sem '
                      'excluir a oficina, torne outra pessoa administradora em '
                      '"Mecânicos e usuários".'),
                ])
              else
                Form(
                  key: _formAcesso,
                  autovalidateMode: AutovalidateMode.onUserInteractionIfError,
                  child: _cartao(
                      perfil == null
                          ? 'Excluir a minha conta'
                          : 'Excluir só o meu acesso',
                      [
                        Text(perfil == null
                            ? 'Apaga o seu login agora. Não há como desfazer.'
                            : 'Apaga agora o seu login, com nome e e-mail. O que '
                                'você registrou, e o cadastro de mecânico, se '
                                'houver, continuam na oficina. Não há como '
                                'desfazer.'),
                        const SizedBox(height: 16),
                        _senha(_senhaAcesso),
                        if (_erroAcesso != null) AvisoErro(_erroAcesso!),
                        FilledButton(
                          style: _perigo,
                          onPressed: _ocupado ? null : _excluirAcesso,
                          child: const Text('Excluir meu acesso'),
                        ),
                      ]),
                ),
              const SizedBox(height: 8),
              const LinkPrivacidade(),
            ],
          ),
        ),
      ),
    );
  }
}
