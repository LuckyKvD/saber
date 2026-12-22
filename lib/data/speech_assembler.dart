/// Feder: Setzt den diktierten Text zusammen. Manche Erkennungsdienste beginnen nach einem Punkt
/// („Dr.“, „20.“) einen neuen Abschnitt oder liefern am Ende nur den Anfang; dann ginge der Rest verloren.
class SpeechAssembler {
  final _done = <String>[];
  var _current = '';

  static String _norm(String s) => s.toLowerCase().replaceAll(RegExp(r'[^\p{L}\p{N}]', unicode: true), '');

  String get _all => [..._done, _current].where((s) => s.isNotEmpty).join(' ');

  /// Neuen Zwischenstand aufnehmen; liefert den gesamten bisherigen Text.
  String partial(String text) {
    final t = text.trim();
    if (t.isEmpty) return _all;
    final old = _norm(_current), neu = _norm(t);
    // Neuer Abschnitt: der alte endet mit Satzzeichen und der neue beginnt ganz anders.
    if (old.isNotEmpty && neu.isNotEmpty && RegExp(r'[.!?]$').hasMatch(_current) && old[0] != neu[0]) _done.add(_current);
    _current = t;
    return _all;
  }

  /// Endergebnis mit den Zwischenständen abgleichen.
  String finish(String result) {
    final r = result.trim();
    final all = _all;
    final nr = _norm(r), na = _norm(all);
    // Dem Endergebnis fehlen die früheren Abschnitte: davorsetzen.
    if (_done.isNotEmpty && !nr.startsWith(_norm(_done.join()))) {
      return _norm(_current).startsWith(nr) ? all : [..._done, r].join(' ');
    }
    // Das Endergebnis ist ungefähr vollständig: es gilt.
    if (nr.length * 5 >= na.length * 4) return r;
    // Nur der Anfang: die längeren Zwischenstände behalten.
    return na.startsWith(nr) ? all : r;
  }
}
