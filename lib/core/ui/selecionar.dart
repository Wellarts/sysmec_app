import 'package:material_ui/material_ui.dart';

import '../../app/tema.dart';
import '../util/busca.dart';
import '../util/codigo_barras.dart';
import 'leitor_codigo.dart';

class Opcao<T> {
  const Opcao(this.valor, this.titulo, [this.subtitulo, this.codigo]);

  final T valor;
  final String titulo;
  final String? subtitulo;

  /// Código de barras: ler este código escolhe a opção direto.
  final String? codigo;
}

/// Abre uma folha com busca para escolher uma opção. Devolve o valor ou null.
Future<T?> escolher<T>(
  BuildContext context, {
  required String titulo,
  required List<Opcao<T>> opcoes,
}) {
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (ctx) => Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(ctx).bottom),
      child: SizedBox(
        height: MediaQuery.sizeOf(ctx).height * 0.7,
        child: _Escolha<T>(titulo: titulo, opcoes: opcoes),
      ),
    ),
  );
}

class _Escolha<T> extends StatefulWidget {
  const _Escolha({required this.titulo, required this.opcoes});

  final String titulo;
  final List<Opcao<T>> opcoes;

  @override
  State<_Escolha<T>> createState() => _EscolhaState<T>();
}

class _EscolhaState<T> extends State<_Escolha<T>> {
  String _filtro = '';

  void _escolherPeloCodigo(String codigo) {
    final achada =
        widget.opcoes.where((o) => mesmoCodigo(o.codigo, codigo)).firstOrNull;
    if (achada != null) Navigator.of(context).pop(achada.valor);
  }

  @override
  Widget build(BuildContext context) {
    final visiveis = widget.opcoes
        .where((o) =>
            encontra(o.titulo, _filtro) ||
            encontra(o.subtitulo ?? '', _filtro) ||
            (o.codigo != null && encontra(o.codigo!, _filtro)) ||
            mesmoCodigo(o.codigo, _filtro))
        .toList();
    final comCodigo = widget.opcoes.any((o) => o.codigo != null);

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: Align(
            alignment: Alignment.centerLeft,
            child: Text(widget.titulo,
                style: Theme.of(context).textTheme.titleMedium),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: comCodigo
              ? CampoBuscaCodigo(
                  dica: 'Nome ou código de barras',
                  aoMudar: (v) => setState(() => _filtro = v),
                  aoLer: _escolherPeloCodigo,
                )
              : TextField(
                  decoration:
                      decoracaoCampo(context, 'Buscar', icone: Icons.search),
                  onChanged: (v) => setState(() => _filtro = v),
                ),
        ),
        Expanded(
          child: visiveis.isEmpty
              ? const Center(child: Text('Nada encontrado'))
              : ListView(
                  children: [
                    for (final o in visiveis)
                      ListTile(
                        title: Text(o.titulo),
                        subtitle:
                            o.subtitulo == null ? null : Text(o.subtitulo!),
                        onTap: () => Navigator.of(context).pop(o.valor),
                      ),
                  ],
                ),
        ),
      ],
    );
  }
}
