/// Regras de senha usadas ao alterar ou redefinir (mesmo mínimo do servidor).
const senhaMinima = 8;

String? validarNovaSenha(String? v) {
  if (v == null || v.isEmpty) return 'Informe a nova senha';
  if (v.length < senhaMinima) {
    return 'Use pelo menos $senhaMinima caracteres';
  }
  return null;
}

String? validarConfirmacao(String? v, String nova) {
  if (v == null || v.isEmpty) return 'Repita a nova senha';
  if (v != nova) return 'As senhas não são iguais';
  return null;
}
