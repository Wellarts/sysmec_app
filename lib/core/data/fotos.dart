import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../database/app_database.dart';
import '../providers.dart';
import '../sync/sync_engine.dart';
import '../util/comprimir_foto.dart';
import 'armazem.dart';

/// Erro com texto pronto para a tela.
class ErroFoto implements Exception {
  const ErroFoto(this.mensagem);

  final String mensagem;
}

/// Há câmera pelo app só no celular; no computador, escolhe-se um arquivo.
bool get temCamera =>
    !kIsWeb &&
    (defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.iOS);

/// Tira ou escolhe uma foto e a devolve já reduzida (null se a pessoa desistir).
typedef PegarFoto = Future<Uint8List?> Function(
    {required bool camera, required TamanhoFoto tamanho});

final pegarFotoProvider = Provider<PegarFoto>((ref) => _pegar);

Future<Uint8List?> _pegar(
    {required bool camera, required TamanhoFoto tamanho}) async {
  final XFile? arquivo;
  try {
    // A primeira redução é do próprio aparelho, que é mais rápido.
    arquivo = await ImagePicker().pickImage(
      source: camera ? ImageSource.camera : ImageSource.gallery,
      maxWidth: 2000,
      maxHeight: 2000,
      imageQuality: 90,
      requestFullMetadata: false,
    );
  } on PlatformException catch (e) {
    throw ErroFoto(e.code.contains('denied')
        ? 'O SysMec não tem permissão para usar ${camera ? 'a câmera' : 'as fotos'}. '
            'Libere em Configurações do aparelho, Aplicativos, SysMec, Permissões.'
        : 'Não foi possível abrir ${camera ? 'a câmera' : 'as fotos'}.');
  }
  if (arquivo == null) return null;
  final reduzida =
      await compute(_reduzir, (await arquivo.readAsBytes(), tamanho));
  if (reduzida == null) {
    throw const ErroFoto(
        'Este arquivo não é uma foto que o app consiga abrir.');
  }
  return reduzida;
}

Uint8List? _reduzir((Uint8List, TamanhoFoto) p) => comprimirFoto(p.$1, p.$2);

/// Caminho da foto no servidor. A pasta diz de quem ela é, e o banco confere.
String novoCaminhoFoto(Armazem armazem,
        {required String oficinaId,
        required String pasta,
        required String donoId}) =>
    '$oficinaId/$pasta/$donoId/${armazem.novoId()}.jpg';

/// Bytes de uma foto: do aparelho ou, se ainda não estiver aqui, do servidor.
final fotoProvider = FutureProvider.autoDispose.family<Uint8List, String>(
    (ref, caminho) => _obter(
        ref.watch(databaseProvider), () => ref.read(supabaseProvider), caminho));

Future<Uint8List> _obter(
    AppDatabase db, SupabaseClient Function() supabase, String caminho) async {
  final local = await db.obterFoto(caminho);
  if (local != null) return local;
  final bytes = await supabase().storage.from(espacoFotos).download(caminho);
  await db.guardarFoto(caminho, bytes);
  return bytes;
}

/// Logo para um PDF. null se a oficina não tem ou se ela ainda não está neste
/// aparelho e não há internet: o documento sai mesmo assim, sem a logo.
Future<Uint8List?> carregarLogo(WidgetRef ref, String? caminho) async {
  if (caminho == null) return null;
  try {
    return await _obter(
            ref.read(databaseProvider), () => ref.read(supabaseProvider), caminho)
        .timeout(const Duration(seconds: 8));
  } catch (_) {
    return null;
  }
}
