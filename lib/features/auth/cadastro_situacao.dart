import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// O que aconteceu depois de pedir a criação da conta.
enum SituacaoCadastro {
  /// Conta criada e já conectada.
  entrou,

  /// Conta nova: falta abrir o link do e-mail.
  confirmarEmail,

  /// O e-mail já tem conta confirmada.
  jaExiste,

  /// Havia um cadastro começado e nunca confirmado. O servidor mantém a senha e
  /// os dados daquela vez e ignora os novos, sem avisar.
  cadastroAntigo,
}

SituacaoCadastro situacaoDoCadastro(AuthResponse resposta) {
  if (resposta.session != null) return SituacaoCadastro.entrou;
  final usuario = resposta.user;
  // Para conta já confirmada, o servidor devolve um usuário sem identidades.
  if (usuario?.identities?.isEmpty ?? false) return SituacaoCadastro.jaExiste;
  final criada = DateTime.tryParse(usuario?.createdAt ?? '');
  final enviada = DateTime.tryParse(usuario?.confirmationSentAt ?? '');
  // As duas datas são do servidor. Numa conta nova, a diferença é de instantes.
  if (criada != null &&
      enviada != null &&
      enviada.difference(criada) > const Duration(seconds: 10)) {
    return SituacaoCadastro.cadastroAntigo;
  }
  return SituacaoCadastro.confirmarEmail;
}

/// Ligado enquanto o código do e-mail é trocado pela senha nova. O servidor já
/// abre a sessão ao aceitar o código, mas o app só pode seguir depois que a
/// senha e os dados novos forem gravados (ver AuthGate).
final trocandoSenhaProvider = StateProvider<bool>((ref) => false);
