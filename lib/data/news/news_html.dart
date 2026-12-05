/// Ein Stück eines Artikels: Text oder Bild.
class NewsBlock {
  const NewsBlock.text(this.value) : image = false;
  const NewsBlock.image(this.value) : image = true;
  final String value;
  final bool image;

  @override
  String toString() => image ? '[Bild $value]' : value;
}

/// Wandelt den HTML-Text eines Artikels in Absätze und Bilder um, ohne
/// Browser-Engine. Skripte und Formatierungen werden verworfen.
class NewsHtml {
  NewsHtml._();

  static const _entities = {
    'amp': '&', 'lt': '<', 'gt': '>', 'quot': '"', 'apos': "'", 'nbsp': ' ',
    'auml': 'ä', 'ouml': 'ö', 'uuml': 'ü', 'Auml': 'Ä', 'Ouml': 'Ö', 'Uuml': 'Ü',
    'szlig': 'ß', 'euro': '€', 'ndash': '–', 'mdash': '—', 'hellip': '…',
    'laquo': '«', 'raquo': '»', 'bdquo': '„', 'ldquo': '“', 'rdquo': '”',
    'lsquo': '‘', 'rsquo': '’', 'copy': '©', 'reg': '®', 'deg': '°', 'middot': '·',
    'eacute': 'é', 'egrave': 'è', 'agrave': 'à', 'ccedil': 'ç',
  };

  static String decode(String s) => s.replaceAllMapped(RegExp(r'&(#x[0-9a-fA-F]+|#[0-9]+|[A-Za-z]+);'), (m) {
    final e = m[1]!;
    if (e.startsWith('#x') || e.startsWith('#X')) {
      final v = int.tryParse(e.substring(2), radix: 16);
      return v == null || v > 0x10FFFF ? m[0]! : String.fromCharCode(v);
    }
    if (e.startsWith('#')) {
      final v = int.tryParse(e.substring(1));
      return v == null || v > 0x10FFFF ? m[0]! : String.fromCharCode(v);
    }
    return _entities[e] ?? m[0]!;
  });

  /// Macht aus Bildadressen etwas, das Android lädt (kein Klartext-http).
  static String? imageUrl(String raw) {
    var u = decode(raw.trim());
    if (u.isEmpty || u.startsWith('data:')) return null;
    if (u.startsWith('//')) u = 'https:$u';
    if (u.startsWith('http://')) u = 'https://${u.substring(7)}';
    return u.startsWith('https://') ? u : null;
  }

  /// Erstes brauchbares Bild im HTML (ohne 1-Pixel-Zählbilder), oder null.
  static String? firstImage(String html) {
    for (final m in _img.allMatches(html)) {
      final tag = m[0]!;
      if (_pixel.hasMatch(tag)) continue;
      final src = _src.firstMatch(tag);
      final raw = src == null ? null : (src[1] ?? src[2]);
      final url = raw == null ? null : imageUrl(raw);
      if (url != null) return url;
    }
    return null;
  }

  static final _pixel = RegExp(r'''\b(?:width|height)\s*=\s*["']?1["']?(?![\d%])''', caseSensitive: false);
  static final _img = RegExp(r'<img\b[^>]*>', caseSensitive: false);
  static final _src = RegExp(r'''\b(?:data-src|src)\s*=\s*(?:"([^"]*)"|'([^']*)')''', caseSensitive: false);

  static List<NewsBlock> blocks(String html, {int maxImages = 12}) {
    var s = html;
    s = s.replaceAll(RegExp(r'<(script|style)\b[\s\S]*?</\1\s*>', caseSensitive: false), '');
    s = s.replaceAll(RegExp(r'<!--[\s\S]*?-->'), '');
    var images = 0;
    s = s.replaceAllMapped(_img, (m) {
      final tag = m[0]!;
      // Bevorzugt data-src (verzögertes Laden), sonst src.
      String? raw;
      for (final sm in _src.allMatches(tag)) {
        raw = sm[1] ?? sm[2];
        if (tag.substring(sm.start).toLowerCase().startsWith('data-src')) break;
      }
      final url = raw == null ? null : imageUrl(raw);
      if (url == null || images >= maxImages) return '';
      images++;
      return '\u0001$url\u0001';
    });
    s = s.replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n');
    s = s.replaceAll(RegExp(r'<li\b[^>]*>', caseSensitive: false), '\n• ');
    s = s.replaceAll(RegExp(r'</(p|div|h[1-6]|ul|ol|li|tr|table|blockquote|figure|section|article)\s*>', caseSensitive: false), '\n\n');
    s = s.replaceAll(RegExp(r'<(p|h[1-6]|blockquote|figure)\b[^>]*>', caseSensitive: false), '\n\n');
    s = s.replaceAll(RegExp(r'<[^>]+>'), '');
    s = decode(s);

    final out = <NewsBlock>[];
    final parts = s.split('\u0001');
    for (var i = 0; i < parts.length; i++) {
      if (i.isOdd) {
        out.add(NewsBlock.image(parts[i]));
        continue;
      }
      for (final para in parts[i].split(RegExp(r'\n[ \t]*\n+'))) {
        final lines = para
            .split('\n')
            .map((l) => l.replaceAll(RegExp(r'[ \t ]+'), ' ').trim())
            .where((l) => l.isNotEmpty);
        final t = lines.join('\n');
        if (t.isNotEmpty) out.add(NewsBlock.text(t));
      }
    }
    return out;
  }

  /// Kurzvorschau für die Liste (eine Zeile Klartext).
  static String snippet(String html, {int max = 140}) {
    final t = blocks(html, maxImages: 0).where((b) => !b.image).map((b) => b.value).join(' ').replaceAll('\n', ' ');
    return t.length <= max ? t : '${t.substring(0, max).trimRight()}…';
  }
}
