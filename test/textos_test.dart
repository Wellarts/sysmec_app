import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:sysmec/core/util/erros.dart';
import 'package:sysmec/features/auth/auth_ui.dart';
import 'package:sysmec/features/parametros/textos_parametros.dart';

void main() {
  test('todo parâmetro do banco tem texto na tela, sem mostrar a chave', () {
    final sql = [
      for (final m in ['004_funcoes_e_parametros', '028_checklist_e_fotos'])
        File('supabase/migrations/$m.sql').readAsStringSync()
    ].join('\n');
    final linhas = RegExp(
            r"^\s*\('([a-z]+\.[a-z_]+)',\s*'\w+',\s*'(\w+)',\s*'[^']*',\s*(?:'\[(.*?)\]'|null)",
            multiLine: true)
        .allMatches(sql)
        .toList();
    expect(linhas.length, 28);
    for (final l in linhas) {
      final texto = textosParametros[l[1]];
      expect(texto, isNotNull, reason: l[1]);
      expect('${texto!.titulo} ${texto.explicacao}', isNot(contains('_')));
      if (l[2] == 'opcao') {
        final opcoes = l[3]!.replaceAll('"', '').split(',');
        expect(texto.opcoes.keys, containsAll(opcoes), reason: l[1]);
      }
    }
    expect(textosParametros.length, 28);
  });

  test('erros técnicos do servidor saem em português', () {
    String m(String? codigo, String texto) =>
        mensagemServidor(PostgrestException(message: texto, code: codigo));
    expect(m('P0001', 'Estoque insuficiente'), 'Estoque insuficiente');
    expect(m('P0001', 'Transição de status inválida: em_andamento -> entregue'),
        'Transição de status inválida: Em andamento → Entregue');
    expect(m('42501', 'permission denied for table x'),
        'Você não tem permissão para fazer isso.');
    expect(m('XX000', 'internal error'), isNot(contains('internal')));
    expect(mensagemErroAuth(const AuthException('Something unexpected')),
        startsWith('Não foi possível'));
  });

  testWidgets('calendário em português', (tester) async {
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('pt', 'BR'),
      supportedLocales: const [Locale('pt', 'BR')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () => showDatePicker(
              context: context,
              initialDate: DateTime(2026, 12, 25),
              firstDate: DateTime(2026),
              lastDate: DateTime(2027)),
          child: const Text('abrir'),
        ),
      ),
    ));
    await tester.tap(find.text('abrir'));
    await tester.pumpAndSettle();
    expect(find.text('Cancelar'), findsOneWidget);
    expect(find.text('dezembro de 2026'), findsOneWidget);
    expect(find.text('Cancel'), findsNothing);
  });
}
