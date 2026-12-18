const _from = 'àáâãäåāăçćčèéêëēėěìíîïīñńòóôõöøōőùúûüūůýÿžźżšśłðđ';
const _to = 'aaaaaaaaccceeeeeeeiiiiinnoooooooouuuuuuyyzzzssldd';

/// Lower case, without accents or punctuation, to compare names written in
/// slightly different ways: "Ragnar Jónasson" and "Ragnar Jonasson".
String foldText(String text) {
  final buffer = StringBuffer();
  for (final char in text.toLowerCase().split('')) {
    final i = _from.indexOf(char);
    buffer.write(i < 0 ? char : _to[i]);
  }
  return buffer
      .toString()
      .replaceAll('œ', 'oe')
      .replaceAll('æ', 'ae')
      .replaceAll(RegExp(r"[.,;:'’\-_()]+"), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
}
