import 'package:supabase_flutter/supabase_flutter.dart';

import 'calculos.dart';

/// Mensagem em português para um erro do servidor.
///
/// As regras do SysMec (código P0001 e parecidos) já vêm escritas em português.
/// Os erros técnicos do banco vêm em inglês e são trocados por um texto claro.
String mensagemServidor(PostgrestException erro) {
  final codigo = erro.code;
  if (codigo == null || codigo.isEmpty || codigo.startsWith('P0')) {
    return _traduzirSituacoes(erro.message.trim());
  }
  return switch (codigo) {
    '23505' => 'Já existe um registro com esses dados (ex.: código repetido).',
    '23503' => 'Este registro depende de outro que não existe mais.',
    '23502' => 'Falta preencher um campo obrigatório.',
    '23514' || '22003' => 'Há um valor fora do permitido.',
    '22P02' || '22007' || '22008' => 'Há um valor em formato inválido.',
    '42501' => 'Você não tem permissão para fazer isso.',
    '40001' ||
    '40P01' ||
    '55P03' ||
    '57014' =>
      'O servidor está ocupado. Tente de novo em instantes.',
    'PGRST301' ||
    'PGRST303' =>
      'Sua sessão expirou. Saia e entre de novo no app.',
    _ => 'O servidor não conseguiu concluir a operação (código $codigo).',
  };
}

/// "em_andamento -> concluida" vira "Em andamento → Concluída".
String _traduzirSituacoes(String texto) {
  return texto.replaceAllMapped(RegExp(r'(\w+) -> (\w+)'), (m) {
    String rotulo(String s) =>
        rotulosStatusOs[s] ?? rotulosStatusVenda[s] ?? s;
    return '${rotulo(m[1]!)} → ${rotulo(m[2]!)}';
  });
}
