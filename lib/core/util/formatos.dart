// Formatação e leitura de valores (sem depender de pacotes de internacionalização).

String formatarMoeda(int centavos) {
  final negativo = centavos < 0;
  final absoluto = centavos.abs();
  final reais = (absoluto ~/ 100).toString();
  final resto = (absoluto % 100).toString().padLeft(2, '0');
  final grupos = StringBuffer();
  for (var i = 0; i < reais.length; i++) {
    if (i > 0 && (reais.length - i) % 3 == 0) grupos.write('.');
    grupos.write(reais[i]);
  }
  return '${negativo ? '-' : ''}R\$ $grupos,$resto';
}

/// Lê "12", "12,5", "1.234,56" ou "R$ 12,34" e devolve centavos. null se inválido.
int? lerMoeda(String texto) {
  var t = texto.trim().replaceAll('R\$', '').replaceAll(' ', '');
  if (t.isEmpty) return null;
  if (t.contains(',')) {
    t = t.replaceAll('.', '').replaceAll(',', '.');
  } else if (RegExp(r'^\d{1,3}(\.\d{3})+$').hasMatch(t)) {
    t = t.replaceAll('.', '');
  }
  final v = double.tryParse(t);
  if (v == null || v < 0) return null;
  return (v * 100).round();
}

/// Quantidade positiva com até 3 casas decimais.
double? lerQuantidade(String texto) {
  final t = texto.trim().replaceAll(',', '.');
  if (t.isEmpty) return null;
  final v = double.tryParse(t);
  if (v == null || v <= 0) return null;
  return (v * 1000).round() / 1000;
}

/// Número qualquer (aceita negativo), com até 3 casas.
double? lerNumeroComSinal(String texto) {
  final t = texto.trim().replaceAll(',', '.');
  if (t.isEmpty) return null;
  final v = double.tryParse(t);
  if (v == null) return null;
  return (v * 1000).round() / 1000;
}

/// Quilometragem ou horas de uso, zero ou mais. Aceita "45.000" e "45000,5".
double? lerMedidor(String texto) {
  var t = texto.trim();
  if (RegExp(r'^\d{1,3}(\.\d{3})+(,\d+)?$').hasMatch(t)) {
    t = t.replaceAll('.', '');
  }
  final v = lerNumeroComSinal(t);
  return v == null || v < 0 ? null : v;
}

/// Percentual entre 0 e 100.
double? lerPercentual(String texto) {
  final t = texto.trim().replaceAll(',', '.').replaceAll('%', '');
  if (t.isEmpty) return null;
  final v = double.tryParse(t);
  if (v == null || v < 0 || v > 100) return null;
  return (v * 100).round() / 100;
}

String formatarQuantidade(num quantidade) {
  final v = (quantidade * 1000).round() / 1000;
  if (v == v.truncateToDouble()) return v.toInt().toString();
  final s = v.toStringAsFixed(3).replaceFirst(RegExp(r'0+$'), '');
  return s.replaceAll('.', ',');
}

String formatarPercentual(num percentual) =>
    '${formatarQuantidade(percentual)}%';

String _dois(int n) => n.toString().padLeft(2, '0');

String formatarData(DateTime d) {
  final l = d.toLocal();
  return '${_dois(l.day)}/${_dois(l.month)}/${l.year}';
}

String formatarDataHora(DateTime d) {
  final l = d.toLocal();
  return '${formatarData(l)} ${_dois(l.hour)}:${_dois(l.minute)}';
}

String formatarDataIso(String? iso, {bool hora = false}) {
  final d = iso == null ? null : DateTime.tryParse(iso);
  if (d == null) return '-';
  return hora ? formatarDataHora(d) : formatarData(d);
}

/// yyyy-MM-dd, o formato de colunas `date` do banco.
String dataSql(DateTime d) => '${d.year}-${_dois(d.month)}-${_dois(d.day)}';
