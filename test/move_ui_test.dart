import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/calendar/cal_model.dart';
import 'package:saber/data/flavor_config.dart';
import 'package:saber/data/move/move_config.dart';
import 'package:saber/data/move/move_repo.dart';
import 'package:saber/pages/move/move_page.dart';
import 'package:saber/pages/move/move_setup.dart';

import 'move_sync_test.dart' show MemExchange, MemStore;

void main() {
  setUpAll(FlavorConfig.setup);

  late MoveRepo repo;
  setUp(() {
    repo = MoveRepo(store: MemStore(), exchange: MemExchange({}), device: () => 'aaaa');
    moveCalendars = () async => const [
      CalCalendar(url: 'https://example.invalid/a/', name: 'Privat'),
      CalCalendar(url: 'overlay:sub:1', name: 'Abo', readOnly: true),
    ];
  });

  Future<void> pump(WidgetTester t, Widget w) async {
    t.view.physicalSize = const Size(800, 1600);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(home: Scaffold(body: w)));
    await t.pumpAndSettle();
  }

  testWidgets('Assistent: fünf Schritte, überspringen schreibt nichts', (t) async {
    await pump(t, MovePage(repo: repo, device: 'aaaa'));
    await t.tap(find.byKey(const Key('move-setup')));
    await t.pumpAndSettle();
    expect(MoveStep.values.length, 5);
    for (var i = 0; i < 4; i++) {
      await t.tap(find.byKey(const Key('move-skip')));
      await t.pumpAndSettle();
    }
    await t.tap(find.byKey(const Key('move-next')));
    await t.pumpAndSettle();
    expect(repo.state.records, isEmpty);
    expect(find.byKey(const Key('move-setup')), findsOneWidget);
  });

  testWidgets('Arbeit auf Montag bis Freitag übernehmen', (t) async {
    await pump(t, MoveSetupPage(repo: repo));
    await t.tap(find.byKey(const Key('move-work-1')));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const Key('move-work-to')), '15');
    await t.tap(find.byKey(const Key('move-work-weekdays')));
    await t.pump();
    await t.tap(find.byKey(const Key('move-dialog-ok')));
    await t.pumpAndSettle();
    expect([for (var i = 1; i <= 7; i++) repo.state.work(i)?.toMin], [15, 15, 15, 15, 15, null, null]);
  });

  testWidgets('Geschützte Zeit und freie Abende', (t) async {
    await pump(t, MoveSetupPage(repo: repo, first: MoveStep.family));
    await t.tap(find.byKey(const Key('move-block-add')));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const Key('move-block-name')), 'Beispiel');
    await t.tap(find.byKey(const Key('move-block-day-3')));
    await t.pump();
    await t.tap(find.byKey(const Key('move-dialog-ok')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('move-evenings-more')));
    await t.pumpAndSettle();
    expect(repo.state.blocks.single.weekdays, [3]);
    expect(repo.state.freeEvenings, 1);
  });

  testWidgets('Kalender: Abo fragt nach, dienstlich und Fitnesskalender', (t) async {
    await pump(t, MoveSetupPage(repo: repo, first: MoveStep.calendars));
    expect(find.textContaining('Bitte wählen'), findsOneWidget);
    await t.tap(find.byKey(const Key('move-duty-https://example.invalid/a/')));
    await t.pumpAndSettle();
    expect(repo.state.calRule('https://example.invalid/a/')!.duty, isTrue);
    await t.tap(find.byKey(const Key('move-fitness-calendar')));
    await t.pumpAndSettle();
    await t.tap(find.text('Privat').last);
    await t.pumpAndSettle();
    expect(repo.state.fitnessCalendar, 'https://example.invalid/a/');
  });

  testWidgets('Vorhaben mit Strecke: Dauer wird berechnet', (t) async {
    await pump(t, MoveSetupPage(repo: repo, first: MoveStep.goals));
    await t.tap(find.byKey(const Key('move-goal-walk')));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const Key('move-goal-km')), '4');
    await t.pumpAndSettle();
    expect(find.text('Dauer: 48 Minuten'), findsOneWidget);
    await t.tap(find.byKey(const Key('move-dialog-ok')));
    await t.pumpAndSettle();
    expect(repo.state.goals.single.duration, 48);
  });

  testWidgets('Alle Bewegungsdaten löschen erst nach Rückfrage', (t) async {
    await repo.set('freeEvenings', 2);
    await pump(t, MovePage(repo: repo, device: 'aaaa'));
    await t.tap(find.descendant(of: find.byKey(const Key('move-section')), matching: find.text('Einrichten')));
    await t.pumpAndSettle();
    await t.scrollUntilVisible(find.byKey(const Key('move-wipe')), 200, scrollable: find.byType(Scrollable).first);
    await t.tap(find.byKey(const Key('move-wipe')));
    await t.pumpAndSettle();
    expect(repo.state.freeEvenings, 2);
    await t.tap(find.byKey(const Key('move-wipe-confirm')));
    await t.pumpAndSettle();
    expect(repo.state.freeEvenings, 0);
  });

  testWidgets('Abgleich-Seite: Gerät benennen und Hauptgerät', (t) async {
    await repo.set('freeEvenings', 2);
    await repo.sync();
    await pump(t, MoveSyncPage(repo: repo, device: 'aaaa'));
    await t.tap(find.byKey(const Key('move-device-rename')));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const Key('move-device-name')), 'Großes Gerät');
    await t.tap(find.byKey(const Key('move-device-ok')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('move-main-device')));
    await t.pumpAndSettle();
    expect(repo.state.deviceName('aaaa'), 'Großes Gerät');
    expect(repo.state.mainDevice, 'aaaa');
  });
}
