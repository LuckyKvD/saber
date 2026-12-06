import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/agenda_widget.dart';
import 'package:saber/data/notify/notice_background.dart';
import 'package:saber/data/news/nextcloud_news.dart';
import 'package:saber/data/tasks/nextcloud_dav.dart';
import 'package:saber/data/weather/weather_service.dart';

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

  test('Widget-Design: Tagesüberschrift, Zeitkachel, zweite Zeile, Wetter', () {
    expect(AgendaWidget.group(DateTime(2026, 5, 4, 14), now), 'Heute · KW 19');
    expect(AgendaWidget.group(DateTime(2026, 5, 5), now), 'Morgen · KW 19');
    expect(AgendaWidget.group(DateTime(2026, 5, 8), now), 'Freitag 8. Mai · KW 19');
    expect(AgendaWidget.kw(DateTime(2026, 12, 7)), 50);
    final e = DavEvent(title: 'Praxis', start: DateTime(2026, 5, 4, 16), end: DateTime(2026, 5, 4, 17), allDay: false, location: 'Mainz');
    final day = DavEvent(title: 'Urlaub', start: DateTime(2026, 5, 5), end: DateTime(2026, 5, 6), allDay: true);
    final d = AgendaWidget.build([e, day], const [], now, weather: ['☀️ 12°', null], homeWx: '🌧️ 7°');
    final ev = d['events']! as List;
    expect((ev[0] as Map)['tm'], '16');
    expect((ev[0] as Map)['ts'], '00');
    expect((ev[0] as Map)['r'], '16:00 – 17:00 · Mainz');
    expect((ev[0] as Map)['w'], '☀️ 12°');
    expect((ev[1] as Map)['tm'], '24');
    expect((ev[1] as Map)['r'], 'Ganztägig');
    expect((ev[1] as Map)['w'], '');
    expect(d['wx'], '🌧️ 7°');
  });

  test('Wetter: Ortsnamen aus der Terminort-Angabe, Symbole', () {
    expect(Weather.candidates('Hauptstr. 1, 55411 Bingen'), ['Bingen', 'Hauptstr. 1, Bingen', 'Hauptstr. 1']);
    expect(Weather.candidates('Mainz'), ['Mainz']);
    expect(Weather.candidates('  '), isEmpty);
    expect(WxIcons.emoji(0), '☀️');
    expect(WxIcons.emoji(61), '🌧️');
    expect(WxIcons.emoji(95), '⛈️');
    expect(WxIcons.label(3), 'Bewölkt');
  });

  test('Widget-Haken: Adresse im Widget-JSON, Auftragsname, Erledigen und Fehlschlag', () async {
    final d = AgendaWidget.build(const [], [const DavTask(title: 'T', href: 'https://nc.example/dav/t1.ics')], now);
    expect(((d['tasks']! as List).single as Map)['h'], 'https://nc.example/dav/t1.ics');
    expect(widgetDonePrefix, 'feder-done|');
    expect(widgetDoneHref('feder-done|https://nc.example/dav/t1.ics'), 'https://nc.example/dav/t1.ics');
    expect(widgetDoneHref('feder-done|'), isNull);
    expect(widgetDoneHref('feder-notices'), isNull);
    String? done;
    expect(await runWidgetDone('h1', complete: (h) async => done = h), isTrue);
    expect(done, 'h1');
    expect(await runWidgetDone('h2', complete: (h) async => throw StateError('offline')), isFalse);
  });
}
