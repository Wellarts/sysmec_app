/// Registro vindo do servidor (ou gravado localmente) como mapa JSON.
typedef Json = Map<String, dynamic>;

/// Os campos de [agora] que ficaram diferentes de [antes]. Os formulários enviam
/// só isto: o que outra pessoa mudou nos demais campos não se perde.
Json camposAlterados(Json antes, Json agora) => {
      for (final e in agora.entries)
        if (antes[e.key] != e.value) e.key: e.value
    };

extension JsonX on Json {
  String str(String chave, [String padrao = '']) {
    final v = this[chave];
    return v == null ? padrao : v.toString();
  }

  String? strN(String chave) {
    final v = this[chave];
    if (v == null) return null;
    final s = v.toString();
    return s.isEmpty ? null : s;
  }

  int inteiro(String chave) {
    final v = this[chave];
    if (v is num) return v.round();
    if (v is String) {
      return int.tryParse(v) ?? (double.tryParse(v)?.round() ?? 0);
    }
    return 0;
  }

  double decimal(String chave) {
    final v = this[chave];
    if (v is num) return v.toDouble();
    if (v is String) return double.tryParse(v) ?? 0;
    return 0;
  }

  bool flag(String chave) => this[chave] == true;

  DateTime? data(String chave) {
    final v = this[chave];
    return v is String ? DateTime.tryParse(v) : null;
  }
}

/// Mapa id -> registro.
Map<String, Json> porId(Iterable<Json>? lista) => {
      for (final j in lista ?? const <Json>[]) j.str('id'): j,
    };

String? vazioParaNulo(String? valor) {
  final t = valor?.trim();
  return (t == null || t.isEmpty) ? null : t;
}
