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
}
