import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/tasks/nextcloud_dav.dart';
import 'package:saber/data/tasks/task_view.dart';

void main() {
  final now = DateTime(2026, 12, 7, 10);
  final tasks = [
    DavTask(title: 'Überfällig A', due: DateTime(2026, 12, 3), listUrl: 'l1', list: 'Arbeit', priority: 5, uid: 'a'),
    DavTask(title: 'Heute B', due: DateTime(2026, 12, 7, 17), dueHasTime: true, listUrl: 'l1', list: 'Arbeit', priority: 1, uid: 'b', tags: const ['Bank']),
    DavTask(title: 'Nächste Woche', due: DateTime(2026, 12, 20), listUrl: 'l2', list: 'Privat', uid: 'c'),
    const DavTask(title: 'Ohne Datum', listUrl: 'l2', list: 'Privat', uid: 'd', description: 'Steuer vorbereiten'),
    const DavTask(title: 'Unter B', listUrl: 'l1', list: 'Arbeit', uid: 'b1', parentUid: 'b'),
    const DavTask(title: 'Waise', listUrl: 'l1', list: 'Arbeit', uid: 'w', parentUid: 'fehlt'),
  ];
  List<String> titles(List<TaskNode> n) => [for (final x in n) x.task.title];

  test('Filter: heute enthält Überfälliges, Woche nicht Späteres, ohne Datum', () {
    expect(titles(TaskView.arrange(tasks, filter: TaskFilter.today, now: now)), ['Überfällig A', 'Heute B']);
    expect(titles(TaskView.arrange(tasks, filter: TaskFilter.overdue, now: now)), ['Überfällig A']);
    expect(titles(TaskView.arrange(tasks, filter: TaskFilter.week, now: now)), ['Überfällig A', 'Heute B']);
    expect(titles(TaskView.arrange(tasks, filter: TaskFilter.undated, now: now)).toSet(), {'Ohne Datum', 'Waise'});
  });

  test('Unteraufgaben hängen an der Hauptaufgabe, Waisen stehen oben', () {
    final all = TaskView.arrange(tasks, now: now);
    expect(titles(all), isNot(contains('Unter B')));
    expect(all.firstWhere((n) => n.task.uid == 'b').children.map((e) => e.task.title), ['Unter B']);
    expect(titles(all), contains('Waise'));
  });

  test('Unteraufgaben beliebig tief, Zähler der offenen darunter', () {
    final deep = [
      const DavTask(title: 'Haupt', uid: 'h'),
      const DavTask(title: 'Ebene 1', uid: 'e1', parentUid: 'h'),
      const DavTask(title: 'Ebene 2', uid: 'e2', parentUid: 'e1'),
      const DavTask(title: 'Zyklus', uid: 'z', parentUid: 'z'),
    ];
    final n = TaskView.arrange(deep, now: now);
    final h = n.firstWhere((x) => x.task.uid == 'h');
    expect(h.openBelow, 2);
    expect(h.children.single.children.single.task.title, 'Ebene 2');
    expect(titles(n), contains('Zyklus'));
    expect(titles(TaskView.arrange(deep, query: 'ebene 2', now: now)), ['Haupt']);
  });

  test('Passt nur die Unteraufgabe, erscheint die Hauptaufgabe', () {
    expect(titles(TaskView.arrange(tasks, query: 'unter', now: now)), ['Heute B']);
  });

  test('Suche in Titel, Beschreibung, Tags; Listen- und Tag-Filter', () {
    expect(titles(TaskView.arrange(tasks, query: 'steuer', now: now)), ['Ohne Datum']);
    expect(titles(TaskView.arrange(tasks, query: 'bank', now: now)), ['Heute B']);
    expect(titles(TaskView.arrange(tasks, listUrl: 'l2', now: now)), ['Nächste Woche', 'Ohne Datum']);
    expect(titles(TaskView.arrange(tasks, tag: 'Bank', now: now)), ['Heute B']);
    expect(TaskView.tagsOf(tasks), ['Bank']);
  });

  test('Sortierung nach Priorität und Titel', () {
    expect(titles(TaskView.arrange(tasks, sort: TaskSort.priority, now: now)).take(2), ['Heute B', 'Überfällig A']);
    expect(titles(TaskView.arrange(tasks, sort: TaskSort.title, now: now)).first, 'Heute B');
  });

  test('Fälligkeitstext', () {
    expect(TaskView.dueText(tasks[0], now), 'Überfällig · 03.12.');
    expect(TaskView.dueText(tasks[1], now), 'Heute 17:00');
    expect(TaskView.dueText(tasks[3], now), 'Ohne Datum');
    expect(TaskView.dueText(DavTask(title: 'x', due: DateTime(2026, 12, 8)), now), 'Morgen');
  });
}
