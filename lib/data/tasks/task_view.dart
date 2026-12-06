import 'package:saber/data/tasks/nextcloud_dav.dart';

enum TaskFilter { all, today, overdue, week, undated }

enum TaskSort { due, priority, title, list }

/// Aufgabe mit ihren offenen Unteraufgaben (beliebig tief, wie bei Todoist).
class TaskNode {
  const TaskNode(this.task, this.children);

  final DavTask task;
  final List<TaskNode> children;

  /// Alle offenen Unteraufgaben darunter (auch tiefere Ebenen).
  int get openBelow => children.fold(0, (n, c) => n + 1 + c.openBelow);
}

/// Feder: Filtern, Suchen und Sortieren der Aufgabenliste (ohne Oberfläche, gut testbar).
abstract class TaskView {
  static DateTime _day(DateTime d) => DateTime(d.year, d.month, d.day);

  static bool isOverdue(DavTask t, DateTime now) {
    final d = t.due;
    if (d == null) return false;
    return t.dueHasTime ? d.isBefore(now) : _day(d).isBefore(_day(now));
  }

  static bool matchesFilter(DavTask t, TaskFilter f, DateTime now) {
    final d = t.due;
    switch (f) {
      case TaskFilter.all:
        return true;
      case TaskFilter.undated:
        return d == null;
      case TaskFilter.overdue:
        return isOverdue(t, now);
      case TaskFilter.today:
        return d != null && (_day(d) == _day(now) || isOverdue(t, now));
      case TaskFilter.week:
        if (d == null) return false;
        final end = _day(now).add(const Duration(days: 7));
        return _day(d).isBefore(end);
    }
  }

  static bool matchesQuery(DavTask t, String q) {
    final s = q.trim().toLowerCase();
    if (s.isEmpty) return true;
    return t.title.toLowerCase().contains(s) ||
        (t.description?.toLowerCase().contains(s) ?? false) ||
        t.tags.any((g) => g.toLowerCase().contains(s)) ||
        (t.list?.toLowerCase().contains(s) ?? false);
  }

  static int _cmpDue(DavTask a, DavTask b) {
    if (a.due == null && b.due == null) return 0;
    if (a.due == null) return 1;
    if (b.due == null) return -1;
    return a.due!.compareTo(b.due!);
  }

  static int Function(DavTask, DavTask) comparator(TaskSort s) => switch (s) {
    TaskSort.due => (a, b) {
      final c = _cmpDue(a, b);
      return c != 0 ? c : a.priorityRank.compareTo(b.priorityRank);
    },
    TaskSort.priority => (a, b) {
      final c = a.priorityRank.compareTo(b.priorityRank);
      return c != 0 ? c : _cmpDue(a, b);
    },
    TaskSort.title => (a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()),
    TaskSort.list => (a, b) {
      final c = (a.list ?? '').toLowerCase().compareTo((b.list ?? '').toLowerCase());
      return c != 0 ? c : _cmpDue(a, b);
    },
  };

  /// Alle vorkommenden Tags, alphabetisch.
  static List<String> tagsOf(Iterable<DavTask> tasks) {
    final s = <String>{for (final t in tasks) ...t.tags};
    return s.toList()..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
  }

  /// Baut die Anzeige: Hauptaufgaben (und Waisen, deren Hauptaufgabe fehlt) mit ihren Unteraufgaben.
  /// Eine Hauptaufgabe erscheint, wenn sie selbst oder eine ihrer Unteraufgaben passt.
  static List<TaskNode> arrange(
    List<DavTask> all, {
    TaskFilter filter = TaskFilter.all,
    String? listUrl,
    String? tag,
    String query = '',
    TaskSort sort = TaskSort.due,
    required DateTime now,
  }) {
    final uids = {for (final t in all) if (t.uid != null) t.uid!};
    final kids = <String, List<DavTask>>{};
    final tops = <DavTask>[];
    for (final t in all) {
      final p = t.parentUid;
      if (p != null && p != t.uid && uids.contains(p)) {
        (kids[p] ??= []).add(t);
      } else {
        tops.add(t);
      }
    }
    bool passesScope(DavTask t) => (listUrl == null || t.listUrl == listUrl) && matchesFilter(t, filter, now);
    bool passesText(DavTask t) => (tag == null || t.tags.contains(tag)) && matchesQuery(t, query);
    final cmp = comparator(sort);
    TaskNode build(DavTask t, int depth) {
      final ch = depth > 8 ? const <DavTask>[] : ([...(kids[t.uid] ?? const <DavTask>[])]..sort(cmp));
      return TaskNode(t, [for (final c in ch) build(c, depth + 1)]);
    }

    bool textHit(TaskNode n) => passesText(n.task) || n.children.any(textHit);
    final out = <TaskNode>[];
    for (final t in tops) {
      final n = build(t, 0);
      // Liste und Zeitfilter gelten für die oberste Aufgabe; Suche und Tag auch für alles darunter
      if (passesScope(t) && textHit(n)) out.add(n);
    }
    out.sort((a, b) => cmp(a.task, b.task));
    return out;
  }

  /// Kurztext zur Fälligkeit: „Heute 14:00“, „Überfällig · 03.12.“, „Morgen“, „11.12.“.
  static String dueText(DavTask t, DateTime now) {
    final d = t.due;
    if (d == null) return 'Ohne Datum';
    String two(int n) => n.toString().padLeft(2, '0');
    final time = t.dueHasTime ? ' ${two(d.hour)}:${two(d.minute)}' : '';
    final diff = _day(d).difference(_day(now)).inDays;
    if (isOverdue(t, now)) return 'Überfällig · ${two(d.day)}.${two(d.month)}.$time';
    if (diff == 0) return 'Heute$time';
    if (diff == 1) return 'Morgen$time';
    return '${two(d.day)}.${two(d.month)}.${diff > 180 || diff < -180 ? '${d.year}' : ''}$time';
  }
}
