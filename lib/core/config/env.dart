/// Configuração injetada na compilação (veja o README):
/// flutter run --dart-define-from-file=env.json
///
/// A chave "publishable" é pública por desenho: a segurança dos dados está nas
/// regras de acesso (RLS) do banco. Nunca coloque a chave "service_role" no app.
class Env {
  static const supabaseUrl = String.fromEnvironment('SUPABASE_URL');
  static const supabaseKey = String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY');

  /// Página aberta quando a pessoa clica em "Confirmar e-mail". Precisa estar na
  /// lista de URLs permitidas do Supabase (Authentication > URL Configuration).
  /// Troque pelo seu endereço com --dart-define=URL_CONFIRMACAO=... se mudar.
  static const urlConfirmacao = String.fromEnvironment('URL_CONFIRMACAO',
      defaultValue: 'https://sysmec.wsys-app.com.br/confirmado.html');

  static void validar() {
    if (supabaseUrl.isEmpty || supabaseKey.isEmpty) {
      throw StateError(
        'Defina SUPABASE_URL e SUPABASE_PUBLISHABLE_KEY '
        '(flutter run --dart-define-from-file=env.json).',
      );
    }
  }
}
