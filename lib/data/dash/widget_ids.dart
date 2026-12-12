import 'dart:convert';

import 'package:saber/data/dash/dash_defaults.dart';
import 'package:saber/data/dash/dash_layout.dart';

/// Welche Android-Widget-IDs (vom System vergeben) noch gebraucht werden und welche freigegeben werden können.
abstract final class WidgetIds {
  /// Alle IDs, die in den Layouts stehen: eigene Kachel „Android-Widget“ und Seiten im Wechsel-Widget.
  static Set<int> referenced(Iterable<DashLayout> layouts) {
    final out = <int>{};
    for (final l in layouts) {
      for (final it in l.items) {
        if (it.type == DashTypes.androidWidget) {
          final id = it.settings['appWidgetId'];
          if (id is num) out.add(id.toInt());
        } else if (it.type == DashTypes.wechsel) {
          final list = it.settings['android'];
          if (list is! List) continue;
          for (final e in list) {
            final id = e is Map ? e['id'] : null;
            if (id is num) out.add(id.toInt());
          }
        }
      }
    }
    return out;
  }

  /// Vergebene, aber nirgends mehr verwendete IDs.
  static List<int> stale(Iterable<int> allocated, Set<int> referenced) => [for (final id in allocated.toSet()) if (!referenced.contains(id)) id]..sort();

  static List<int> parse(String raw) {
    if (raw.trim().isEmpty) return const [];
    try {
      final v = jsonDecode(raw);
      if (v is List) return [for (final e in v) if (e is num) e.toInt()];
    } on FormatException {
      // kaputt: wie leer behandeln
    }
    return const [];
  }

  static String encode(Iterable<int> ids) => jsonEncode(ids.toSet().toList()..sort());
}
