import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/ai/ai_briefing.dart';
import 'package:saber/data/mail/mail_db.dart';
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
    final day = await collectBriefing(host, BriefingRange.day, now: DateTime(2026, 12, 20, 9), loadMail: _mail, resume: _resume, eventWeather: _ew);
    expect(day.events.join('\n'), contains('Besprechung Vorstand'));
    expect(day.events.join('\n'), isNot(contains('Zahnarzt')));
    expect(day.tasks.join('\n'), contains('Protokoll schreiben'));
    expect(day.tasks.join('\n'), isNot(contains('Irgendwann')));
    expect(day.unreadMails, 3);
    expect(day.unreadMailLines.single, 'Rechnung Dezember', reason: 'ohne Absender');
    expect(day.weather.join('\n'), contains('Am Terminort Raum 2'));
    expect(day.started.length, 2, reason: 'Filme und Bücher, keine Schnellaufnahmen');
    expect(day.notes.join(), contains('Kein Wetter'));

    final week = await collectBriefing(host, BriefingRange.week, now: DateTime(2026, 12, 20, 9), loadMail: _mail, resume: _resume);
    expect(week.events.join('\n'), contains('Zahnarzt'));
    expect(week.events.join('\n'), contains('Geburtstag Anna'));
    expect(week.tasks.join('\n'), contains('Müll rausbringen'));
  });

  test('Briefing: gesperrte Mails und keine Anrufberechtigung werden vermerkt, nicht erfunden', () async {
    final host = FakeHost(now: DateTime(2026, 12, 20, 9))..callsAllowed = false;
    final b = await collectBriefing(host, BriefingRange.day, now: DateTime(2026, 12, 20, 9), loadMail: (n, u) async => const DashMailData(locked: true), resume: const []);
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
    expect(seen.length, 1);
    expect(seen.single, contains('Zahnarzt'));
    expect(seen.single, contains('Rechnung Dezember'));
    expect(seen.single, isNot(contains('Frau Muster')));
    expect(seen.single, isNot(contains('example.org')));
    expect(seen.single, contains('Beispielfilm'));
    expect(seen.single, contains('Beispielbuch'));
    expect(find.byKey(const Key('briefing-result')), findsOneWidget);
    expect(find.textContaining('Ruhiger Tag.'), findsWidgets);
    final n = platform.shown[briefingNoticeId]!;
    expect(n.channel, NoticeChannel.briefing);
    expect(n.persistent, isTrue);
    expect(n.body, 'Ruhiger Tag.');
  });

  testWidgets('Briefing: KI-Fehler gibt kein Ergebnisfenster und keine Meldung', (tester) async {
    final host = FakeHost(now: DateTime(2026, 12, 20, 9));
    final platform = _Platform();
    await tester.pumpWidget(app(host, seen: [], platform: platform, fail: () async => throw Exception('Netz weg')));
    await tester.tap(find.text('Briefing'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('briefing-day')));
    await tester.pumpAndSettle();
    expect(find.textContaining('KI-Fehler'), findsOneWidget);
    expect(find.byKey(const Key('briefing-result')), findsNothing);
    expect(platform.shown, isEmpty);
  });
}
