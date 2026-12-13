import 'package:saber/data/offline/offline_queue.dart';
import 'package:saber/data/tasks/nextcloud_dav.dart';
import 'package:saber/data/tasks/task_repeat.dart';

/// Legt die noch wartenden Änderungen über die vom Server gelesene Aufgabenliste,
/// damit man sofort sieht, was man getan hat (mit Merker „wartet auf Übertragung“).
abstract class TaskOverlay {
  const TaskOverlay._();

  /// [tasks]: die Aufgaben einer Liste vom Server. [done]: die Liste der erledigten Aufgaben.
  static List<DavTask> apply(
    List<DavTask> tasks,
    List<OfflineOp> ops, {
    required String listUrl,
    int? listColor,
    String? listName,
    bool done = false,
  }) {
    if (ops.isEmpty) return tasks;
    final out = List<DavTask>.of(tasks);
    int find(String? href) => href == null ? -1 : out.indexWhere((t) => t.href == href);
    for (final op in ops) {
      if (op.rejected) continue; // vom Server abgelehnt: nicht so tun, als wäre es geschehen
      final d = op.data;
      switch (op.kind) {
        case 'task.update':
          final i = find(d['href'] as String?);
          if (i < 0) break;
          if (done) {
            if (d['reopen'] == 1) out.removeAt(i);
            break;
          }
          var t = out[i];
          if (d['done'] == 1) {
            final next = t.rrule != null && t.due != null ? TaskRepeat.next(t.due!, t.rrule!) : null;
            if (next == null) {
              out.removeAt(i);
              break;
            }
            t = t.copyWith(due: next);
          }
          if (d['title'] != null) t = t.copyWith(title: d['title'] as String);
          if (d['cd'] == 1) {
            t = d['due'] == null ? t.copyWith(clearDue: true) : t.copyWith(due: DateTime.fromMillisecondsSinceEpoch(d['due'] as int), dueHasTime: d['dh'] == 1);
          }
          if (d['cp'] == 1) t = t.copyWith(priority: (d['prio'] as int?) ?? 0);
          out[i] = t.copyWith(pending: true);
        case 'task.save':
          final saved = DavTask.fromJson(Map<String, dynamic>.from(d['task'] as Map));
          final i = find(saved.href);
          if (i < 0 || done) break;
          out[i] = saved.withSource(href: saved.href, list: listName ?? saved.list, listUrl: listUrl, listColor: listColor).copyWith(pending: true);
        case 'task.add':
          if (done || d['list'] != listUrl) break;
          final t = DavTask.fromJson(Map<String, dynamic>.from(d['task'] as Map));
          if (t.uid != null && out.any((x) => x.uid == t.uid)) break; // schon angekommen
          out.add(t.withSource(href: 'offline:${t.uid}', list: listName ?? t.list, listUrl: listUrl, listColor: listColor).copyWith(pending: true));
        case 'task.delete':
          final i = find(d['href'] as String?);
          if (i >= 0) out.removeAt(i);
      }
    }
    return out;
  }
}
