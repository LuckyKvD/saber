import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/day_line.dart';
import 'package:saber/components/trophy_watcher.dart';
import 'package:saber/data/day_log.dart';
import 'package:saber/data/diary_export.dart';
import 'package:saber/data/move/achievements.dart';
import 'package:saber/data/move/health_findings.dart';
import 'package:saber/data/move/move_health.dart';
import 'package:saber/data/move/move_repo.dart';

import 'move_sync_test.dart' show MemExchange, MemStore;

void main() {
  test('Pokale aus Schritten, Serie und Blutdruck', () async {
    final repo = MoveRepo(store: MemStore(), exchange: MemExchange({}), device: () => 'aaaa');
    await repo.load();
    final day = DateTime(2030, 3, 10);
    await repo.set('health/goal/steps', 8000);
    await repo.set('health/goal/sys', 130);
    await repo.set('health/goal/dia', 85);
    for (var i = 0; i < 3; i++) {
      await repo.set(MoveHealth.key('2030-03-${(10 - i).toString().padLeft(2, '0')}', 'steps', 'aaaa', MoveHealth.manual), 8100);
    }
    await repo.set(MoveHealth.key('2030-03-10', 'bp', 'aaaa', MoveHealth.manual), [120, 80]);
    final log = DayLog(trophies: [for (final t in trophiesFor(repo.state, day, read: true)) t.id]);
    expect(log.trophies, ['goal', 'streak3', 'bp', 'weekend', 'read']);
    expect(DayLog(trophies: trophiesFor(repo.state, DateTime(2030, 4, 1)).map((t) => t.id).toList()).awarded.single.quiet, isTrue);
  });

  test('Zusammenführen: Wetter bleibt, Fortschritt wächst, höhere Stufe zählt', () {
    final a = DayLog.fromJson({'health': {'steps': 4000}, 'wx': {'c': 1, 'min': 2, 'max': 9}, 'wxAt': 10, 'films': {'Film': 40}, 'trophies': ['walk', 'dabei']});
    final b = DayLog.fromJson({'health': {'steps': 9000}, 'wx': {'c': 3, 'min': 0, 'max': 4}, 'wxAt': 20, 'films': {'Film': 20}, 'trophies': ['goal']});
    final m = a.merge(b);
    expect(m.health['steps'], 9000);
    expect(m.weather!.tmax, 9);
    expect(m.films['Film'], 40);
    expect(m.awarded.map((t) => t.id), ['goal']);
  });

  test('Gefeiert wird gestern alles und heute nur Echtes, jeweils einmal', () {
    final now = DateTime(2030, 3, 10);
    final logs = {DateTime(2030, 3, 1): DayLog(trophies: ['goal']), DateTime(2030, 3, 5): DayLog(trophies: ['goal'])};
    final goal = logs[DateTime(2030, 3, 1)]!.awarded.single;
    expect(timesReached(logs, goal, DateTime(2030, 3, 5)), 2);
    expect(timesReached(logs, goal, DateTime(2030, 3, 2)), 1);
    expect(timesText(1), 'Zum ersten Mal erreicht');
    expect(timesText(3), 'Zum 3. Mal erreicht');
    final open = openTrophies(DayLog(trophies: ['dabei']), DayLog(trophies: ['dabei']), now, {});
    expect(open.single.$1, DateTime(2030, 3, 9));
    expect(openTrophies(DayLog(trophies: ['dabei']), null, now, {'2030-03-09:dabei'}), isEmpty);
  });

  test('Erste Zeile DATUM wird abgetrennt', () {
    expect(HealthFindings.splitDate('DATUM: 2020-05-04\nText').date, DateTime(2020, 5, 4));
    expect(HealthFindings.splitDate('DATUM: unbekannt\nText').text, 'Text');
    expect(HealthFindings.splitDate('Text').text, 'Text');
  });

  test('Tageszeile für die PDF ohne fremde Zeichen', () {
    final log = DayLog(health: {'steps': 9000}, films: {'Ω – …': 100}, trophies: ['goal']);
    final text = DiaryExport.dayText(log);
    expect(text, contains('9000 Schritte  |  ? - ... 100 %  |  Pokale: Tagesziel'));
    expect(DiaryExport.dayText(log, health: false), '? - ... 100 %');
  });

  testWidgets('Tageszeile zeigt Werte, ausgeblendet nur noch Medien', (t) async {
    final log = DayLog(health: {'steps': 9000}, films: {'Film': 100}, trophies: ['goal']);
    await t.pumpWidget(MaterialApp(home: Scaffold(body: DayLine(log))));
    expect(find.text('9000 Schritte'), findsOneWidget);
    expect(find.byType(TrophyIcon), findsOneWidget);
    await t.pumpWidget(MaterialApp(home: Scaffold(body: DayLine(log, health: false))));
    expect(find.text('9000 Schritte'), findsNothing);
    expect(find.text('Film 100 %'), findsOneWidget);
  });
}
