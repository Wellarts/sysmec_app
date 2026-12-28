/// O mesmo produto pode ser lido com ou sem zeros à esquerda: o UPC-A tem 12
/// números, e alguns leitores o entregam como EAN-13, com um 0 na frente.
String _comparavel(String codigo) {
  final c = codigo.trim();
  return RegExp(r'^\d+$').hasMatch(c)
      ? c.replaceFirst(RegExp(r'^0+(?=\d)'), '')
      : c.toUpperCase();
}

/// Se os dois códigos de barras são do mesmo produto. Vazio nunca é igual.
bool mesmoCodigo(String? a, String? b) =>
    a != null &&
    b != null &&
    a.trim().isNotEmpty &&
    _comparavel(a) == _comparavel(b);
