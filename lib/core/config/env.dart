/// Configuração injetada na compilação (veja o README):
/// flutter run --dart-define-from-file=env.json
///
/// A chave "publishable" é pública por desenho: a segurança dos dados está nas
/// regras de acesso (RLS) do banco. Nunca coloque a chave "service_role" no app.
class Env {
  static const supabaseUrl = String.fromEnvironment('SUPABASE_URL');
  static const supabaseKey = String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY');

  static void validar() {
    if (supabaseUrl.isEmpty || supabaseKey.isEmpty) {
      throw StateError(
        'Defina SUPABASE_URL e SUPABASE_PUBLISHABLE_KEY '
        '(flutter run --dart-define-from-file=env.json).',
      );
    }
  }
}
