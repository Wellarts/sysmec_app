import 'package:drift/drift.dart' show OrderingTerm;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';

/// Sai da conta e apaga os dados locais. Avisa se houver alterações ainda não enviadas.
Future<void> sair(BuildContext context, WidgetRef ref) async {
  final db = ref.read(databaseProvider);
  final pendentes = await (db.select(db.syncOutbox)
        ..where((o) => o.status.equals('pendente'))
        ..orderBy([(o) => OrderingTerm.asc(o.id)]))
      .get();

  if (pendentes.isNotEmpty && context.mounted) {
    final confirmou = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Alterações não enviadas'),
        content: Text(
          'Há ${pendentes.length} alteração(ões) que ainda não foram enviadas ao servidor. '
          'Se você sair agora, elas serão perdidas.',
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancelar')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Sair mesmo assim')),
        ],
      ),
    );
    if (confirmou != true) return;
  }

  await db.limparTudo();
  await ref.read(supabaseProvider).auth.signOut();
}
