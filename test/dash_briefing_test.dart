import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/ai/ai_briefing.dart';
import 'package:saber/data/mail/mail_db.dart';
import 'package:saber/data/move/ai_calendar_guard.dart';
import 'package:saber/data/notify/notice_platform.dart';
import 'package:saber/data/notify/resume_reminders.dart';
import 'package:saber/data/weather/weather_service.dart';
import 'package:saber/pages/home/dash/dash_briefing.dart';
import 'package:saber/pages/home/dash/dash_extra.dart' show DashMailData;

import 'dash_test_support.dart';

class _Platform implements NoticePlatform {
  final shown = <int, NoticeRequest>{};
  @override
  Future<void> init({NoticeTap? onTap}) async {}
  @override
  Future<({Map<String, Object?> payload, String? actionId})?> launchTap() async => null;
  @override
  Future<bool> requestPermission() async => true;
  @override
  Future<bool> enabled() async => true;
  @override
  Future<bool?> canScheduleExact() async => true;
  @override
  Future<void> show(NoticeRequest r) async => shown[r.id] = r;
  @override
  Future<void> schedule(NoticeRequest r, DateTime when) async {}
  @override
  Future<void> cancel(int id) async => shown.remove(id);
  @override
  Future<Set<int>> shownIds() async => shown.keys.toSet();
}

Future<DashMailData> _mail(int n, bool unread) async => DashMailData(
  unread: 3,
  items: [
    MailHeader(acc: 'a', path: 'INBOX', uid: 1, date: DateTime(2026, 12, 20), fromName: 'Frau Muster', fromAddr: 'x@example.org', to: '', subject: 'Rechnung Dezember', seen: false, flagged: false, answered: false, size: 1),
  ],
);

final _resume = [
  const ResumeItem(key: 'k:1', title: 'Weiterschauen: Beispielfilm', body: 'ab 40 von 100 Min.', extra: {'kind': 'kino'}, recent: 1),
  const ResumeItem(key: 'p:1', title: 'Weiterlesen: Beispielbuch', body: '33 %', extra: {'kind': 'pdf'}, recent: 2),
  const ResumeItem(key: 'v:1', title: 'Schnellaufnahme', body: '', extra: {'kind': 'voice'}, recent: 3, hour: 19),
];

Future<WxPoint?> _ew(String l, DateTime w, bool a) async => const WxPoint(code: 0, temp: 4, rain: 10);

void main() {
  test('Briefing sammelt Termine, Aufgaben, Anrufe, Mails und Angefangenes je Zeitraum', () async {
    final host = FakeHost(now: DateTime(2026, 12, 20, 9));
    final day = await collectBriefing(host, BriefingRange.day, now: DateTime(2026, 12, 20, 9), loadMail: _mail, resume: _resume, eventWeather: _ew, guard: AiCalendarGuard());
    expect(day.events.join('\n'), isNot(contains('Besprechung Vorstand')));
    expect(day.events.join('\n'), contains('Termin'));
    expect(day.tasks.join('\n'), contains('Protokoll schreiben'));
    expect(day.tasks.join('\n'), isNot(contains('Irgendwann')));
    expect(day.unreadMails, 3);
    expect(day.unreadMailLines.single, 'Rechnung Dezember', reason: 'ohne Absender');
    expect(day.weather.join('\n'), isNot(contains('Raum 2')), reason: 'Ort ohne Freigabe nicht an die KI');
    expect(day.started.length, 2, reason: 'Filme und Bücher, keine Schnellaufnahmen');
    expect(day.notes.join(), contains('Kein Wetter'));
    final titles = [for (final x in day.sections) x.title];
    expect(titles, containsAll(['Wetter', 'Termine', 'Aufgaben', 'Mails']));
    final mails = day.sections.firstWhere((x) => x.title == 'Mails').rows;
    expect(mails.first.lead, '3');
    expect(mails.map((r) => r.text).join(), contains('Rechnung Dezember'));
    final wx = day.sections.firstWhere((x) => x.title == 'Wetter').rows;
    expect(wx.single.text, contains('Raum 2'), reason: 'Terminort-Wetter als Zeile');
    expect(wx.single.lead, contains('☀️'));

    final week = await collectBriefing(host, BriefingRange.week, now: DateTime(2026, 12, 20, 9), loadMail: _mail, resume: _resume, guard: AiCalendarGuard());
    expect(week.events.length, greaterThan(day.events.length));
    expect(week.events.join('\n'), isNot(contains('Zahnarzt')));
    expect(week.events.join('\n'), isNot(contains('Geburtstag Anna')));
    expect(week.tasks.join('\n'), contains('Müll rausbringen'));
  });

  test('Briefing: gesperrte Mails und keine Anrufberechtigung werden vermerkt, nicht erfunden', () async {
    final host = FakeHost(now: DateTime(2026, 12, 20, 9))..callsAllowed = false;
    final b = await collectBriefing(host, BriefingRange.day, now: DateTime(2026, 12, 20, 9), loadMail: (n, u) async => const DashMailData(locked: true), resume: const [], guard: AiCalendarGuard());
    expect(b.missedCalls, isEmpty);
    expect(b.unreadMails, 0);
    expect(b.notes.join(), contains('gesperrt'));
    final req = AiBriefing.request(b);
    expect(req, contains('Ungelesene Mails: keine'));
  });

  Widget app(FakeHost host, {required List<String> seen, required _Platform platform, Future<String> Function()? fail}) => MaterialApp(
    home: Builder(
      builder: (context) => Scaffold(
        body: TextButton(
          onPressed: () => showBriefing(
            context,
            host,
            now: DateTime(2026, 12, 20, 9),
            loadMail: _mail,
            resume: _resume,
            eventWeather: _ew,
            platform: platform,
            guard: AiCalendarGuard(),
            complete: ({required system, required user, maxTokens = 0}) async {
              seen.add(user);
              if (fail != null) return fail();
              return 'Ruhiger Tag.';
            },
          ),
          child: const Text('Briefing'),
        ),
      ),
    ),
  );

  testWidgets('Briefing: erst nach Wahl des Zeitraums, Fenster und bleibende Meldung', (tester) async {
    final host = FakeHost(now: DateTime(2026, 12, 20, 9));
    final seen = <String>[];
    final platform = _Platform();
    await tester.pumpWidget(app(host, seen: seen, platform: platform));
    await tester.tap(find.text('Briefing'));
    await tester.pumpAndSettle();
    expect(seen, isEmpty, reason: 'nichts läuft vor der Wahl');
    expect(find.byKey(const Key('briefing-choose')), findsOneWidget);
    await tester.tap(find.byKey(const Key('briefing-week')));
    await tester.pumpAndSettle();
    expect(seen, isEmpty, reason: 'erst nach dem Ja zur Vorschau');
    await tester.tap(find.byKey(const Key('briefing-send')));
    await tester.pumpAndSettle();
    expect(seen.length, 1);
    expect(seen.single, isNot(contains('Zahnarzt')));
    expect(seen.single, contains('Rechnung Dezember'));
    expect(seen.single, isNot(contains('Frau Muster')));
    expect(seen.single, isNot(contains('example.org')));
    expect(seen.single, contains('Beispielfilm'));
    expect(seen.single, contains('Beispielbuch'));
    expect(find.byKey(const Key('briefing-result')), findsOneWidget);
    expect(find.byKey(const Key('briefing-summary')), findsOneWidget);
    expect(find.textContaining('Ruhiger Tag.'), findsWidgets);
    expect(find.textContaining('Termine'), findsWidgets);
    expect(find.textContaining('Zahnarzt'), findsWidgets);
    final n = platform.shown[briefingNoticeId]!;
    expect(n.channel, NoticeChannel.briefing);
    expect(n.persistent, isTrue);
    expect(n.body, startsWith('Ruhiger Tag.'));
    expect(n.body, contains('Zahnarzt'));
  });

  testWidgets('Briefing: bei KI-Fehler gibt es die Übersicht trotzdem, mit Hinweis', (tester) async {
    final host = FakeHost(now: DateTime(2026, 12, 20, 9));
    final platform = _Platform();
    await tester.pumpWidget(app(host, seen: [], platform: platform, fail: () async => throw Exception('Netz weg')));
    await tester.tap(find.text('Briefing'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('briefing-day')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('briefing-send')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('briefing-result')), findsOneWidget);
    expect(find.byKey(const Key('briefing-summary')), findsNothing);
    expect(find.textContaining('KI-Einschätzung fehlt'), findsOneWidget);
    expect(find.textContaining('Besprechung Vorstand'), findsWidgets);
    expect(platform.shown[briefingNoticeId], isNotNull);
  });

  test('Gespeicherte Briefings: Rundlauf und je Zeitraum nur das neueste', () {
    SavedBriefing mk(BriefingRange r, int min, String sum) => SavedBriefing(
      range: r,
      time: DateTime(2026, 12, 20, 9, min),
      summary: sum,
      notes: const ['Hinweis'],
      sections: const [
        BriefingSection('📅', 'Termine', [BriefingRow('09:00', 'Besprechung', trail: 'Raum 2', warn: true)], empty: 'Keine Termine'),
        BriefingSection('✅', 'Aufgaben', [], empty: 'Keine fälligen Aufgaben'),
      ],
    );
    var raw = BriefingStore.encodeWith('', mk(BriefingRange.day, 1, 'a'));
    raw = BriefingStore.encodeWith(raw, mk(BriefingRange.week, 2, 'b'));
    raw = BriefingStore.encodeWith(raw, mk(BriefingRange.day, 3, 'c'));
    final list = BriefingStore.decode(raw);
    expect(list.length, 2);
    expect(list.first.range, BriefingRange.day, reason: 'neuestes zuerst');
    expect(list.first.summary, 'c');
    final d = list.first;
    expect(d.sections.first.rows.single.warn, isTrue);
    expect(d.sections.first.rows.single.trail, 'Raum 2');
    expect(d.sections.last.empty, 'Keine fälligen Aufgaben');
    expect(d.plain, contains('📅 Termine'));
    expect(d.plain, contains('Besprechung'));
    expect(BriefingStore.decode('kaputt'), isEmpty);
  });
}
