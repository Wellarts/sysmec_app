import 'dart:typed_data';

import 'package:image/image.dart' as img;

/// Tamanho de uma foto: maior lado em pixels e o máximo de bytes.
typedef TamanhoFoto = ({int lado, int bytes});

/// Foto de um problema do veículo.
const TamanhoFoto fotoOs = (lado: 1024, bytes: 60 * 1024);

/// Comprovante: maior, para as letras pequenas continuarem legíveis.
const TamanhoFoto fotoComprovante = (lado: 1400, bytes: 120 * 1024);

/// Logo da oficina, que sai pequena no cabeçalho dos PDFs.
const TamanhoFoto fotoLogo = (lado: 800, bytes: 120 * 1024);

/// Reduz a foto até caber em [tamanho]: primeiro perde qualidade e, se ainda não
/// couber, diminui. Sai sem os dados que a câmera guarda nela, como o local onde
/// foi tirada. Devolve null se [original] não é uma imagem.
Uint8List? comprimirFoto(Uint8List original, TamanhoFoto tamanho) {
  img.Image? lida;
  try {
    lida = img.decodeImage(original);
  } catch (_) {
    return null;
  }
  if (lida == null) return null;

  var foto = _semTransparencia(_caber(img.bakeOrientation(lida), tamanho.lado))
    ..exif = img.ExifData()
    ..iccProfile = null
    ..textData = null;
  while (true) {
    for (final qualidade in const [70, 60, 50, 40]) {
      final bytes = img.encodeJpg(foto,
          quality: qualidade, chroma: img.JpegChroma.yuv420);
      if (bytes.length <= tamanho.bytes) return bytes;
    }
    final maior = foto.width > foto.height ? foto.width : foto.height;
    foto = _caber(foto, maior * 4 ~/ 5);
  }
}

img.Image _caber(img.Image foto, int lado) {
  if (foto.width <= lado && foto.height <= lado) return foto;
  return foto.width >= foto.height
      ? img.copyResize(foto,
          width: lado, interpolation: img.Interpolation.average)
      : img.copyResize(foto,
          height: lado, interpolation: img.Interpolation.average);
}

/// JPEG não tem transparência: um print em PNG ficaria com o fundo preto.
img.Image _semTransparencia(img.Image foto) {
  if (!foto.hasAlpha && !foto.hasPalette) return foto;
  final fundo = img.Image(width: foto.width, height: foto.height)
    ..clear(img.ColorRgb8(255, 255, 255));
  return img.compositeImage(fundo, foto);
}
