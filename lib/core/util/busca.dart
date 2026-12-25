const _comAcento = 'áàâãäéèêëíìîïóòôõöúùûüçñ';
const _semAcento = 'aaaaaeeeeiiiiooooouuuucn';

/// Minúsculas e sem acentos, para comparar textos.
String normalizar(String texto) {
  final saida = StringBuffer();
  for (final letra in texto.toLowerCase().split('')) {
    final i = _comAcento.indexOf(letra);
    saida.write(i < 0 ? letra : _semAcento[i]);
  }
  return saida.toString();
}

/// Se [texto] contém [busca], sem diferenciar acentos nem maiúsculas.
/// Busca vazia encontra tudo.
bool encontra(String texto, String busca) =>
    normalizar(texto).contains(normalizar(busca.trim()));
