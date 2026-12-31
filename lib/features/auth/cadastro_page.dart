import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/config/env.dart';
import '../../core/providers.dart';
import '../../core/ui/politica_privacidade.dart';
import '../../core/ui/seletor.dart';
import 'auth_ui.dart';
import 'cadastro_situacao.dart';
import 'redefinir_senha_page.dart';

/// Formulário de criação de conta.
///
/// Dono da oficina: informa o nome da oficina (vira administrador).
/// Mecânico ou atendente: informa o código do convite recebido do
/// administrador. Os dados da oficina/convite vão junto no cadastro e a tela
/// seguinte ([OnboardingPage]) conclui sozinha, mesmo que o e-mail precise ser
/// confirmado antes do primeiro acesso.
class CadastroPage extends ConsumerStatefulWidget {
  const CadastroPage({super.key});

  @override
  ConsumerState<CadastroPage> createState() => _CadastroPageState();
}

class _CadastroPageState extends ConsumerState<CadastroPage> {
  final _form = GlobalKey<FormState>();
  final _nome = TextEditingController();
  final _email = TextEditingController();
  final _senha = TextEditingController();
  final _confirmar = TextEditingController();
  final _oficina = TextEditingController();
  final _codigo = TextEditingController();
  bool _dono = true;
  bool _carregando = false;
  String? _erro;
  String? _confirmacaoEmail;

  @override
  void dispose() {
    for (final c in [_nome, _email, _senha, _confirmar, _oficina, _codigo]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _criarConta() async {
    if (!_form.currentState!.validate()) return;
    setState(() {
      _carregando = true;
      _erro = null;
    });
    try {
      final cadastro = <String, dynamic>{
        'tipo': _dono ? 'dono' : 'convite',
        'nome': _nome.text.trim(),
        if (_dono) 'oficina': _oficina.text.trim(),
        if (!_dono) 'codigo': _codigo.text.trim(),
      };
      final auth = ref.read(supabaseProvider).auth;
      final email = _email.text.trim();
      final resposta = await auth.signUp(
            email: email,
            password: _senha.text,
            data: {'cadastro': cadastro},
            emailRedirectTo: Env.urlConfirmacao,
          );
      if (!mounted) return;
      switch (situacaoDoCadastro(resposta)) {
        case SituacaoCadastro.entrou:
          // Já entrou: o AuthGate mostra a conclusão do cadastro.
          Navigator.of(context).popUntil((r) => r.isFirst);
        case SituacaoCadastro.confirmarEmail:
          setState(() => _confirmacaoEmail = email);
        case SituacaoCadastro.jaExiste:
          setState(() => _erro = 'Este e-mail já tem cadastro. Volte e use '
              '"Entrar" ou "Esqueci a senha".');
        case SituacaoCadastro.cadastroAntigo:
          // Com o código do e-mail, os dados de agora substituem os antigos.
          await auth.resetPasswordForEmail(email);
          if (!mounted) return;
          await Navigator.of(context).push(MaterialPageRoute<void>(
              builder: (_) => RedefinirSenhaPage(
                  email: email, senha: _senha.text, cadastro: cadastro)));
      }
    } catch (e) {
      if (mounted) setState(() => _erro = mensagemErroAuth(e));
    } finally {
      if (mounted) setState(() => _carregando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_confirmacaoEmail != null) return _construirConfirmacao(context);

    return AuthShell(
      mostrarVoltar: true,
      titulo: 'Criar conta',
      subtitulo: _dono
          ? 'Cadastre a sua oficina e comece a usar.'
          : 'Use o convite que o administrador da oficina enviou.',
      child: Form(
        autovalidateMode: AutovalidateMode.onUserInteractionIfError,
        key: _form,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SegmentedButton<bool>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(
                    value: true,
                    icon: Icon(Icons.storefront_outlined),
                    label: RotuloSeletor('Sou o dono')),
                ButtonSegment(
                    value: false,
                    icon: Icon(Icons.badge_outlined),
                    label: RotuloSeletor('Tenho convite')),
              ],
              selected: {_dono},
              onSelectionChanged: _carregando
                  ? null
                  : (v) => setState(() {
                        _dono = v.first;
                        _erro = null;
                      }),
            ),
            const SizedBox(height: 6),
            Padding(
              padding: const EdgeInsets.only(bottom: 18, top: 6),
              child: Text(
                _dono
                    ? 'Você será o administrador da oficina.'
                    : 'Para mecânicos e atendentes. A sua função já vem definida no convite.',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant),
              ),
            ),
            CampoAuth(
              controlador: _nome,
              rotulo: 'Seu nome',
              icone: Icons.person_outline,
              capitalizacao: TextCapitalization.words,
              autofill: const [AutofillHints.name],
              acao: TextInputAction.next,
              validador: (v) => (v == null || v.trim().length < 2)
                  ? 'Informe o seu nome'
                  : null,
            ),
            if (_dono)
              CampoAuth(
                controlador: _oficina,
                rotulo: 'Nome da oficina',
                icone: Icons.store_mall_directory_outlined,
                capitalizacao: TextCapitalization.words,
                acao: TextInputAction.next,
                validador: (v) => (v == null || v.trim().isEmpty)
                    ? 'Informe o nome da oficina'
                    : null,
              )
            else
              CampoAuth(
                controlador: _codigo,
                rotulo: 'Código do convite',
                icone: Icons.vpn_key_outlined,
                acao: TextInputAction.next,
                validador: (v) => (v == null || v.trim().isEmpty)
                    ? 'Informe o código do convite'
                    : null,
              ),
            CampoAuth(
              controlador: _email,
              rotulo: 'E-mail',
              icone: Icons.mail_outline,
              teclado: TextInputType.emailAddress,
              autofill: const [AutofillHints.newUsername],
              acao: TextInputAction.next,
              validador: (v) =>
                  emailValido(v ?? '') ? null : 'Informe um e-mail válido',
            ),
            CampoAuth(
              controlador: _senha,
              rotulo: 'Senha',
              icone: Icons.lock_outline,
              senha: true,
              autofill: const [AutofillHints.newPassword],
              acao: TextInputAction.next,
              dica: 'Mínimo de 6 caracteres',
              validador: (v) => (v == null || v.length < 6)
                  ? 'A senha precisa ter pelo menos 6 caracteres'
                  : null,
            ),
            CampoAuth(
              controlador: _confirmar,
              rotulo: 'Confirmar senha',
              icone: Icons.lock_reset_outlined,
              senha: true,
              acao: TextInputAction.done,
              aoEnviar: _criarConta,
              validador: (v) =>
                  v == _senha.text ? null : 'As senhas não são iguais',
            ),
            if (_erro != null) AvisoErro(_erro!),
            const SizedBox(height: 4),
            BotaoPrincipal(
                texto: _dono ? 'Criar conta e oficina' : 'Criar conta',
                carregando: _carregando,
                aoPressionar: _criarConta),
            const SizedBox(height: 12),
            Wrap(
              alignment: WrapAlignment.center,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text('Já tem conta?',
                    style: Theme.of(context).textTheme.bodyMedium),
                TextButton(
                  onPressed: _carregando
                      ? null
                      : () => Navigator.of(context).maybePop(),
                  child: const Text('Entrar'),
                ),
              ],
            ),
            const LinkPrivacidade(),
          ],
        ),
      ),
    );
  }

  Widget _construirConfirmacao(BuildContext context) {
    final esquema = Theme.of(context).colorScheme;
    return AuthShell(
      titulo: 'Confirme o seu e-mail',
      subtitulo: 'Falta só um passo.',
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Icon(Icons.mark_email_read_outlined,
              size: 56, color: esquema.primary),
          const SizedBox(height: 16),
          Text(
            'Enviamos um link de confirmação para $_confirmacaoEmail. '
            'Depois de confirmar, volte aqui e entre com o seu e-mail e senha: '
            'a ${_dono ? 'oficina' : 'conta'} será configurada automaticamente.',
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 24),
          FilledButton(
            onPressed: () => Navigator.of(context).popUntil((r) => r.isFirst),
            child: const Text('Ir para o login'),
          ),
        ],
      ),
    );
  }
}
