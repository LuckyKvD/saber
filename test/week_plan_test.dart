import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/flavor_config.dart';
import 'package:saber/data/move/health_rest.dart';
import 'package:saber/data/move/move_health.dart';
import 'package:saber/data/move/move_config.dart';
import 'package:saber/data/move/move_repo.dart';
import 'package:saber/data/move/week_plan.dart';
import 'package:saber/pages/move/week_card.dart';

import 'move_sync_test.dart' show MemExchange, MemStore;
import 'move_week_test.dart' show FakeSources;

void main() {
  setUpAll(FlavorConfig.setup);

  late MoveRepo repo;

  setUp(() async {
    repo = MoveRepo(store: MemStore(), exchange: MemExchange({}), device: () => 'aaaa');
    await repo.setAll({
      'goal/w': const MoveGoal(id: 'w', name: 'Runde', minutes: 60, perWeek: 2).toJson(),
      // Vorige Woche (31.12.2029 bis 6.1.2030) und diese Woche. Alle Werte erfunden.
      'done/w/2029-12-31': true,
      'done/w/2030-01-06': true,
      'done/w/2030-01-07': true,
    });
  });

  test('Nächste Meldung: Montag zur Uhrzeit, sonst eine Woche später', () {
    expect(nextPlanTime(DateTime(2030, 1, 7, 7), 8 * 60), DateTime(2030, 1, 7, 8));
    expect(nextPlanTime(DateTime(2030, 1, 7, 8), 8 * 60), DateTime(2030, 1, 14, 8));
    expect(nextPlanTime(DateTime(2030, 1, 13, 23), 8 * 60), DateTime(2030, 1, 14, 8));
  });

  test('Rückblick zählt nur die vorige Woche', () {
    expect(lastWeekRows(repo.state, DateTime(2030, 1, 7, 9)).first, ('Runde', '2 von 2'));
  });

  test('Die KI bekommt Rückblick, Vorhaben und freie Zeiten', () async {
    final lines = await weekContext(repo, DateTime(2030, 1, 7, 8), sources: FakeSources());
    expect(lines.join('\n'), contains('Vorige Woche: Runde 2 von 2'));
    expect(lines.join('\n'), contains('Vorhaben: Runde 2× je Woche'));
    expect(lines.join('\n'), contains('Freie Zeitfenster diese Woche'));
  });

  test('Der Ruhetag richtet sich nach den Vitalwerten', () async {
    final now = DateTime(2030, 3, 1, 9);
    Future<void> put(String type, int ago, int v) => repo.set(MoveHealth.key(moveDateKey(DateTime(2030, 3, 1 - ago)), type, 'aaaa', 'uhr'), v);
    expect(recoveryStatus(repo.state, now), contains('zu wenig Vitalwerte'));
    for (var i = 1; i <= 20; i++) {
      await put('rhr', i, 55);
      await put('sleep', i, 420);
      await put('steps', i, 11000);
    }
    // Viele aktive Tage allein genügen nicht.
    await put('rhr', 0, 55);
    await put('sleep', 0, 420);
    expect(restHint(repo.state, now), isNull);
    expect(recoveryStatus(repo.state, now), contains('kein Ruhetag'));
    // Ein leichtes Zeichen nach aktiven Tagen.
    await put('rhr', 0, 60);
    expect(restHint(repo.state, now), contains('Ruhepuls höher'));
    await put('steps', 1, 100);
    expect(restHint(repo.state, now), isNull);
    // Zwei Zeichen auch ohne aktive Tage.
    await put('sleep', 0, 360);
    expect(restHint(repo.state, now), allOf(contains('Ruhepuls'), contains('Schlaf')));
  });

  test('Hinweise gehen in die KI-Zeilen ein und lassen sich vergessen', () async {
    final now = DateTime(2030, 1, 7, 9);
    await addHealthWish(repo, 'lieber Radfahren', now);
    expect(restAndWishLines(repo.state, now).join(), contains('lieber Radfahren'));
    await removeHealthWish(repo, healthWishes(repo.state).single.id);
    expect(restAndWishLines(repo.state, now).join(), isNot(contains('Radfahren')));
  });

  testWidgets('Karte zeigt Schalter und Rückblick', (t) async {
    await t.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(child: WeekPlanCard(repo: repo, sources: FakeSources())))));
    expect(find.byKey(const Key('week-ai')), findsNothing);
    await t.tap(find.byKey(const Key('week-toggle')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('week-ai')), findsOneWidget);
    expect(find.text('Vorige Woche'), findsOneWidget);
    expect(find.text('2 von 2'), findsOneWidget);
  });
}
