import 'package:saber/data/default_targets.dart';
import 'package:saber/data/move/health_findings.dart';
import 'package:saber/data/move/health_records.dart';
import 'package:saber/data/move/move_state.dart';
import 'package:saber/data/tasks/nextcloud_dav.dart';

/// Ein Termin, um den man sich kümmern sollte; wird erst auf Wunsch zur Aufgabe.
class DueSuggestion {
  const DueSuggestion(this.title, this.due, this.from);
  final String title, from;

  /// Monat, in dem der Termin liegen soll.
  final DateTime due;

  String get id => '${title.toLowerCase().replaceAll(RegExp(r'[^a-z0-9äöüß]'), '')}|${HealthRecords.month(due)}';

  bool overdue(DateTime now) => due.isBefore(DateTime(now.year, now.month, now.day));

  String when(DateTime now) => overdue(now) ? 'überfällig seit ${HealthRecords.month(due)}' : 'fällig ${HealthRecords.month(due)}';

  /// Fälligkeit der Aufgabe; Überfälliges steht heute an.
  DateTime taskDue(DateTime now) => overdue(now) ? DateTime(now.year, now.month, now.day) : due;
}

abstract class HealthDue {
  /// Übernommene und gelöschte Vorschläge.
  static const doneKey = 'health/tasks/done';

  /// Legt die Aufgabe an; in Tests ersetzbar.
  static Future<void> Function(String title, DateTime due) createTask = _create;

  static Future<void> _create(String title, DateTime due) async {
    final lists = await NextcloudDav.fetchCollections(NcKind.task);
    if (lists.isEmpty) throw StateError('keine Aufgabenliste');
    final wanted = DefaultTargets.taskList();
    final list = lists.firstWhere((l) => l.url.toString() == wanted, orElse: () => lists.first);
    await NextcloudDav.createTask(list: list, summary: title, due: due, dueHasTime: false);
  }

  /// Aus der Akte (Vorsorge, Impfungen) und aus allen Befunden, ohne Erledigtes, das Dringendste zuerst.
  static List<DueSuggestion> of(MoveState s, List<Finding> findings, DateTime now) {
    final skip = {for (final e in (s.value(doneKey) as List? ?? const [])) '$e'};
    final soon = DateTime(now.year, now.month + 3, now.day);
    final all = <DueSuggestion>[];
    for (final (kind, prefix) in const [(RecordKind.checkup, ''), (RecordKind.vaccine, 'Impfung auffrischen: ')]) {
      for (final r in HealthRecords.of(s, kind)) {
        final due = HealthRecords.due(r), name = r['name'];
        if (due != null && name != null && due.isBefore(soon)) all.add(DueSuggestion('$prefix$name', due, kind.label));
      }
    }
    for (final f in findings) {
      final list = f.data?['appointments'];
      if (list is! List) continue;
      for (final e in list) {
        if (e is! Map) continue;
        final title = '${e['title'] ?? ''}'.trim();
        final due = HealthRecords.parseDate('${e['due'] ?? ''}');
        if (title.isNotEmpty && due != null) all.add(DueSuggestion(title, due, f.title));
      }
    }
    return [for (final d in all..sort((a, b) => a.due.compareTo(b.due))) if (skip.add(d.id)) d];
  }

  static Map<String, Object?> done(MoveState s, DueSuggestion d) => {
    doneKey: [...(s.value(doneKey) as List? ?? const []), d.id],
  };
}
