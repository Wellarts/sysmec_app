import 'package:flutter/services.dart';

// Máscaras e validações de telefone, CPF/CNPJ, CEP e e-mail.

String apenasDigitos(String texto) => texto.replaceAll(RegExp(r'\D'), '');

/// Aplica a máscara de telefone: (11) 99999-9999 ou (11) 9999-9999.
String formatarTelefone(String texto) {
  var d = apenasDigitos(texto);
  if (d.length > 11) d = d.substring(0, 11);
  if (d.isEmpty) return '';
  final b = StringBuffer('(');
  b.write(d.substring(0, d.length < 2 ? d.length : 2));
  if (d.length < 2) return b.toString();
  b.write(') ');
  if (d.length <= 10) {
    // Fixo: (11) 9999-9999
    b.write(d.substring(2, d.length < 6 ? d.length : 6));
    if (d.length > 6) b.write('-${d.substring(6)}');
  } else {
    // Celular: (11) 99999-9999
    b.write(d.substring(2, 7));
    b.write('-${d.substring(7)}');
  }
  return b.toString();
}

/// CPF (000.000.000-00) até 11 dígitos; CNPJ (00.000.000/0000-00) acima disso.
String formatarCpfCnpj(String texto) {
  var d = apenasDigitos(texto);
  if (d.length > 14) d = d.substring(0, 14);
  if (d.length <= 11) {
    final b = StringBuffer();
    for (var i = 0; i < d.length; i++) {
      if (i == 3 || i == 6) b.write('.');
      if (i == 9) b.write('-');
      b.write(d[i]);
    }
    return b.toString();
  }
  final b = StringBuffer();
  for (var i = 0; i < d.length; i++) {
    if (i == 2 || i == 5) b.write('.');
    if (i == 8) b.write('/');
    if (i == 12) b.write('-');
    b.write(d[i]);
  }
  return b.toString();
}

String formatarCep(String texto) {
  var d = apenasDigitos(texto);
  if (d.length > 8) d = d.substring(0, 8);
  return d.length <= 5 ? d : '${d.substring(0, 5)}-${d.substring(5)}';
}

/// Formatador genérico: refaz o texto a cada digitação e põe o cursor no fim.
class MascaraFormatter extends TextInputFormatter {
  const MascaraFormatter(this._formatar);

  final String Function(String) _formatar;

  @override
  TextEditingValue formatEditUpdate(
      TextEditingValue antigo, TextEditingValue novo) {
    final texto = _formatar(novo.text);
    return TextEditingValue(
      text: texto,
      selection: TextSelection.collapsed(offset: texto.length),
    );
  }
}

final telefoneFormatter = const MascaraFormatter(formatarTelefone);
final cpfCnpjFormatter = const MascaraFormatter(formatarCpfCnpj);
final cepFormatter = const MascaraFormatter(formatarCep);

/// E-mail: sem espaços e sempre em minúsculas.
final emailFormatter = const MascaraFormatter(_limparEmail);

String _limparEmail(String t) => t.replaceAll(RegExp(r'\s'), '').toLowerCase();

// --- validações (campos vazios são aceitos: quem exige usa "obrigatório") -------

String? validarTelefone(String? v) {
  final d = apenasDigitos(v ?? '');
  if (d.isEmpty) return null;
  if (d.length < 10 || d.length > 11) return 'Telefone incompleto';
  if (d.length == 11 && d[2] != '9') return 'Celular deve começar com 9';
  return null;
}

String? validarEmailCampo(String? v) {
  final t = (v ?? '').trim();
  if (t.isEmpty) return null;
  return RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]{2,}$').hasMatch(t)
      ? null
      : 'E-mail inválido';
}

bool _cpfValido(String d) {
  if (d.length != 11 || RegExp(r'^(\d)\1{10}$').hasMatch(d)) return false;
  int digito(int tamanho) {
    var soma = 0;
    for (var i = 0; i < tamanho; i++) {
      soma += int.parse(d[i]) * (tamanho + 1 - i);
    }
    final r = (soma * 10) % 11;
    return r == 10 ? 0 : r;
  }

  return digito(9) == int.parse(d[9]) && digito(10) == int.parse(d[10]);
}

bool _cnpjValido(String d) {
  if (d.length != 14 || RegExp(r'^(\d)\1{13}$').hasMatch(d)) return false;
  int digito(int tamanho) {
    final pesos = tamanho == 12
        ? [5, 4, 3, 2, 9, 8, 7, 6, 5, 4, 3, 2]
        : [6, 5, 4, 3, 2, 9, 8, 7, 6, 5, 4, 3, 2];
    var soma = 0;
    for (var i = 0; i < tamanho; i++) {
      soma += int.parse(d[i]) * pesos[i];
    }
    final r = soma % 11;
    return r < 2 ? 0 : 11 - r;
  }

  return digito(12) == int.parse(d[12]) && digito(13) == int.parse(d[13]);
}

String? validarCpfCnpj(String? v) {
  final d = apenasDigitos(v ?? '');
  if (d.isEmpty) return null;
  if (d.length <= 11) return _cpfValido(d) ? null : 'CPF inválido';
  return _cnpjValido(d) ? null : 'CNPJ inválido';
}
