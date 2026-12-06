import 'dart:convert';

import 'package:saber/data/prefs.dart';

/// Angefangene Filme, die der Nutzer aus der Favoriten-Leiste der Startseite entfernt hat.
/// Ein Film kommt wieder, sobald er danach erneut angeschaut wird (neuerer Stand).
abstract class StripHidden {
  static Map<String, int> _read() {
    try {
      final raw = stows.stripHidden.value;
      if (raw.isEmpty) return {};
      return {for (final e in (jsonDecode(raw) as Map).entries) e.key as String: (e.value as num).toInt()};
    } on Object {
      return {};
    }
  }

  static bool isHidden(String key, int ts) {
    final at = _read()[key];
    return at != null && ts <= at;
  }

  static void hide(String key, int ts) {
    final m = _read()..[key] = ts;
    stows.stripHidden.value = jsonEncode(m);
  }
}
