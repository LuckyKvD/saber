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

  test('Nach fünf Tagen mit erreichtem Schrittziel gibt es einen Ruhetag', () async {
    final now = DateTime(2030, 1, 7, 9);
    Future<void> steps(int day, int v) => repo.set(MoveHealth.key(moveDateKey(DateTime(2030, 1, day)), 'steps', 'aaaa', 'uhr'), v);
    for (var d = 3; d <= 6; d++) {
      await steps(d, 11000);
    }
    expect(restHint(repo.state, now), isNull);
    await steps(2, 11000);
    expect(activeStreak(repo.state, now), 5);
    expect(restHint(repo.state, now), contains('5 Tage'));
    await steps(6, 2000);
    expect(restHint(repo.state, now), isNull);
  });

  test('Hinweise gehen in die KI-Zeilen ein und lassen sich vergessen', () async {
    final now = DateTime(2030, 1, 7, 9);
    await addHealthWish(repo, 'lieber Radfahren', now);
    expect(restAndWishLines(repo.state, now).join(), contains('lieber Radfahren'));
    await removeHealthWish(repo, healthWishes(repo.state).single.id);
    expect(restAndWishLines(repo.state, now), isEmpty);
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
