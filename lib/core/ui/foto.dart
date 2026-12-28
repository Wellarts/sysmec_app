import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../data/fotos.dart';
import '../util/comprimir_foto.dart';
import 'campos.dart';

/// Pede uma foto (câmera ou galeria) e a devolve já reduzida. null se a pessoa
/// desistir ou se der errado, e aí o motivo já foi mostrado.
Future<Uint8List?> pedirFoto(BuildContext context, WidgetRef ref,
    {required String titulo, required TamanhoFoto tamanho}) async {
  final pegar = ref.read(pegarFotoProvider);
  var camera = false;
  if (temCamera) {
    final escolha = await showModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Text(titulo,
                  textAlign: TextAlign.center,
                  style: Theme.of(ctx).textTheme.titleMedium),
            ),
            ListTile(
              leading: const Icon(Icons.photo_camera_outlined),
              title: const Text('Tirar foto'),
              onTap: () => Navigator.pop(ctx, true),
            ),
            ListTile(
              leading: const Icon(Icons.photo_library_outlined),
              title: const Text('Escolher uma foto pronta'),
              onTap: () => Navigator.pop(ctx, false),
            ),
          ],
        ),
      ),
    );
    if (escolha == null) return null;
    camera = escolha;
  }
  try {
    return await pegar(camera: camera, tamanho: tamanho);
  } on ErroFoto catch (e) {
    if (context.mounted) avisar(context, e.mensagem);
    return null;
  }
}

/// Foto pequena; o toque a abre em tela cheia.
class MiniaturaFoto extends ConsumerWidget {
  const MiniaturaFoto(
      {super.key, required this.caminho, required this.titulo, this.lado = 72});

  final String caminho;
  final String titulo;
  final double lado;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final esquema = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      label: 'Abrir a foto: $titulo',
      child: Material(
        color: esquema.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(12),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => abrirFoto(context, caminho: caminho, titulo: titulo),
          child: SizedBox.square(
            dimension: lado,
            child: ref.watch(fotoProvider(caminho)).when(
                  data: (bytes) => Image.memory(bytes,
                      fit: BoxFit.cover,
                      cacheWidth:
                          (lado * MediaQuery.devicePixelRatioOf(context) * 1.5)
                              .round(),
                      excludeFromSemantics: true),
                  error: (_, __) => Icon(Icons.cloud_off_outlined,
                      color: esquema.onSurfaceVariant),
                  loading: () => const Center(
                      child: SizedBox.square(
                          dimension: 20,
                          child: CircularProgressIndicator(strokeWidth: 2))),
                ),
          ),
        ),
      ),
    );
  }
}

Future<void> abrirFoto(BuildContext context,
        {required String caminho,
        required String titulo,
        List<Widget> Function(BuildContext)? acoes}) =>
    Navigator.of(context).push(MaterialPageRoute(
        builder: (_) =>
            FotoPage(caminho: caminho, titulo: titulo, acoes: acoes)));

/// Foto em tela cheia, com aproximação pelos dedos.
class FotoPage extends ConsumerWidget {
  const FotoPage(
      {super.key, required this.caminho, required this.titulo, this.acoes});

  final String caminho;
  final String titulo;
  final List<Widget> Function(BuildContext)? acoes;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(title: Text(titulo), actions: acoes?.call(context)),
      body: ref.watch(fotoProvider(caminho)).when(
            data: (bytes) => InteractiveViewer(
              maxScale: 6,
              child: SizedBox.expand(
                  child: Image.memory(bytes, semanticLabel: titulo)),
            ),
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (_, __) => Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text(
                      'Não foi possível abrir a foto. Ela ainda não está neste '
                      'aparelho: conecte-se à internet e tente de novo.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Colors.white, fontSize: 16),
                    ),
                    const SizedBox(height: 16),
                    FilledButton(
                      onPressed: () => ref.invalidate(fotoProvider(caminho)),
                      child: const Text('Tentar de novo'),
                    ),
                  ],
                ),
              ),
            ),
          ),
    );
  }
}
