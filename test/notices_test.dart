import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/flavor_config.dart';
import 'package:saber/data/news/nextcloud_news.dart';
import 'package:saber/data/notify/notice_ack.dart';
import 'package:saber/data/notify/notice_platform.dart';
import 'package:saber/data/notify/notices.dart';
import 'package:saber/data/notify/reminder_planner.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/data/tasks/nextcloud_dav.dart';

class FakePlatform implements NoticePlatform {
  final scheduled = <int, ({NoticeRequest r, DateTime when})>{};
  final shown = <int, NoticeRequest>{};
  final cancelled = <int>[];
  var permission = true;

  @override
  Future<void> init({NoticeTap? onTap}) async {}
  @override
  Future<({Map<String, Object?> payload, String? actionId})?> launchTap() async => null;
  @override
  Future<bool> requestPermission() async => permission;
  @override
  Future<bool> enabled() async => permission;
  @override
  Future<bool?> canScheduleExact() async => true;
  @override
  Future<void> show(NoticeRequest r) async => shown[r.id] = r;
  @override
  Future<void> schedule(NoticeRequest r, DateTime when) async => scheduled[r.id] = (r: r, when: when);
  @override
  Future<void> cancel(int id) async {
    cancelled.add(id);
    scheduled.remove(id);
    shown.remove(id);
  }

  @override
  Future<Set<int>> shownIds() async => shown.keys.toSet();
}

DavEvent _event(String title, DateTime start, {bool allDay = false, String? href, String? location}) => DavEvent(
  title: title,
  start: start,
  end: start.add(const Duration(hours: 1)),
  allDay: allDay,
  href: href ?? 'https://nc/cal/$title.ics',
  location: location,
);

NewsItem _news(int id, String title, {bool unread = true}) =>
    NewsItem(id: id, feedId: 1, title: title, url: 'https://x/$id', body: '', unread: unread);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  FlavorConfig.setup();

  final now = DateTime(2026, 12, 5, 10);

  group('Planung der Erinnerungen', () {
    List<PlannedNotice> plan(
      List<DavEvent> events, {
      List<DavTask> tasks = const [],
      bool ev = true,
      bool ta = true,
      int lead = 15,
      bool Function(String)? acked,
    }) => ReminderPlanner.plan(
      events: events,
      tasks: tasks,
      now: now,
      withEvents: ev,
      withTasks: ta,
      leadMinutes: lead,
      acked: acked ?? (_) => false,
    );

    test('Termin: Erinnerung zum Vorlauf vor dem Beginn', () {
      final p = plan([_event('Vorstand', DateTime(2026, 12, 5, 14), location: 'Saal')]);
      expect(p.single.when, DateTime(2026, 12, 5, 13, 45));
      expect(p.single.title, 'Vorstand');
      expect(p.single.body, 'in 15 Min. um 14:00 · Saal');
      expect(p.single.isTask, isFalse);
    });

    test('Vorlauf wird übernommen (60 Minuten)', () {
      final p = plan([_event('A', DateTime(2026, 12, 5, 14))], lead: 60);
      expect(p.single.when, DateTime(2026, 12, 5, 13));
      expect(p.single.body, 'in 1 Std. um 14:00');
    });

    test('Ganztägiger Termin meldet sich um 8 Uhr, vergangene gar nicht', () {
      final p = plan([
        _event('Urlaub', DateTime(2026, 12, 6), allDay: true),
        _event('Heute', DateTime(2026, 12, 5), allDay: true), // 8 Uhr ist schon vorbei
      ]);
      expect(p.map((e) => e.title), ['Urlaub']);
      expect(p.single.when, DateTime(2026, 12, 6, 8));
    });

    test('Termin, dessen Erinnerung schon vorbei ist, wird nicht gemeldet', () {
      expect(plan([_event('Gleich', DateTime(2026, 12, 5, 10, 10))]), isEmpty);
    });

    test('Nur 14 Tage voraus', () {
      expect(plan([_event('Fern', DateTime(2026, 12, 25, 9))]), isEmpty);
      expect(plan([_event('Nah', DateTime(2026, 12, 18, 9))]), hasLength(1));
    });

    test('Aufgabe mit Uhrzeit zur Uhrzeit, ohne Uhrzeit um 8 Uhr, ohne Fälligkeit nie', () {
      final p = plan(
        const [],
        tasks: [
          DavTask(title: 'Anruf', due: DateTime(2026, 12, 5, 15, 30), dueHasTime: true, href: 'h1'),
          DavTask(title: 'Rechnung', due: DateTime(2026, 12, 7), href: 'h2'),
          const DavTask(title: 'Irgendwann', href: 'h3'),
        ],
      );
      expect(p.map((e) => e.title), ['Anruf', 'Rechnung']);
      expect(p[0].when, DateTime(2026, 12, 5, 15, 30));
      expect(p[1].when, DateTime(2026, 12, 7, 8));
      expect(p[0].isTask, isTrue);
      expect(p[0].href, 'h1');
    });

    test('Schalter: nur Termine, nur Aufgaben', () {
      final e = [_event('E', DateTime(2026, 12, 5, 14))];
      final t = [DavTask(title: 'T', due: DateTime(2026, 12, 6), href: 'h')];
      expect(plan(e, tasks: t, ta: false).map((x) => x.title), ['E']);
      expect(plan(e, tasks: t, ev: false).map((x) => x.title), ['T']);
      expect(plan(e, tasks: t, ev: false, ta: false), isEmpty);
    });

    test('Bestätigte Erinnerungen fallen heraus', () {
      final e = _event('E', DateTime(2026, 12, 5, 14));
      final key = ReminderPlanner.eventKey(e);
      expect(plan([e], acked: (k) => k == key), isEmpty);
    });

    test('Ids sind stabil, positiv und je Serien-Instanz verschieden', () {
      final a = _event('Serie', DateTime(2026, 12, 6, 9), href: 'same');
      final b = _event('Serie', DateTime(2026, 12, 13, 9), href: 'same');
      final p = plan([a, b]);
      expect(p[0].id, ReminderPlanner.idFor(ReminderPlanner.eventKey(a)));
      expect(p[0].id, isNot(p[1].id));
      expect(p.every((x) => x.id > 16), isTrue);
      expect(ReminderPlanner.idFor('x'), ReminderPlanner.idFor('x'));
    });

    test('Höchstens 60 Erinnerungen, die frühesten zuerst', () {
      final many = [for (var i = 0; i < 100; i++) _event('E$i', DateTime(2026, 12, 6, 9).add(Duration(minutes: i * 5)), href: 'h$i')];
      final p = plan(many);
      expect(p, hasLength(ReminderPlanner.maxPlanned));
      expect(p.first.title, 'E0');
    });
  });

  group('Meldungen', () {
    late Directory tmp;
    late FakePlatform platform;
    late MemoryNoticeStateStore store;
    late NoticeAck ack;
    late Notices notices;
    late List<NewsItem> unread;
    late List<int> marked;
    late List<String> completed;

    Notices build() => Notices(
      platform: platform,
      store: store,
      ack: ack,
      clock: () => now,
      sources: NoticeSources(
        calendar: () async => (events: <DavEvent>[], tasks: <DavTask>[]),
        unreadNews: () async => unread,
        markNewsRead: (id) async => marked.add(id),
        completeTask: (href) async => completed.add(href),
      ),
    );

    setUp(() {
      tmp = Directory.systemTemp.createTempSync('feder-notices');
      FileManager.documentsDirectory = tmp.path;
      platform = FakePlatform();
      store = MemoryNoticeStateStore();
      ack = NoticeAck(deviceId: 'aaaa');
      unread = [];
      marked = [];
      completed = [];
      stows.noticeEvents.value = true;
      stows.noticeTasks.value = true;
      stows.noticeNews.value = true;
      stows.noticeEventLead.value = 15;
      stows.username.value = 'u';
      stows.ncPassword.value = 'p';
      stows.key.value = '';
      notices = build();
    });
    tearDown(() => tmp.deleteSync(recursive: true));

    test('Termine und Aufgaben werden geplant, mit Schaltfläche', () async {
      final e = _event('Vorstand', DateTime(2026, 12, 5, 14));
      final t = DavTask(title: 'Anruf', due: DateTime(2026, 12, 6), href: 'h-task');
      final n = await notices.planCalendar(events: [e], tasks: [t]);
      expect(n, 2);
      final byTitle = {for (final s in platform.scheduled.values) s.r.title: s};
      expect(byTitle['Vorstand']!.when, DateTime(2026, 12, 5, 13, 45));
      expect(byTitle['Vorstand']!.r.actions.map((a) => a.id), ['ok', 'snooze']);
      expect(byTitle['Anruf']!.r.actions.single.id, 'done');
      expect(byTitle['Anruf']!.r.payload['href'], 'h-task');
    });

    test('Verschobener oder gelöschter Termin: alte Erinnerung wird zurückgenommen', () async {
      final e = _event('Vorstand', DateTime(2026, 12, 5, 14));
      await notices.planCalendar(events: [e], tasks: const []);
      final oldId = platform.scheduled.keys.single;
      await notices.planCalendar(events: const [], tasks: const []);
      expect(platform.scheduled, isEmpty);
      expect(platform.cancelled, contains(oldId));
    });

    test('Erinnerungen außerhalb des Abdeckungszeitraums bleiben stehen', () async {
      final far = _event('Später', DateTime(2026, 12, 15, 9));
      await notices.planCalendar(events: [far], tasks: const []);
      expect(platform.scheduled, hasLength(1));
      // Neuer Stand deckt nur bis 8.12. ab und kennt den späten Termin nicht.
      await notices.planCalendar(events: const [], tasks: const [], until: DateTime(2026, 12, 8));
      expect(platform.scheduled, hasLength(1));
      expect(platform.cancelled, isEmpty);
    });

    test('Schalter aus: alles wird zurückgenommen', () async {
      await notices.planCalendar(events: [_event('A', DateTime(2026, 12, 5, 14))], tasks: const []);
      stows.noticeEvents.value = false;
      stows.noticeTasks.value = false;
      await notices.planCalendar(events: [_event('A', DateTime(2026, 12, 5, 14))], tasks: const []);
      expect(platform.scheduled, isEmpty);
    });

    test('Auf einem anderen Gerät bestätigt: hier verschwindet die Erinnerung', () async {
      final e = _event('Vorstand', DateTime(2026, 12, 5, 14));
      await notices.planCalendar(events: [e], tasks: const []);
      expect(platform.scheduled, hasLength(1));

      // Das andere Gerät hat seine Datei geschrieben (kam per Nextcloud-Abgleich).
      Directory('${tmp.path}/_Meldungen').createSync();
      File('${tmp.path}/_Meldungen/ack.bbbb.json').writeAsStringSync(
        jsonEncode({ReminderPlanner.eventKey(e): now.millisecondsSinceEpoch}),
      );
      await notices.planCalendar(events: [e], tasks: const []);
      expect(platform.scheduled, isEmpty);
    });

    test('„OK“ in der Meldung: wird in der eigenen Datei vermerkt', () async {
      final e = _event('Vorstand', DateTime(2026, 12, 5, 14));
      final key = ReminderPlanner.eventKey(e);
      await notices.handleTap({'k': 'e', 'key': key}, 'ok');
      final f = File('${tmp.path}/_Meldungen/ack.aaaa.json');
      expect(f.existsSync(), isTrue);
      expect((jsonDecode(f.readAsStringSync()) as Map).containsKey(key), isTrue);

      // Neuer Lauf kennt die Bestätigung.
      final fresh = build();
      await fresh.planCalendar(events: [e], tasks: const []);
      expect(platform.scheduled, isEmpty);
    });

    test('„Erledigt“ bei einer Aufgabe schließt sie in Nextcloud und merkt sie sich', () async {
      final t = DavTask(title: 'Anruf', due: DateTime(2026, 12, 6), href: 'h-task');
      final key = ReminderPlanner.taskKey(t);
      await notices.handleTap({'k': 't', 'key': key, 'href': 'h-task'}, 'done');
      expect(completed, ['h-task']);
      await notices.planCalendar(events: const [], tasks: [t]);
      expect(platform.scheduled, isEmpty);
    });

    test('Antippen eines Termins öffnet und bestätigt, Antippen einer Aufgabe nur öffnen', () async {
      final opened = <Map<String, Object?>>[];
      notices.onOpen = opened.add;
      await notices.handleTap({'k': 'e', 'key': 'e:x'}, null);
      await notices.handleTap({'k': 't', 'key': 't:y', 'href': 'h'}, null);
      expect(opened, hasLength(2));
      expect(File('${tmp.path}/_Meldungen/ack.aaaa.json').readAsStringSync(), contains('e:x'));
      expect(File('${tmp.path}/_Meldungen/ack.aaaa.json').readAsStringSync(), isNot(contains('t:y')));
      expect(completed, isEmpty);
    });

    test('Bestätigungen älter als 30 Tage werden vergessen', () async {
      Directory('${tmp.path}/_Meldungen').createSync();
      File('${tmp.path}/_Meldungen/ack.bbbb.json').writeAsStringSync(
        jsonEncode({'alt': now.subtract(const Duration(days: 31)).millisecondsSinceEpoch, 'neu': now.millisecondsSinceEpoch}),
      );
      await ack.load(now: now);
      expect(ack.isAcked('alt'), isFalse);
      expect(ack.isAcked('neu'), isTrue);
    });

    group('News', () {
      // News prüfen nur, wenn angemeldet ist (loggedIn braucht den Schlüssel).
      setUp(() => stows.key.value = 'k');
      tearDown(() => stows.key.value = '');

      test('Erster Lauf meldet nichts (kein Rückstand auf einmal)', () async {
        unread = [_news(5, 'Alt 1'), _news(4, 'Alt 2')];
        await notices.checkNews();
        expect(platform.shown, isEmpty);
      });

      test('Neue Artikel werden gesammelt gemeldet', () async {
        unread = [_news(5, 'Alt')];
        await notices.checkNews();
        unread = [_news(8, 'Neu B'), _news(7, 'Neu A'), _news(5, 'Alt')];
        await notices.checkNews();
        final r = platform.shown[Notices.newsId]!;
        expect(r.title, '2 neue Nachrichten');
        expect(r.lines, ['Neu B', 'Neu A']);
        expect(r.quiet, isFalse);
        expect(r.actions.single.id, 'read');
        expect(r.payload['ids'], [7, 8]);
      });

      test('Ein neuer Artikel: Titel steht in der Meldung', () async {
        unread = [_news(5, 'Alt')];
        await notices.checkNews();
        unread = [_news(6, 'Eilmeldung'), _news(5, 'Alt')];
        await notices.checkNews();
        expect(platform.shown[Notices.newsId]!.title, 'Eilmeldung');
      });

      test('Auf anderem Gerät gelesen: Meldung schrumpft leise, dann verschwindet sie', () async {
        unread = [_news(1, 'x')];
        await notices.checkNews();
        unread = [_news(3, 'C'), _news(2, 'B'), _news(1, 'x')];
        await notices.checkNews();
        expect(platform.shown[Notices.newsId]!.title, '2 neue Nachrichten');

        unread = [_news(3, 'C'), _news(1, 'x')]; // B anderswo gelesen
        await notices.checkNews();
        final r = platform.shown[Notices.newsId]!;
        expect(r.title, 'C');
        expect(r.quiet, isTrue);

        unread = [_news(1, 'x')]; // C auch gelesen
        await notices.checkNews();
        expect(platform.shown, isEmpty);
      });

      test('Unverändert: keine zweite Meldung', () async {
        unread = [_news(1, 'x')];
        await notices.checkNews();
        unread = [_news(2, 'Neu'), _news(1, 'x')];
        await notices.checkNews();
        platform.shown.clear(); // weggewischt
        await notices.checkNews();
        expect(platform.shown, isEmpty);
      });

      test('Schaltfläche „Gelesen“ markiert alle gemeldeten Artikel', () async {
        await notices.handleTap({'k': 'n', 'ids': [7, 8]}, 'read');
        expect(marked, [7, 8]);
      });

      test('Antippen öffnet die Lesestube', () async {
        Map<String, Object?>? opened;
        notices.onOpen = (p) => opened = p;
        await notices.handleTap({'k': 'n', 'ids': [7]}, null);
        expect(opened?['k'], 'n');
        expect(marked, isEmpty);
      });

      test('Schalter aus: bestehende Meldung wird entfernt', () async {
        unread = [_news(1, 'x')];
        await notices.checkNews();
        unread = [_news(2, 'Neu'), _news(1, 'x')];
        await notices.checkNews();
        expect(platform.shown, isNotEmpty);
        stows.noticeNews.value = false;
        await notices.checkNews();
        expect(platform.shown, isEmpty);
      });

      test('Abruffehler bricht still ab und behält den Stand', () async {
        unread = [_news(1, 'x')];
        await notices.checkNews();
        final failing = Notices(
          platform: platform,
          store: store,
          ack: ack,
          clock: () => now,
          sources: NoticeSources(
            calendar: () async => (events: <DavEvent>[], tasks: <DavTask>[]),
            unreadNews: () async => throw const NewsException('offline'),
            markNewsRead: (_) async {},
            completeTask: (_) async {},
          ),
        );
        await failing.checkNews();
        expect(platform.shown, isEmpty);
        expect((await store.read())['newsLast'], 1);
      });
    });
  });
}
