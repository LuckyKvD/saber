/// Farben in Nextcloud/ICS: `#RRGGBB`, `#RRGGBBAA` (Apple) und einige CSS-Namen (COLOR nach RFC 7986).
abstract class DavColor {
  static const _names = {
    'red': 0xFFF44336,
    'orange': 0xFFFF9800,
    'yellow': 0xFFFFEB3B,
    'green': 0xFF4CAF50,
    'blue': 0xFF2196F3,
    'purple': 0xFF9C27B0,
    'pink': 0xFFE91E63,
    'brown': 0xFF795548,
    'gray': 0xFF9E9E9E,
    'grey': 0xFF9E9E9E,
    'black': 0xFF000000,
    'teal': 0xFF009688,
    'cyan': 0xFF00BCD4,
  };

  /// ARGB-Zahl oder `null`, wenn der Text keine erkennbare Farbe ist.
  static int? parse(String? v) {
    if (v == null) return null;
    final t = v.trim().toLowerCase();
    if (t.isEmpty) return null;
    if (_names.containsKey(t)) return _names[t];
    final m = RegExp(r'^#([0-9a-f]{3}|[0-9a-f]{6}|[0-9a-f]{8})$').firstMatch(t);
    if (m == null) return null;
    var h = m.group(1)!;
    if (h.length == 3) h = h.split('').map((c) => '$c$c').join();
    return 0xFF000000 | int.parse(h.substring(0, 6), radix: 16);
  }

  /// `#RRGGBB`
  static String hex(int argb) => '#${(argb & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}';
}
