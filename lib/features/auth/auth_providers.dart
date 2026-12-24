import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/providers.dart';
import 'perfil.dart';

final authStateProvider = StreamProvider<AuthState>((ref) {
  return ref.watch(supabaseProvider).auth.onAuthStateChange;
});

/// Sessão atual (null = não logado). A sessão fica guardada no aparelho.
final sessionProvider = Provider<Session?>((ref) {
  ref.watch(authStateProvider);
  return ref.watch(supabaseProvider).auth.currentSession;
});

/// Só muda no login e no logout (a renovação do token não conta), para a tela
/// principal não ser recriada de hora em hora.
final usuarioIdProvider = Provider<String?>((ref) {
  ref.watch(authStateProvider);
  return ref.watch(supabaseProvider).auth.currentUser?.id;
});

/// Perfil do usuário: função e oficina. Sem linha em `usuarios` = ainda não
/// pertence a uma oficina (vai para o onboarding). Guarda cópia local para o
/// app abrir sem internet.
final perfilProvider = FutureProvider<Perfil?>((ref) async {
  final usuarioId = ref.watch(usuarioIdProvider);
  if (usuarioId == null) return null;
  final client = ref.watch(supabaseProvider);
  final db = ref.watch(databaseProvider);
  try {
    final linha = await client
        .from('usuarios')
        .select('id, oficina_id, nome, funcao')
        .eq('id', usuarioId)
        .maybeSingle();
    if (linha == null) {
      await db.removerPerfilCache();
      return null;
    }
    await db.salvarPerfilCache(jsonEncode(linha));
    return Perfil.fromJson(linha);
  } catch (_) {
    final cache = await db.lerPerfilCache();
    if (cache != null) {
      final perfil = Perfil.fromJson(jsonDecode(cache) as Map<String, dynamic>);
      if (perfil.id == usuarioId) return perfil;
    }
    rethrow;
  }
});
