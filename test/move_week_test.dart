import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/calendar/cal_model.dart';
import 'package:saber/data/flavor_config.dart';
import 'package:saber/data/move/move_config.dart';
import 'package:saber/data/move/move_repo.dart';
import 'package:saber/pages/home/dash/dash_move.dart';
import 'package:saber/pages/move/move_week.dart';

import 'move_sync_test.dart' show MemExchange, MemStore;

const fit = 'https://example.invalid/fit/';

/// Montag, 7. Januar 2030, 08:00. Alle Werte erfunden.
class FakeSources extends MoveSources {
  final events = <CalOccurrence>[];
  final created = <String>[];
  var moved = 0;

  @override
  DateTime now() => DateTime(2030, 1, 7, 8);
  @override
  Future<List<CalOccurrence>> occurrences(DateTime from, DateTime to) async => [...events];
  @override
  Future<List<CalCalendar>> calendars() async => const [CalCalendar(url: fit, name: 'Fitness')];
  @override
  Future<Set<String>> myAddresses() async => {};
  @override
  Future<({int steps, int goal})?> steps() async => null;
  @override
  bool? dry(DateTime start, DateTime end) => null;

  void add(String uid, String cal, String title, DateTime a, DateTime b) => events.add(
    CalOccurrence(CalEvent(uid: uid, href: '$cal$uid.ics', calendarUrl: cal, title: title, start: a, end: b, allDay: false), a, b),
  );

  @override
  Future<String> createEvent(CalCalendar cal, String title, DateTime start, DateTime end) async {
    final uid = 'neu${created.length}';
    created.add(title);
    add(uid, cal.url, title, start, end);
    return uid;
  }

  @override
  Future<void> moveEvent(String uid, DateTime start, DateTime end) async {
    moved++;
    final old = events.firstWhere((e) => e.event.uid == uid);
    events.remove(old);
    add(uid, old.event.calendarUrl, old.event.title, start, end);
  }
}

void main() {
  setUpAll(FlavorConfig.setup);

  late MoveRepo repo;
  late FakeSources src;

  setUp(() async {
    repo = MoveRepo(store: MemStore(), exchange: MemExchange({}), device: () => 'aaaa');
    src = FakeSources();
    await repo.setAll({
      'fitnessCal': fit,
      'goal/w': const MoveGoal(id: 'w', name: 'Runde', minutes: 60).toJson(),
    });
  });

  Future<void> pump(WidgetTester t, Widget w) async {
    t.view.physicalSize = const Size(800, 2400);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(child: w))));
    await t.pumpAndSettle();
  }

  testWidgets('Übernehmen trägt in den Fitnesskalender ein, der Vorschlag verschwindet', (t) async {
    await pump(t, MoveWeekView(repo: repo, sources: src));
    expect(find.text('Runde: 0 von 1'), findsOneWidget);
    await t.tap(find.byKey(const Key('move-take-w-0')));
    await t.pumpAndSettle();
    expect(src.created, ['Runde']);
    expect(repo.state.withPrefix('planned/'), hasLength(1));
    expect(find.byKey(const Key('move-take-w-0')), findsNothing);
    expect(find.text('Runde: 0 von 1 · 1 geplant'), findsOneWidget);
    // Im Kalender gelöscht: gilt als nicht geplant und wird nicht neu angelegt.
    src.events.clear();
    await repo.set('freeEvenings', 1);
    await t.pumpAndSettle();
    expect(find.byKey(const Key('move-take-w-0')), findsOneWidget);
    expect(src.created, hasLength(1));
  });

  testWidgets('Diese Woche nicht', (t) async {
    await pump(t, MoveWeekView(repo: repo, sources: src));
    await t.tap(find.byKey(const Key('move-skip-w-0')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('move-take-w-0')), findsNothing);
    expect(find.textContaining('keine Vorschläge'), findsOneWidget);
  });

  testWidgets('Kommt ein Termin dazwischen, wird nur auf Tipp verschoben', (t) async {
    src.add('a', fit, 'Runde', DateTime(2030, 1, 8, 10), DateTime(2030, 1, 8, 11));
    src.add('b', 'https://example.invalid/c/', 'Besprechung', DateTime(2030, 1, 8, 10, 30), DateTime(2030, 1, 8, 12));
    await pump(t, MoveWeekView(repo: repo, sources: src));
    expect(src.moved, 0);
    await t.tap(find.byKey(const Key('move-replace-a')));
    await t.pumpAndSettle();
    expect(src.moved, 1);
    expect(find.byKey(const Key('move-replace-a')), findsNothing);
  });

  testWidgets('Abhaken rückwirkend zählt im Wochenstand', (t) async {
    await pump(t, MoveWeekView(repo: repo, sources: src));
    await t.tap(find.byKey(const Key('move-status-w')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('move-done-day-0')));
    await t.pumpAndSettle();
    expect(repo.state.value('done/w/2030-01-07'), isTrue);
    expect(find.text('Runde: 1 von 1'), findsOneWidget);
  });

  testWidgets('Widget in kleinster Größe: Stand und nächste Bewegung', (t) async {
    src.add('a', fit, 'Runde', DateTime(2030, 1, 8, 10), DateTime(2030, 1, 8, 11));
    await t.pumpWidget(MaterialApp(home: Scaffold(body: SizedBox(width: 160, height: 56, child: DashMoveCard(repo: repo, sources: src)))));
    await t.pumpAndSettle();
    expect(find.text('Runde 0/1'), findsOneWidget);
    expect(find.text('Di 10:00 Runde'), findsOneWidget);
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox());
  });
}
