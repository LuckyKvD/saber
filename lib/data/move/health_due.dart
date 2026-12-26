import 'package:saber/data/default_targets.dart';
import 'package:saber/data/move/health_findings.dart';
import 'package:saber/data/move/health_records.dart';
import 'package:saber/data/move/move_config.dart';
import 'package:saber/data/move/move_repo.dart';
import 'package:saber/data/move/move_state.dart';
import 'package:saber/data/tasks/nextcloud_dav.dart';

/// Was mit einem Terminvorschlag geschehen ist.
enum DueState { open, taken, moved, dropped }

/// Ein Termin, um den man sich kümmern sollte, samt Entscheidung.
class DueItem {
  const DueItem(this.title, this.due, this.from, {this.state = DueState.open, this.date, this.uid, this.list, String? id}) : _id = id;
  final String title, from;
  final String? _id;

  /// Wann der Termin laut Unterlage liegen soll.
  final DateTime due;
  final DueState state;

  /// Fälligkeit der Aufgabe bzw. Datum, auf das verschoben wurde.
  final DateTime? date;
  final String? uid, list;

  /// Gleiche Art von Termin im selben Monat gilt als derselbe, auch anders formuliert.
  String get id => _id ?? '${category(title)}_${due.year}-${due.month}';

  static const _categories = {
    'zahn': 'zahn|dental', 'auge': 'auge|seh', 'haut': 'haut|dermat', 'darm': 'darm|kolo|stuhl', 'prostata': 'prostata|urolog|psa',
    'herz': 'herz|kardio|ekg', 'druck': 'blutdruck', 'blut': 'blut|labor|cholester|zucker|hba1c', 'ohr': 'hörtest|gehör|hno',
    'knochen': 'ortho|knochen|gelenk|rücken', 'lunge': 'lunge|pulmo', 'niere': 'niere|nephro', 'check': 'check.?up|gesundheitsuntersuchung', 'hausarzt': 'hausarzt',
  };

  static String category(String title) {
    final t = title.toLowerCase();
    final vaccine = t.contains('impf');
    for (final e in (vaccine ? const <String, String>{} : _categories).entries) {
      if (RegExp(e.value).hasMatch(t)) return e.key;
    }
    return '${vaccine ? 'impf-' : ''}${t.replaceAll(RegExp(r'impfung|auffrischen|impf|[^a-z0-9äöüß]'), '')}';
  }

  static DateTime _today(DateTime now) => DateTime(now.year, now.month, now.day);

  bool overdue(DateTime now) => (date ?? due).isBefore(_today(now));

  static String day(DateTime d) => '${d.day}.${d.month}.${d.year}';

  String when(DateTime now) => state == DueState.moved
      ? 'verschoben auf ${day(date!)}'
      : '${overdue(now) ? 'überfällig seit' : 'fällig'} ${HealthRecords.month(due)}';

  /// Fälligkeit der Aufgabe; Überfälliges steht heute an.
  DateTime taskDue(DateTime now) {
    final d = date ?? due;
    return d.isBefore(_today(now)) ? _today(now) : d;
  }

  /// So steht der Termin im Bericht; Gelöschtes kommt nicht vor.
  String status(DateTime now) => switch (state) {
    DueState.taken => 'als Aufgabe eingetragen für ${day(date!)}',
    DueState.moved => 'verschoben auf ${day(date!)}',
    _ => overdue(now) ? 'überfällig, noch nicht eingeplant' : 'noch nicht eingeplant',
  };

  Map<String, Object?> toJson() => {
    'title': title, 'from': from, 'due': moveDateKey(due), 'state': state.name,
    if (date != null) 'date': moveDateKey(date!), if (uid != null) 'uid': uid, if (list != null) 'list': list,
  };

  static DueItem? fromJson(String id, Object? v) {
    if (v is! Map) return null;
    final due = DateTime.tryParse('${v['due']}'), state = DueState.values.asNameMap()['${v['state']}'];
    if (due == null || state == null) return null;
    final date = DateTime.tryParse('${v['date']}');
    if ((state == DueState.taken || state == DueState.moved) && date == null) return null;
    return DueItem('${v['title']}', due, '${v['from']}', state: state, date: date, uid: v['uid'] as String?, list: v['list'] as String?, id: id);
  }
}

/// Eine Aufgabenliste zur Auswahl.
typedef DueList = ({String url, String name});

abstract class HealthDue {
  static const prefix = 'health/task/';

  /// Aus 1.95.0: erledigt, ohne zu wissen, ob übernommen oder gelöscht.
  static const oldDoneKey = 'health/tasks/done';

  /// Aufgabenlisten, Vorgabeliste zuerst; in Tests ersetzbar.
  static Future<List<DueList>> Function() lists = _lists;
  static Future<String> Function(DueList list, String title, DateTime due) createTask = _create;

  /// Aktuelle Fälligkeit (oder Erledigung) der angelegten Aufgabe; `null` = unbekannt.
  static Future<({DateTime? due, bool done})?> Function(String list, String uid) lookup = _lookup;

  static Future<List<DueList>> _lists() async {
    final all = await NextcloudDav.fetchCollections(NcKind.task);
    final wanted = DefaultTargets.taskList();
    bool first(DavCollection l) => wanted != null && DefaultTargets.sameUrl(l.url.toString(), wanted);
    return [for (final l in [...all.where(first), ...all.where((l) => !first(l))]) (url: l.url.toString(), name: l.name)];
  }

  static Future<DavCollection> _collection(String url) async => (await NextcloudDav.fetchCollections(NcKind.task)).firstWhere((l) => l.url.toString() == url);

  static Future<String> _create(DueList list, String title, DateTime due) async => NextcloudDav.addTask(await _collection(list.url), DavTask(title: title, due: due));

  static Future<({DateTime? due, bool done})?> _lookup(String url, String uid) async {
    final list = await _collection(url);
    for (final t in await NextcloudDav.fetchOpenTasks(list)) {
      if (t.uid == uid) return (due: t.due, done: false);
    }
    for (final t in await NextcloudDav.fetchDoneTasks(list)) {
      if (t.uid == uid) return (due: t.due, done: true);
    }
    return null;
  }

  static Map<String, DueItem> decided(MoveState s) => {
    for (final e in s.withPrefix(prefix).entries)
      if (DueItem.fromJson(e.key, e.value) case final d?) e.key: d,
  };

  /// Alle Termine aus Akte und Befunden, je Art und Monat einmal.
  static List<DueItem> _found(MoveState s, List<Finding> findings, DateTime now) {
    final soon = DateTime(now.year, now.month + 3, now.day);
    final all = <DueItem>[];
    for (final (kind, prefix) in const [(RecordKind.checkup, ''), (RecordKind.vaccine, 'Impfung auffrischen: ')]) {
      for (final r in HealthRecords.of(s, kind)) {
        final due = HealthRecords.due(r), name = r['name'];
        if (due != null && name != null && due.isBefore(soon)) all.add(DueItem('$prefix$name', due, kind.label));
      }
    }
    for (final f in findings) {
      final list = f.data?['appointments'];
      if (list is! List) continue;
      for (final e in list) {
        if (e is! Map) continue;
        final title = '${e['title'] ?? ''}'.trim();
        final due = HealthRecords.parseDate('${e['due'] ?? ''}');
        if (title.isNotEmpty && due != null) all.add(DueItem(title, due, f.title));
      }
    }
    final seen = <String>{};
    return [for (final d in all) if (seen.add(d.id)) d];
  }

  /// Offene Vorschläge, das Dringendste zuerst. Verschobene kommen am neuen Datum wieder.
  static List<DueItem> open(MoveState s, List<Finding> findings, DateTime now) {
    final done = decided(s);
    final old = {for (final e in (s.value(oldDoneKey) as List? ?? const [])) '$e'};
    String oldId(DueItem d) => '${d.title.toLowerCase().replaceAll(RegExp(r'[^a-z0-9äöüß]'), '')}|${HealthRecords.month(d.due)}';
    final out = [
      for (final d in _found(s, findings, now))
        if (!done.containsKey(d.id) && !old.contains(oldId(d))) d,
      for (final d in done.values)
        if (d.state == DueState.moved && !d.date!.isAfter(now)) d,
    ];
    return out..sort((a, b) => (a.date ?? a.due).compareTo(b.date ?? b.due));
  }

  /// Termine für den Bericht: offene, eingetragene und verschobene, nie gelöschte.
  static List<DueItem> report(MoveState s, List<Finding> findings, DateTime now) {
    final open_ = open(s, findings, now);
    final ids = {for (final d in open_) d.id};
    final since = DateTime(now.year, now.month - 3, now.day);
    return [
      ...open_,
      for (final d in decided(s).values)
        // Länger zurückliegende eingetragene Termine sind erledigt genug.
        if (!ids.contains(d.id) && d.state != DueState.dropped && d.date!.isAfter(since)) d,
    ]..sort((a, b) => (a.date ?? a.due).compareTo(b.date ?? b.due));
  }

  /// Entscheidung zu einer Vorsorge oder Impfung aus der Akte, sonst `null`.
  static DueItem? forRecord(MoveState s, RecordKind kind, HealthRecord r) {
    final due = HealthRecords.due(r), name = r['name'];
    if (due == null || name == null) return null;
    return decided(s)[DueItem('${kind == RecordKind.vaccine ? 'Impfung auffrischen: ' : ''}$name', due, '').id];
  }

  static Future<void> _save(MoveRepo repo, DueItem d, DueState state, {DateTime? date, String? uid, String? list}) =>
      repo.set('$prefix${d.id}', DueItem(d.title, d.due, d.from, state: state, date: date, uid: uid, list: list).toJson());

  static Future<void> take(MoveRepo repo, DueItem d, DueList list, DateTime now) async {
    final due = d.taskDue(now);
    final uid = await createTask(list, 'Gesundheit: ${d.title} (${d.when(now)})', due);
    await _save(repo, d, DueState.taken, date: due, uid: uid, list: list.url);
  }

  static Future<void> move(MoveRepo repo, DueItem d, DateTime to) => _save(repo, d, DueState.moved, date: to);

  static Future<void> drop(MoveRepo repo, DueItem d) => _save(repo, d, DueState.dropped);

  /// Übernimmt neue Fälligkeiten aus der Aufgabenliste, soweit sie erreichbar ist.
  static Future<void> sync(MoveRepo repo) async {
    for (final d in decided(repo.state).values) {
      if (d.state != DueState.taken || d.uid == null || d.list == null) continue;
      try {
        final now = await lookup(d.list!, d.uid!).timeout(const Duration(seconds: 20));
        final due = now?.due;
        if (due != null && moveDateKey(due) != moveDateKey(d.date!)) await _save(repo, d, DueState.taken, date: due, uid: d.uid, list: d.list);
      } on Object {
        // Ohne Netz bleibt der gemerkte Stand.
      }
    }
  }
}
