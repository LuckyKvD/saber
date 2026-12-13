import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/offline/offline_queue.dart';
import 'package:saber/data/offline/task_overlay.dart';
import 'package:saber/data/tasks/nextcloud_dav.dart';

const _list = 'https://nc.example/dav/calendars/u/aufgaben/';

DavTask _t(String title, String href, {String? uid, DateTime? due, int priority = 0, String? rrule}) =>
    DavTask(title: title, href: href, uid: uid ?? title, due: due, priority: priority, rrule: rrule, listUrl: _list, list: 'Aufgaben');

OfflineOp _op(int id, String kind, Map<String, dynamic> data) => OfflineOp(id: id, kind: kind, data: data, created: 0);

List<DavTask> _apply(List<DavTask> t, List<OfflineOp> o, {bool done = false}) => TaskOverlay.apply(t, o, listUrl: _list, listName: 'Aufgaben', done: done);

void main() {
  roundtripTests();
  final a = _t('A', 'h/a.ics'), b = _t('B', 'h/b.ics');

  test('ohne wartende Änderungen bleibt die Liste gleich', () {
    expect(_apply([a, b], []).map((t) => t.title), ['A', 'B']);
  });

  test('Erledigt blendet die Aufgabe sofort aus, Löschen auch', () {
    final r = _apply([a, b], [_op(1, 'task.update', {'href': 'h/a.ics', 'done': 1}), _op(2, 'task.delete', {'href': 'h/b.ics'})]);
    expect(r, isEmpty);
  });

  test('Erledigt bei wiederkehrender Aufgabe: nächster Termin, mit Merker', () {
    final r = _t('W', 'h/w.ics', due: DateTime(2026, 12, 14, 9), rrule: 'FREQ=DAILY');
    final out = _apply([r], [_op(1, 'task.update', {'href': 'h/w.ics', 'done': 1})]);
    expect(out.single.pending, isTrue);
    expect(out.single.due, DateTime(2026, 12, 15, 9));
  });

  test('Titel, Fälligkeit und Priorität werden angezeigt und markiert; andere Aufgaben bleiben unberührt', () {
    final out = _apply([a, b], [
      _op(1, 'task.update', {'href': 'h/a.ics', 'title': 'A neu', 'cd': 1, 'due': DateTime(2026, 12, 20).millisecondsSinceEpoch, 'cp': 1, 'prio': 1}),
    ]);
    expect(out[0].title, 'A neu');
    expect(out[0].due, DateTime(2026, 12, 20));
    expect(out[0].priority, 1);
    expect(out[0].pending, isTrue);
    expect(out[1].pending, isFalse);
  });

  test('Fälligkeit entfernen', () {
    final x = _t('X', 'h/x.ics', due: DateTime(2026, 12, 20));
    final out = _apply([x], [_op(1, 'task.update', {'href': 'h/x.ics', 'cd': 1})]);
    expect(out.single.due, isNull);
  });

  test('Neu angelegt erscheint mit lokaler Adresse und Merker; nur in der richtigen Liste; nicht doppelt, wenn schon angekommen', () {
    final fresh = DavTask(title: 'Milch', uid: 'u1');
    final add = _op(1, 'task.add', {'list': _list, 'task': fresh.toJson()});
    final out = _apply([a], [add]);
    expect(out.length, 2);
    expect(out.last.href, 'offline:u1');
    expect(NextcloudDav.isLocalHref(out.last.href), isTrue);
    expect(out.last.pending, isTrue);
    expect(out.last.listUrl, _list);
    expect(TaskOverlay.apply([a], [add], listUrl: 'https://anders/'), hasLength(1));
    expect(_apply([a, _t('Milch', 'h/m.ics', uid: 'u1')], [add]), hasLength(2));
  });

  test('Abgelehnte Änderungen werden nicht vorgetäuscht', () {
    final rej = _op(1, 'task.update', {'href': 'h/a.ics', 'done': 1})..rejected = true;
    expect(_apply([a], [rej]).single.pending, isFalse);
  });

  test('Erledigt-Liste: Wiederherstellen blendet den Eintrag aus', () {
    final out = _apply([a, b], [_op(1, 'task.update', {'href': 'h/a.ics', 'reopen': 1})], done: true);
    expect(out.map((t) => t.title), ['B']);
  });

  test('Speichern ersetzt die Aufgabe durch den vorgemerkten Stand', () {
    final edited = a.copyWith(title: 'A geändert');
    final out = _apply([a], [_op(1, 'task.save', {'task': edited.toJson()})]);
    expect(out.single.title, 'A geändert');
    expect(out.single.pending, isTrue);
    expect(out.single.href, 'h/a.ics');
  });
}

void roundtripTests() {
  test('Zwischenspeicher: Aufgabe übersteht JSON hin und zurück (Adresse, Liste, Fälligkeit, Priorität, Wiederholung)', () {
    final t = _t('Z', 'h/z.ics', due: DateTime(2026, 12, 20, 9, 30), priority: 3, rrule: 'FREQ=WEEKLY');
    final back = DavTask.fromJson(t.toJson());
    expect(back.href, 'h/z.ics');
    expect(back.listUrl, _list);
    expect(back.due, DateTime(2026, 12, 20, 9, 30));
    expect(back.priority, 3);
    expect(back.rrule, 'FREQ=WEEKLY');
  });
}
