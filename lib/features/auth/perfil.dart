enum Funcao {
  admin,
  atendente,
  mecanico;

  String get rotulo => switch (this) {
        Funcao.admin => 'Administrador',
        Funcao.atendente => 'Atendente',
        Funcao.mecanico => 'Mecânico',
      };
}

/// Linha da tabela `usuarios` do usuário logado.
class Perfil {
  const Perfil({
    required this.id,
    required this.oficinaId,
    required this.nome,
    required this.funcao,
  });

  final String id;
  final String oficinaId;
  final String nome;
  final Funcao funcao;

  factory Perfil.fromJson(Map<String, dynamic> json) => Perfil(
        id: json['id'] as String,
        oficinaId: json['oficina_id'] as String,
        nome: json['nome'] as String,
        funcao: Funcao.values.byName(json['funcao'] as String),
      );
}
