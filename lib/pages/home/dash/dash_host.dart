import 'package:material_ui/material_ui.dart';
import 'package:saber/data/call_log.dart';
import 'package:saber/data/dash/dash_layout.dart';
import 'package:saber/data/tasks/dav_contacts.dart';
import 'package:saber/data/tasks/nextcloud_dav.dart';

/// Größe eines Widgets in Rasterzellen; Widgets passen ihren Inhalt daran an.
class DashSize {
  const DashSize(this.w, this.h);
  final int w, h;

  /// Kompaktansicht (höchstens zwei Zeilen hoch): Anzahl und nächster Eintrag statt Liste.
  bool get compact => h <= 2;

  /// Eine Zeile hoch: nur das Allerwichtigste in kleinster Schrift.
  bool get tiny => h <= 1;
}

/// Was die Widgets von der Startseite brauchen: Daten (nur lesen) und Aktionen.
/// Die Startseite implementiert das; so entsteht keine zweite Datenhaltung.
abstract class DashHost {
  BuildContext get hostContext;

  /// Bearbeitungsmodus aktiv (Videos pausieren dann).
  bool get editing;

  /// Termine der nächsten 7 Tage (ab heute) und alle Termine des angezeigten Monats.
  List<DavEvent> get events;
  List<DavEvent> get monthEvents;

  /// Offene Aufgaben und die in dieser Sitzung abgehakten.
  List<DavTask> get tasks;
  List<DavTask> get doneTasks;

  List<DavContact> get favContacts;
  List<CallEntry> get calls;
  bool get callsAllowed;
  bool get nextcloudChosen;

  /// Vom Monatskalender gewählter Tag; ihn zeigt das Termine-Widget [filterTargetId].
  DateTime? get filterDay;
  String? get filterTargetId;
  void setFilterDay(DateTime? d);

  Future<void> editEvent([DavEvent? e]);
  Future<void> editTask([DavTask? t]);
  Future<void> completeTask(DavTask t);
  Future<void> setPriority(DavTask t, int p);
  Future<void> rescheduleTask(DavTask t, String when);
  Future<void> callContact(DavContact c);
  Future<void> contactSheet(DavContact c);
  Future<void> chooseFavContacts();
  Future<void> allowCalls();
  Future<void> dial(CallEntry c);
  Future<void> chooseSources();
  /// Öffnet den Einstellungsdialog des Widgets (z. B. aus einem leeren Widget heraus).
  Future<void> configure(DashItem item);
  void loadMonth(DateTime month);
  void onDay(DateTime d);

  /// Namen der gewählten Kalender und Aufgabenlisten (für die Einstellungen).
  Future<List<String>> calendarNames();
  Future<List<String>> taskListNames();
}
