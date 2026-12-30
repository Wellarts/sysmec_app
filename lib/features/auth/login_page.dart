import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';
import 'auth_providers.dart';
import 'auth_ui.dart';
import 'cadastro_page.dart';
import 'redefinir_senha_page.dart';

/// Tela de acesso: só entrar. O cadastro fica em [CadastroPage].
class LoginPage extends ConsumerStatefulWidget {
  const LoginPage({super.key});

  @override
  ConsumerState<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends ConsumerState<LoginPage> {
  final _form = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _senha = TextEditingController();
  bool _carregando = false;
  String? _mensagem;
  bool _mensagemInfo = false;

  @override
  void dispose() {
    _email.dispose();
    _senha.dispose();
    super.dispose();
  }

  Future<void> _entrar() async {
    if (!_form.currentState!.validate()) return;
    ref.read(sessaoEncerradaProvider.notifier).state = false;
    setState(() {
      _carregando = true;
      _mensagem = null;
    });
    try {
      await ref.read(supabaseProvider).auth.signInWithPassword(
            email: _email.text.trim(),
            password: _senha.text,
          );
    } catch (e) {
      if (mounted) {
        setState(() {
          _mensagem = mensagemErroAuth(e);
          _mensagemInfo = false;
        });
      }
    } finally {
      if (mounted) setState(() => _carregando = false);
    }
  }

  Future<void> _esqueciSenha() async {
    final email = _email.text.trim();
    if (!emailValido(email)) {
      setState(() {
        _mensagem = 'Digite o seu e-mail acima e toque em "Esqueci a senha".';
        _mensagemInfo = false;
      });
      return;
    }
    setState(() {
      _carregando = true;
      _mensagem = null;
    });
    try {
      await ref.read(supabaseProvider).auth.resetPasswordForEmail(email);
      if (mounted) {
        await Navigator.of(context).push(MaterialPageRoute(
            builder: (_) => RedefinirSenhaPage(email: email)));
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _mensagem = mensagemErroAuth(e);
          _mensagemInfo = false;
        });
      }
    } finally {
      if (mounted) setState(() => _carregando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AuthShell(
      titulo: 'Bem-vindo de volta',
      subtitulo: 'Entre com o seu e-mail e senha.',
      child: Form(
        autovalidateMode: AutovalidateMode.onUserInteractionIfError,
        key: _form,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            CampoAuth(
              controlador: _email,
              rotulo: 'E-mail',
              icone: Icons.mail_outline,
              teclado: TextInputType.emailAddress,
              autofill: const [AutofillHints.email],
              acao: TextInputAction.next,
              validador: (v) =>
                  emailValido(v ?? '') ? null : 'Informe um e-mail válido',
            ),
            CampoAuth(
              controlador: _senha,
              rotulo: 'Senha',
              icone: Icons.lock_outline,
              senha: true,
              autofill: const [AutofillHints.password],
              acao: TextInputAction.done,
              aoEnviar: _entrar,
              validador: (v) =>
                  (v == null || v.isEmpty) ? 'Informe a senha' : null,
            ),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: _carregando ? null : _esqueciSenha,
                child: const Text('Esqueci a senha'),
              ),
            ),
            if (_mensagem != null)
              AvisoErro(_mensagem!, info: _mensagemInfo)
            else if (ref.watch(sessaoEncerradaProvider))
              const AvisoErro(
                  'Sua sessão foi encerrada. Entre de novo; se a sua senha foi '
                  'trocada, use a nova.',
                  info: true),
            const SizedBox(height: 4),
            BotaoPrincipal(
                texto: 'Entrar', carregando: _carregando, aoPressionar: _entrar),
            const SizedBox(height: 20),
            Wrap(
              alignment: WrapAlignment.center,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text('Ainda não tem conta?',
                    style: Theme.of(context).textTheme.bodyMedium),
                TextButton(
                  onPressed: _carregando
                      ? null
                      : () => Navigator.of(context).push(MaterialPageRoute(
                          builder: (_) => const CadastroPage())),
                  child: const Text('Criar conta'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
