import 'dart:convert';

import 'package:saber/data/prefs.dart';

/// Feder: Standard-Erinnerung je Kalender für neue Termine (Minuten vor Beginn, -1 = keine).
/// Ohne eigenen Wert gilt die allgemeine Standard-Erinnerung (`calendarDefaultAlarm`).
abstract class CalAlarmDefaults {
  static const options = <int, String>{
    -1: 'Keine',
    0: 'Zur Startzeit',
    5: '5 Minuten vorher',
    10: '10 Minuten vorher',
    15: '15 Minuten vorher',
    30: '30 Minuten vorher',
    60: '1 Stunde vorher',
    1440: '1 Tag vorher',
  };

  static Map<String, int> _read() {
    try {
      final j = jsonDecode(stows.calendarAlarmByCal.value);
      if (j is Map) return {for (final e in j.entries) e.key.toString(): (e.value as num).toInt()};
    } catch (_) {}
    return {};
  }

  /// Eigener Wert dieses Kalenders oder `null` (= allgemeiner Standard).
  static int? own(String calendarUrl) => _read()[calendarUrl];

  /// Wirksamer Standard für neue Termine dieses Kalenders.
  static int of(String calendarUrl) => own(calendarUrl) ?? stows.calendarDefaultAlarm.value;

  /// `null` entfernt den eigenen Wert.
  static void set(String calendarUrl, int? minutes) {
    final m = _read();
    if (minutes == null) {
      m.remove(calendarUrl);
    } else {
      m[calendarUrl] = minutes;
    }
    stows.calendarAlarmByCal.value = jsonEncode(m);
  }
}
