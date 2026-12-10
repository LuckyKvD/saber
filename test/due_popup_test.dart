import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/notify/due_dialog.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/flavor_config.dart';
import 'package:saber/data/notify/notice_ack.dart';
import 'package:saber/data/notify/notices.dart';
import 'package:saber/data/notify/reminder_planner.dart';
import 'package:saber/data/tasks/nextcloud_dav.dart';

import 'notices_test.dart' show FakePlatform;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  FlavorConfig.setup();

  final now = DateTime(2026, 12, 10, 14);
  late Directory tmp;
  late FakePlatform platform;
  late MemoryNoticeStateStore store;
  late List<String> completed;
  late Notices notices;

  List<Object?> entry(String key, DateTime when, {bool task = false, String href = ''}) =>
      [key, when.millisecondsSinceEpoch, 'Titel $key', 'Text', task ? 1 : 0, href, ''];

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('feder-due');
    FileManager.documentsDirectory = tmp.path;
    platform = FakePlatform();
    store = MemoryNoticeStateStore();
    completed = [];
    notices = Notices(
      platform: platform,
      store: store,
      ack: NoticeAck(deviceId: 'aaaa'),
      clock: () => now,
      sources: NoticeSources(
        calendar: () async => (events: <DavEvent>[], tasks: <DavTask>[]),
        unreadNews: () async => [],
        markNewsRead: (_) async {},
        completeTask: (href) async => completed.add(href),
      ),
    );
  });

  tearDown(() => tmp.deleteSync(recursive: true));

  test('Fällig sind nur erreichte, nicht zu alte Einträge', () async {
    store.data = {
      'cal': [
        entry('jetzt', now.subtract(const Duration(minutes: 2))),
        entry('spaeter', now.add(const Duration(minutes: 5))),
        entry('uralt', now.subtract(const Duration(hours: 7))),
      ],
    };
    final due = await notices.dueNow();
    expect(due.map((d) => d.key), ['jetzt']);
  });

  test('OK bestätigt: nicht mehr fällig, Systemmeldung zurückgenommen', () async {
    store.data = {'cal': [entry('a', now.subtract(const Duration(minutes: 1)))]};
    final d = (await notices.dueNow()).single;
    await notices.answerDue(d);
    expect(await notices.dueNow(), isEmpty);
    expect(platform.cancelled, contains(ReminderPlanner.idFor('a')));
    expect(completed, isEmpty);
  });

  test('Erledigt schließt die Aufgabe in Nextcloud', () async {
    store.data = {'cal': [entry('t', now.subtract(const Duration(minutes: 1)), task: true, href: '/tasks/1.ics')]};
    final d = (await notices.dueNow()).single;
    await notices.answerDue(d, done: true);
    expect(completed, ['/tasks/1.ics']);
    expect(await notices.dueNow(), isEmpty);
  });

  test('Verschieben: weg bis zur neuen Zeit, dann wieder da; Systemmeldung neu geplant', () async {
    store.data = {'cal': [entry('s', now.subtract(const Duration(minutes: 1)))]};
    final d = (await notices.dueNow()).single;
    await notices.snoozeDue(d, const Duration(minutes: 30));
    expect(await notices.dueNow(), isEmpty);
    final planned = platform.scheduled[ReminderPlanner.idFor('snooze:s')];
    expect(planned?.when, now.add(const Duration(minutes: 30)));

    // 31 Minuten später ist sie wieder fällig.
    final later = Notices(
      platform: platform,
      store: store,
      ack: NoticeAck(deviceId: 'aaaa'),
      clock: () => now.add(const Duration(minutes: 31)),
      sources: notices.sources,
    );
    final again = await later.dueNow();
    expect(again.map((e) => e.key), ['s']);
    expect(again.single.snoozed, isTrue);
  });

  test('Morgen früh: bis 8:00 Uhr des nächsten Tages', () {
    expect(untilTomorrowMorning(DateTime(2026, 12, 10, 14)), const Duration(hours: 18));
  });

  testWidgets('Fenster: Aufgabe zeigt Erledigt, Verschieben bietet Zeiten an', (tester) async {
    DueChoice? got;
    final item = DueItem(key: 'k', at: now, title: 'Müll rausbringen', body: 'Heute', isTask: true, href: '/x');
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (c) => TextButton(onPressed: () async => got = await showDueDialog(c, item, now: now), child: const Text('auf')),
        ),
      ),
    );
    await tester.tap(find.text('auf'));
    await tester.pumpAndSettle();
    expect(find.text('Müll rausbringen'), findsOneWidget);
    expect(find.byKey(const Key('due-done')), findsOneWidget);
    await tester.tap(find.byKey(const Key('due-snooze')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('due-snooze-30')));
    await tester.pumpAndSettle();
    expect((got as DueSnooze).by, const Duration(minutes: 30));
  });

  testWidgets('Fenster: Termin hat nur OK und Verschieben', (tester) async {
    final item = DueItem(key: 'k', at: now, title: 'Zahnarzt', body: '', isTask: false);
    await tester.pumpWidget(MaterialApp(home: Builder(builder: (c) => TextButton(onPressed: () => showDueDialog(c, item, now: now), child: const Text('auf')))));
    await tester.tap(find.text('auf'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('due-done')), findsNothing);
    expect(find.byKey(const Key('due-ok')), findsOneWidget);
  });
}
