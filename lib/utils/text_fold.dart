const _from = 'àáâãäåāăçćčèéêëēėěìíîïīñńòóôõöøōőùúûüūůýÿžźżšśłðđ';
const _to = 'aaaaaaaaccceeeeeeeiiiiinnoooooooouuuuuuyyzzzssldd';

/// "Arnaldur Indridason, Éric Boury" translated by "Éric Boury" keeps only
/// its author.
List<String> authorsOnly(Iterable<String> authors, String? translator) {
  final translators = {
    for (final name in (translator ?? '').split(RegExp(r'[,;&/]|\set\s')))
      if (foldText(name) case final key when key.isNotEmpty) key,
  };
  final kept = [for (final a in authors) if (!translators.contains(foldText(a))) a];
  return kept.isEmpty ? authors.toList() : kept;
}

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
