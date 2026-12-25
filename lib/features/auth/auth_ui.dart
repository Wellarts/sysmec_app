import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../app/tema.dart';
import '../../core/ui/logo.dart';
import '../../core/util/erros.dart';
import '../../core/util/versao.dart';

/// Moldura das telas de acesso: fundo em degradê, marca no topo e um cartão
/// branco com o formulário. Serve para login e cadastro.
class AuthShell extends StatelessWidget {
  const AuthShell({
    super.key,
    required this.titulo,
    required this.subtitulo,
    required this.child,
    this.mostrarVoltar = false,
  });

  final String titulo;
  final String subtitulo;
  final Widget child;
  final bool mostrarVoltar;

  @override
  Widget build(BuildContext context) {
    final esquema = Theme.of(context).colorScheme;
    return Scaffold(
      body: Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: esquema.brightness == Brightness.dark
                ? const [Color(0xFF101828), Color(0xFF030712)]
                : [
                    esquema.primary,
                    Color.alphaBlend(
                        Colors.black.withAlpha(90), esquema.primary),
                  ],
          ),
        ),
        child: SafeArea(
          child: Stack(
            children: [
              Center(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(20, 24, 20, 24),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 440),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const _Marca(),
                        const SizedBox(height: 24),
                        Card(
                          elevation: 6,
                          margin: EdgeInsets.zero,
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(28)),
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(24, 28, 24, 24),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Text(titulo,
                                    style: Theme.of(context)
                                        .textTheme
                                        .headlineSmall
                                        ?.copyWith(fontWeight: FontWeight.w700)),
                                const SizedBox(height: 4),
                                Text(subtitulo,
                                    style: Theme.of(context)
                                        .textTheme
                                        .bodyMedium
                                        ?.copyWith(
                                            color: esquema.onSurfaceVariant)),
                                const SizedBox(height: 24),
                                child,
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 16),
                        const TextoVersao(cor: Colors.white70),
                      ],
                    ),
                  ),
                ),
              ),
              if (mostrarVoltar)
                Positioned(
                  left: 8,
                  top: 4,
                  child: IconButton(
                    color: Colors.white,
                    tooltip: 'Voltar',
                    icon: const Icon(Icons.arrow_back),
                    onPressed: () => Navigator.of(context).maybePop(),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Marca extends StatelessWidget {
  const _Marca();

  @override
  Widget build(BuildContext context) {
    final escuro = Theme.of(context).brightness == Brightness.dark;
    final cor = escuro ? Theme.of(context).colorScheme.primary : Colors.white;
    return Column(
      children: [
        DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(22),
            boxShadow: [
              BoxShadow(
                  color: Colors.black.withAlpha(70),
                  blurRadius: 18,
                  offset: const Offset(0, 8)),
            ],
          ),
          child: const LogoSysMec(tamanho: 84),
        ),
        const SizedBox(height: 12),
        Text('SysMec',
            style: TextStyle(
                color: cor,
                fontSize: 30,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.5)),
        const SizedBox(height: 2),
        Text('Gestão para oficinas',
            style: TextStyle(color: cor.withAlpha(220))),
      ],
    );
  }
}

/// Campo de texto das telas de acesso (com opção de ocultar a senha).
class CampoAuth extends StatefulWidget {
  const CampoAuth({
    super.key,
    required this.controlador,
    required this.rotulo,
    required this.icone,
    this.senha = false,
    this.teclado,
    this.validador,
    this.autofill,
    this.capitalizacao = TextCapitalization.none,
    this.acao,
    this.aoEnviar,
    this.dica,
  });

  final TextEditingController controlador;
  final String rotulo;
  final IconData icone;
  final bool senha;
  final TextInputType? teclado;
  final String? Function(String?)? validador;
  final Iterable<String>? autofill;
  final TextCapitalization capitalizacao;
  final TextInputAction? acao;
  final VoidCallback? aoEnviar;
  final String? dica;

  @override
  State<CampoAuth> createState() => _CampoAuthState();
}

class _CampoAuthState extends State<CampoAuth> {
  bool _oculta = true;

  @override
  Widget build(BuildContext context) {
    final deco = decoracaoCampo(context, widget.rotulo,
        icone: widget.icone, dica: widget.dica);
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: TextFormField(
        controller: widget.controlador,
        obscureText: widget.senha && _oculta,
        keyboardType: widget.teclado,
        textCapitalization: widget.capitalizacao,
        textInputAction: widget.acao,
        autofillHints: widget.autofill,
        validator: widget.validador,
        onFieldSubmitted: widget.aoEnviar == null ? null : (_) => widget.aoEnviar!(),
        decoration: widget.senha
            ? deco.copyWith(
                suffixIcon: IconButton(
                  tooltip: _oculta ? 'Mostrar senha' : 'Ocultar senha',
                  icon: Icon(_oculta
                      ? Icons.visibility_outlined
                      : Icons.visibility_off_outlined),
                  onPressed: () => setState(() => _oculta = !_oculta),
                ),
              )
            : deco,
      ),
    );
  }
}

/// Mensagem de erro do cadastro/login, num cartão vermelho discreto.
class AvisoErro extends StatelessWidget {
  const AvisoErro(this.mensagem, {super.key, this.info = false});

  final String mensagem;
  final bool info;

  @override
  Widget build(BuildContext context) {
    final esquema = Theme.of(context).colorScheme;
    final fundo = info ? esquema.primaryContainer : esquema.errorContainer;
    final texto = info ? esquema.onPrimaryContainer : esquema.onErrorContainer;
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
          color: fundo, borderRadius: BorderRadius.circular(12)),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(info ? Icons.info_outline : Icons.error_outline,
              size: 20, color: texto),
          const SizedBox(width: 8),
          Expanded(child: Text(mensagem, style: TextStyle(color: texto))),
        ],
      ),
    );
  }
}

/// Botão principal com indicador de carregamento.
class BotaoPrincipal extends StatelessWidget {
  const BotaoPrincipal(
      {super.key,
      required this.texto,
      required this.carregando,
      required this.aoPressionar});

  final String texto;
  final bool carregando;
  final VoidCallback aoPressionar;

  @override
  Widget build(BuildContext context) {
    return FilledButton(
      onPressed: carregando ? null : aoPressionar,
      child: carregando
          ? const SizedBox(
              height: 22,
              width: 22,
              child: CircularProgressIndicator(strokeWidth: 2.5))
          : Text(texto),
    );
  }
}

/// Traduz erros de autenticação e de rede para mensagens claras.
String mensagemErroAuth(Object erro) {
  if (erro is AuthRetryableFetchException) {
    return 'Não foi possível conectar. Verifique a internet.';
  }
  if (erro is AuthException) {
    final m = erro.message.toLowerCase();
    if (m.contains('invalid login')) return 'E-mail ou senha incorretos.';
    if (m.contains('email not confirmed')) {
      return 'Confirme o seu e-mail (veja a caixa de entrada) antes de entrar.';
    }
    if (m.contains('already registered') || m.contains('already been registered')) {
      return 'Este e-mail já tem cadastro. Volte e use "Entrar".';
    }
    if (m.contains('password') && m.contains('characters')) {
      return 'A senha precisa ter pelo menos 6 caracteres.';
    }
    if (m.contains('different from the old')) {
      return 'A nova senha deve ser diferente da atual.';
    }
    if (m.contains('weak') || m.contains('pwned') || m.contains('leaked')) {
      return 'Esta senha é fácil de adivinhar. Escolha outra.';
    }
    if (m.contains('expired') || m.contains('invalid') && m.contains('token')) {
      return 'Código inválido ou vencido. Peça um novo código.';
    }
    if (m.contains('email') && m.contains('invalid')) {
      return 'E-mail inválido. Confira o endereço.';
    }
    if (m.contains('user not found')) return 'Usuário não encontrado.';
    if (m.contains('session')) {
      return 'Sua sessão expirou. Entre de novo.';
    }
    if (m.contains('rate limit') || m.contains('security purposes')) {
      return 'Muitas tentativas. Aguarde alguns minutos e tente de novo.';
    }
    return 'Não foi possível concluir. Tente de novo em alguns minutos.';
  }
  if (erro is PostgrestException) return mensagemServidor(erro);
  return 'Não foi possível conectar. Verifique a internet.';
}

/// Aceita o código puro ou o link do convite e devolve só o código.
String extrairCodigoConvite(String texto) {
  final t = texto.trim();
  final uri = Uri.tryParse(t);
  if (uri != null && uri.hasScheme) {
    final param = uri.queryParameters['codigo'] ?? uri.queryParameters['convite'];
    if (param != null && param.isNotEmpty) return param.trim();
    final partes = uri.pathSegments.where((s) => s.isNotEmpty).toList();
    if (partes.isNotEmpty) return partes.last.trim();
  }
  return t;
}

bool emailValido(String valor) =>
    RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(valor.trim());
