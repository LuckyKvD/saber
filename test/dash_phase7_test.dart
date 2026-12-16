import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/dash/dash_defaults.dart';
import 'package:saber/data/mail/mail_db.dart';
import 'package:saber/data/mail/mail_widget_feed.dart';
import 'package:saber/data/tasks/nextcloud_dav.dart';
import 'package:saber/data/weather/weather_service.dart';
import 'package:saber/pages/home/dash/dash_extra.dart';
import 'package:saber/pages/home/dash/dash_host.dart';
import 'package:saber/pages/home/dash/dash_registry.dart';
import 'package:saber/pages/home/dash/dash_widgets.dart';

MailHeader _mail(String from, String subject, {bool seen = false, DateTime? date}) => MailHeader(
  acc: 'a',
  path: 'INBOX',
  uid: subject.hashCode,
  date: date ?? DateTime(2026, 12, 8, 9, 30),
  fromName: from,
  fromAddr: '$from@example.org',
  to: '',
  subject: subject,
  seen: seen,
  flagged: false,
  answered: false,
  size: 1,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final now = DateTime(2026, 12, 8, 10, 0); // Dienstag

  test('Agenda mischt Termine und Aufgaben, Überfälliges zuerst, untimed Aufgaben hinter den Terminen', () {
    final events = [
      DavEvent(title: 'Besprechung', start: DateTime(2026, 12, 8, 14), end: DateTime(2026, 12, 8, 15), allDay: false),
      DavEvent(title: 'Geburtstag', start: DateTime(2026, 12, 8), end: DateTime(2026, 12, 9), allDay: true),
      DavEvent(title: 'Morgen früh', start: DateTime(2026, 12, 9, 8), end: DateTime(2026, 12, 9, 9), allDay: false),
      DavEvent(title: 'Zu weit weg', start: DateTime(2026, 12, 30, 8), end: DateTime(2026, 12, 30, 9), allDay: false),
      DavEvent(title: 'Gestern', start: DateTime(2026, 12, 7, 8), end: DateTime(2026, 12, 7, 9), allDay: false),
    ];
    final tasks = [
      DavTask(title: 'Alt', due: DateTime(2026, 12, 1)),
      DavTask(title: 'Heute ohne Zeit', due: DateTime(2026, 12, 8)),
      DavTask(title: 'Heute 11 Uhr', due: DateTime(2026, 12, 8, 11), dueHasTime: true),
      const DavTask(title: 'Ohne Datum'),
    ];
    final r = agendaEntries(events, tasks, now);
    final names = [for (final e in r) e.isTask ? e.task!.title : e.event!.title];
    expect(names, ['Alt', 'Geburtstag', 'Heute 11 Uhr', 'Besprechung', 'Heute ohne Zeit', 'Morgen früh']);
    expect(r.first.group, 'Überfällig');
    expect(r[1].group, startsWith('Heute'));
    expect(r.last.group, startsWith('Morgen'));
  });

  test('Wetter: Tageswerte aus Stundendaten (Min, Max, Mittagssymbol, Regen)', () {
    final times = <String>[];
    final temps = <num>[];
    final codes = <num>[];
    final rain = <num>[];
    for (var d = 8; d <= 9; d++) {
      for (var h = 0; h < 24; h++) {
        times.add('2026-12-${d.toString().padLeft(2, '0')}T${h.toString().padLeft(2, '0')}:00');
        temps.add(d == 8 ? h / 2 : 10 - h / 4);
        codes.add(h == 12 ? (d == 8 ? 0 : 61) : 3);
        rain.add(d == 9 && h == 20 ? 80 : 10);
      }
    }
    final f = WxForecast.parse(
      jsonEncode({
        'current': {'weather_code': 0, 'temperature_2m': 5.0},
        'hourly': {'time': times, 'temperature_2m': temps, 'weather_code': codes, 'precipitation_probability': rain},
        'daily': {'precipitation_probability_max': [10, 80]},
      }),
      now,
    )!;
    final d9 = f.day(DateTime(2026, 12, 9))!;
    expect(d9.code, 61);
    expect(d9.emoji, '🌧️');
    expect(d9.rain, 80);
    expect(d9.max, 10);
    expect(d9.min, 10 - 23 / 4);
    final d8 = f.day(DateTime(2026, 12, 8))!;
    expect(d8.emoji, '☀️');
    expect(d8.maxText, '12°');
    expect(f.day(DateTime(2027, 1, 1)), isNull);
    expect(dashWetterDayLabel(DateTime(2026, 12, 9), now), 'Morgen');
    expect(dashWetterDayLabel(DateTime(2026, 12, 10), now), 'Do');
  });

  test('Wechsel-Widget: Vorgaben, Reihenfolge und Wechselzeit', () {
    registerDashWidgets();
    expect(rotatorTypes(const {}), [DashTypes.anrufe, DashTypes.mail]);
    final order = [for (final t in DashRegistry.all) t.id];
    final sel = rotatorTypes({'typen': [DashTypes.wetter, DashTypes.agenda, 'unbekannt', DashTypes.wechsel]});
    expect(sel, [DashTypes.agenda, DashTypes.wetter]..sort((a, b) => order.indexOf(a) - order.indexOf(b)));
    expect(rotatorChoices().any((t) => t.id == DashTypes.wechsel), isFalse);
    expect(rotatorSeconds(const {}), 10);
    expect(rotatorSeconds({'sek': 1}), 3);
    expect(rotatorSeconds({'sek': 5000}), 600);
  });

  test('Wechsel-Widget: lässt sich auf eine Zeile (halbe Höhe) verkleinern', () {
    registerDashWidgets();
    final t = DashRegistry.byId(DashTypes.wechsel)!;
    expect(t.minH, 1);
    expect(t.defH, greaterThanOrEqualTo(t.minH));
  });

  test('neue Widget-Typen sind angemeldet', () {
    registerDashWidgets();
    for (final id in [DashTypes.agenda, DashTypes.mail, DashTypes.wetter, DashTypes.wechsel]) {
      expect(DashRegistry.isKnown(id), isTrue, reason: id);
    }
  });

  test('Mail-Zeit: heute Uhrzeit, sonst Datum', () {
    expect(dashMailTime(DateTime(2026, 12, 8, 9, 5), now), '09:05');
    expect(dashMailTime(DateTime(2026, 12, 7, 9, 5), now), '07.12.');
  });

  testWidgets('Mail-Widget zeigt Absender, Betreff und Ungelesen-Zahl', (tester) async {
    final old = dashMailLoad;
    addTearDown(() => dashMailLoad = old);
    dashMailLoad = (n, unread) async => DashMailData(items: [_mail('Anna', 'Hallo Welt'), _mail('Bernd', 'Rechnung', seen: true)], unread: 3);
    await tester.pumpWidget(
      MaterialApp(home: Scaffold(body: SizedBox(width: 400, height: 400, child: DashMailCard(anzahl: 8, unreadOnly: false, size: const DashSize(4, 5))))),
    );
    await tester.pumpAndSettle();
    expect(find.text('Anna'), findsOneWidget);
    expect(find.text('Hallo Welt'), findsOneWidget);
    expect(find.text('Rechnung'), findsOneWidget);
    expect(find.text('3'), findsOneWidget);
  });

  testWidgets('Mail-Widget: gesperrt und ohne Postfach mit Hinweis', (tester) async {
    final old = dashMailLoad;
    addTearDown(() => dashMailLoad = old);
    dashMailLoad = (n, unread) async => const DashMailData(locked: true);
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: SizedBox(height: 300, child: DashMailCard(anzahl: 8, unreadOnly: false, size: const DashSize(4, 5))))));
    await tester.pumpAndSettle();
    expect(find.textContaining('gesperrt'), findsOneWidget);
    dashMailLoad = (n, unread) async => const DashMailData(noAccounts: true);
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: SizedBox(height: 300, child: DashMailCard(key: const Key('x'), anzahl: 8, unreadOnly: false, size: const DashSize(4, 5))))));
    await tester.pumpAndSettle();
    expect(find.text('Postfach einrichten'), findsOneWidget);
  });

  test('Android-Mail-Widget: JSON mit Kachel, Gruppe, Farbe und Ungelesen-Zahl', () {
    final j = MailWidgetFeed.build(
      [
        _mail('Anna', 'Hallo', date: DateTime(2026, 12, 8, 9, 5)),
        _mail('Bernd', '', seen: true, date: DateTime(2026, 12, 7, 18, 0)),
        _mail('Clara', 'Alt', seen: true, date: DateTime(2026, 12, 1, 8, 0)),
      ],
      7,
      now,
    );
    expect(j['unread'], 7);
    final items = (j['items']! as List).cast<Map<String, Object>>();
    expect(items[0]['t'], '● Anna');
    expect(items[0]['g'], 'Heute');
    expect(items[0]['tm'], '09');
    expect(items[0]['ts'], '05');
    expect(items[0]['c'], 0xFF1E88E5);
    expect(items[1]['t'], 'Bernd');
    expect(items[1]['s'], '(kein Betreff)');
    expect(items[1]['g'], 'Gestern');
    expect(items[1]['tm'], '07');
    expect(items[1]['ts'], 'Dez');
    expect(items[2]['g'], 'Dienstag 1. Dez.');
    expect(jsonEncode(j), contains('"unread":7'));
    final many = MailWidgetFeed.build([for (var i = 0; i < 50; i++) _mail('x$i', 's$i')], 0, now);
    expect((many['items']! as List).length, MailWidgetFeed.maxItems);
  });
}
