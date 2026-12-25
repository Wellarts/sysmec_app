import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Estados e municípios do Brasil (IBGE), guardados no próprio app: funciona
/// sem internet.
class Localidades {
  Localidades(this.estados, this.cidades);

  /// Cada estado: {'uf': 'PE', 'nome': 'Pernambuco'}.
  final List<Map<String, String>> estados;

  /// Cidades por sigla do estado, em ordem alfabética.
  final Map<String, List<String>> cidades;

  String nomeDoEstado(String uf) => estados
      .firstWhere((e) => e['uf'] == uf, orElse: () => {'nome': uf})['nome']!;

  List<String> cidadesDe(String? uf) => uf == null ? const [] : (cidades[uf] ?? const []);
}

final localidadesProvider = FutureProvider<Localidades>((ref) async {
  final bruto = await rootBundle.loadString('assets/dados/estados_cidades.json');
  final j = jsonDecode(bruto) as Map<String, dynamic>;
  return Localidades(
    [
      for (final e in j['estados'] as List)
        {
          'uf': (e as Map)['uf'] as String,
          'nome': e['nome'] as String,
        }
    ],
    {
      for (final e in (j['cidades'] as Map<String, dynamic>).entries)
        e.key: [for (final c in e.value as List) c as String]
    },
  );
});
