import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/agenda_widget.dart';
import 'package:saber/data/news/nextcloud_news.dart';
import 'package:saber/data/tasks/nextcloud_dav.dart';

void main() {
  final now = DateTime(2026, 5, 4, 9);

  test('Termintext: heute, morgen, ganztägig', () {
    expect(AgendaWidget.eventText(DavEvent(title: 'A', start: DateTime(2026, 5, 4, 14, 30), end: DateTime(2026, 5, 4, 15, 30), allDay: false), now), 'Heute 14:30–15:30');
    expect(AgendaWidget.eventText(DavEvent(title: 'B', start: DateTime(2026, 5, 5), end: DateTime(2026, 5, 6), allDay: true), now), 'Morgen ganztägig');
    expect(AgendaWidget.eventText(DavEvent(title: 'C', start: DateTime(2026, 5, 8, 8), end: DateTime(2026, 5, 8, 9), allDay: false), now), 'Fr 08.05. 08:00–09:00');
  });

  test('Daten: Unteraufgaben fehlen, undatierte am Ende, Farbe', () {
    final events = [DavEvent(title: 'Termin', start: DateTime(2026, 5, 4, 10), end: DateTime(2026, 5, 4, 11), allDay: false, color: 0xFF112233)];
    final tasks = [
      const DavTask(title: 'Ohne', href: '/1', list: 'Privat'),
      DavTask(title: 'Mit', due: DateTime(2026, 5, 4), href: '/2', list: 'Privat', color: 0xFF445566),
      DavTask(title: 'Unter', due: DateTime(2026, 5, 4), href: '/3', parentUid: 'x'),
    ];
    final d = AgendaWidget.build(events, tasks, now);
    final ta = d['tasks']! as List;
    expect(ta.length, 2);
    expect((ta[0] as Map)['t'], 'Mit');
    expect((ta[0] as Map)['c'], 0xFF445566);
    expect((ta[0] as Map)['d'], true);
    expect((ta[1] as Map)['t'], 'Ohne');
    expect((ta[1] as Map)['d'], false);
    expect(((d['events']! as List)[0] as Map)['c'], 0xFF112233);
  });
  test('News: Quelle, Alter und Adresse', () {
    final n = AgendaWidget.buildNews(
      [NewsItem(id: 1, feedId: 7, title: 'Schlagzeile', url: 'https://example.org/a', body: '', published: DateTime(2026, 5, 4, 7))],
      {7: 'Quelle'},
      now,
    );
    expect(n.single['t'], 'Schlagzeile');
    expect(n.single['s'], 'Quelle · vor 2 Std.');
    expect(n.single['u'], 'https://example.org/a');
  });
}
