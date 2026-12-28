import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/providers.dart';
import 'auth_ui.dart';
import 'senha_regras.dart';

/// Cada usuário altera a própria senha: informa a atual e escolhe a nova.
class AlterarSenhaPage extends ConsumerStatefulWidget {
  const AlterarSenhaPage({super.key});

  @override
  ConsumerState<AlterarSenhaPage> createState() => _AlterarSenhaPageState();
}

class _AlterarSenhaPageState extends ConsumerState<AlterarSenhaPage> {
  final _form = GlobalKey<FormState>();
  final _atual = TextEditingController();
  final _nova = TextEditingController();
  final _confirma = TextEditingController();
  bool _carregando = false;
  String? _erro;

  @override
  void dispose() {
    _atual.dispose();
    _nova.dispose();
    _confirma.dispose();
    super.dispose();
  }

  Future<void> _salvar() async {
    if (!_form.currentState!.validate()) return;
    final auth = ref.read(supabaseProvider).auth;
    final email = auth.currentUser?.email;
    final messenger = ScaffoldMessenger.of(context);
    if (email == null) {
      setState(() => _erro = 'Sessão expirada. Entre novamente.');
      return;
    }
    setState(() {
      _carregando = true;
      _erro = null;
    });

    // 1) confere a senha atual
    try {
      await auth.signInWithPassword(email: email, password: _atual.text);
    } on AuthException catch (e) {
      final m = e.message.toLowerCase();
      if (mounted) {
        setState(() {
          _carregando = false;
          _erro = m.contains('invalid login')
              ? 'A senha atual está incorreta.'
              : mensagemErroAuth(e);
        });
      }
      return;
    } catch (e) {
      if (mounted) {
        setState(() {
          _carregando = false;
          _erro = mensagemErroAuth(e);
        });
      }
      return;
    }

    // 2) grava a nova
    try {
      await auth.updateUser(UserAttributes(password: _nova.text));
      messenger.showSnackBar(
          const SnackBar(content: Text('Senha alterada com sucesso.')));
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      if (mounted) {
        final m = e is AuthException ? e.message.toLowerCase() : '';
        setState(() {
          _carregando = false;
          _erro = m.contains('different from the old')
              ? 'A nova senha deve ser diferente da atual.'
              : mensagemErroAuth(e);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Alterar senha')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: Form(
            autovalidateMode: AutovalidateMode.onUserInteractionIfError,
            key: _form,
            child: ListView(
              padding: const EdgeInsets.all(20),
              children: [
                CampoAuth(
                  controlador: _atual,
                  rotulo: 'Senha atual',
                  icone: Icons.lock_outline,
                  senha: true,
                  acao: TextInputAction.next,
                  validador: (v) =>
                      (v == null || v.isEmpty) ? 'Informe a senha atual' : null,
                ),
                CampoAuth(
                  controlador: _nova,
                  rotulo: 'Nova senha',
                  icone: Icons.lock_reset,
                  senha: true,
                  dica: 'Mínimo de $senhaMinima caracteres',
                  acao: TextInputAction.next,
                  validador: (v) {
                    final erro = validarNovaSenha(v);
                    if (erro != null) return erro;
                    if (v == _atual.text) {
                      return 'A nova senha deve ser diferente da atual';
                    }
                    return null;
                  },
                ),
                CampoAuth(
                  controlador: _confirma,
                  rotulo: 'Repita a nova senha',
                  icone: Icons.lock_reset,
                  senha: true,
                  acao: TextInputAction.done,
                  aoEnviar: _salvar,
                  validador: (v) => validarConfirmacao(v, _nova.text),
                ),
                if (_erro != null) AvisoErro(_erro!),
                const SizedBox(height: 4),
                BotaoPrincipal(
                    texto: 'Alterar senha',
                    carregando: _carregando,
                    aoPressionar: _salvar),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
