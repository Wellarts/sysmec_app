import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/providers.dart';
import 'auth_ui.dart';
import 'senha_regras.dart';

/// "Esqueci a senha": o usuário digita o código recebido por e-mail e a nova senha.
class RedefinirSenhaPage extends ConsumerStatefulWidget {
  const RedefinirSenhaPage({super.key, required this.email});

  final String email;

  @override
  ConsumerState<RedefinirSenhaPage> createState() => _RedefinirSenhaPageState();
}

class _RedefinirSenhaPageState extends ConsumerState<RedefinirSenhaPage> {
  final _form = GlobalKey<FormState>();
  final _codigo = TextEditingController();
  final _nova = TextEditingController();
  final _confirma = TextEditingController();
  bool _carregando = false;
  bool _codigoConfirmado = false; // o código só vale uma vez
  String? _mensagem;
  bool _info = false;

  @override
  void dispose() {
    _codigo.dispose();
    _nova.dispose();
    _confirma.dispose();
    super.dispose();
  }

  Future<void> _reenviar() async {
    setState(() {
      _carregando = true;
      _mensagem = null;
    });
    try {
      await ref.read(supabaseProvider).auth.resetPasswordForEmail(widget.email);
      if (mounted) {
        setState(() {
          _codigoConfirmado = false;
          _mensagem = 'Enviamos um novo código para ${widget.email}.';
          _info = true;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _mensagem = mensagemErroAuth(e);
          _info = false;
        });
      }
    } finally {
      if (mounted) setState(() => _carregando = false);
    }
  }

  Future<void> _redefinir() async {
    if (!_form.currentState!.validate()) return;
    final auth = ref.read(supabaseProvider).auth;
    final messenger = ScaffoldMessenger.of(context);
    final navegador = Navigator.of(context);
    setState(() {
      _carregando = true;
      _mensagem = null;
    });
    try {
      if (!_codigoConfirmado) {
        await auth.verifyOTP(
          email: widget.email,
          token: _codigo.text.trim(),
          type: OtpType.recovery,
        );
        _codigoConfirmado = true;
      }
      await auth.updateUser(UserAttributes(password: _nova.text));
      // não deixa o usuário logado: ele entra de novo com a senha nova
      await ref.read(databaseProvider).limparTudo();
      await auth.signOut();
      messenger.showSnackBar(const SnackBar(
          content: Text('Senha redefinida. Entre com a nova senha.')));
      navegador.popUntil((r) => r.isFirst);
    } catch (e) {
      if (!mounted) return;
      final m = e is AuthException ? e.message.toLowerCase() : '';
      setState(() {
        _carregando = false;
        _info = false;
        if (m.contains('expired') || m.contains('invalid')) {
          _mensagem = _codigoConfirmado
              ? mensagemErroAuth(e)
              : 'Código inválido ou vencido. Confira os números ou peça um novo código.';
        } else if (m.contains('different from the old')) {
          _mensagem = 'A nova senha deve ser diferente da atual.';
        } else {
          _mensagem = mensagemErroAuth(e);
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return AuthShell(
      titulo: 'Redefinir senha',
      subtitulo:
          'Enviamos um código para ${widget.email}. Digite-o abaixo e escolha a nova senha.',
      mostrarVoltar: true,
      child: Form(
        autovalidateMode: AutovalidateMode.onUserInteractionIfError,
        key: _form,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (!_codigoConfirmado)
              CampoAuth(
                controlador: _codigo,
                rotulo: 'Código do e-mail',
                icone: Icons.pin_outlined,
                teclado: TextInputType.number,
                acao: TextInputAction.next,
                validador: (v) {
                  final n = (v ?? '').trim();
                  if (n.length < 6 || int.tryParse(n) == null) {
                    return 'Digite o código numérico do e-mail';
                  }
                  return null;
                },
              ),
            CampoAuth(
              controlador: _nova,
              rotulo: 'Nova senha',
              icone: Icons.lock_reset,
              senha: true,
              dica: 'Mínimo de $senhaMinima caracteres',
              acao: TextInputAction.next,
              validador: validarNovaSenha,
            ),
            CampoAuth(
              controlador: _confirma,
              rotulo: 'Repita a nova senha',
              icone: Icons.lock_reset,
              senha: true,
              acao: TextInputAction.done,
              aoEnviar: _redefinir,
              validador: (v) => validarConfirmacao(v, _nova.text),
            ),
            if (_mensagem != null) AvisoErro(_mensagem!, info: _info),
            const SizedBox(height: 4),
            BotaoPrincipal(
                texto: 'Redefinir senha',
                carregando: _carregando,
                aoPressionar: _redefinir),
            TextButton(
              onPressed: _carregando ? null : _reenviar,
              child: const Text('Reenviar código'),
            ),
          ],
        ),
      ),
    );
  }
}
