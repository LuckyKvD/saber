import 'package:saber/data/prefs.dart';

/// Feder: Vorgabe für neue Termine (Kalender) und neue Aufgaben (Liste).
/// Ist nichts festgelegt, gilt wie bisher der erste auf der Startseite ausgewählte Eintrag.
abstract class DefaultTargets {
  static String? calendar() {
    final v = stows.defaultCalendar.value;
    return v.isNotEmpty ? v : stows.dashCalendars.value.firstOrNull;
  }

  static String? taskList() {
    final v = stows.defaultTaskList.value;
    return v.isNotEmpty ? v : stows.dashTaskLists.value.firstOrNull;
  }

  static String _key(String u) {
    var s = Uri.tryParse(u)?.path ?? u;
    try {
      s = Uri.decodeFull(s);
    } catch (_) {}
    while (s.endsWith('/')) {
      s = s.substring(0, s.length - 1);
    }
    return s.toLowerCase();
  }

  /// Gleiche Sammlung, auch wenn Server und Kalenderspeicher die Adresse verschieden schreiben
  /// (Schreibweise, Endstrich, Host).
  static bool sameUrl(String a, String b) => a == b || _key(a) == _key(b);
}
