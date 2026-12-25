import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/ai/ai_briefing.dart';
import 'package:saber/data/move/move_config.dart';
import 'package:saber/data/move/move_health.dart';
import 'package:saber/data/move/move_health_service.dart';
import 'package:saber/data/move/move_repo.dart';
import 'package:saber/data/move/move_report.dart';

import 'move_sync_test.dart' show MemExchange, MemStore;

final _now = DateTime(2030, 1, 14, 12);
String _day(int back) => moveDateKey(DateTime(2030, 1, 14 - back));

void main() {
  late MoveRepo repo;

  Future<void> put(int back, String type, String device, String app, Object value) => repo.set(MoveHealth.key(_day(back), type, device, app), value);

  setUp(() async {
    repo = MoveRepo(store: MemStore(), exchange: MemExchange({}), device: () => 'aaaa');
    await repo.setAll({
      'mainDevice': 'aaaa',
      'goal/w': const MoveGoal(id: 'w', name: 'Runde', perWeek: 2, distanceKm: 4).toJson(),
    });
  });

  test('je Tag genau eine Quelle, nie addiert; Ersatz nur, wenn oben nichts ist', () async {
    await put(0, 'steps', 'aaaa', 'uhr', 4000);
    await put(0, 'steps', 'aaaa', 'handy', 3000);
    await put(0, 'steps', 'bbbb', 'uhr', 9000);
    var h = MoveHealth(repo.state);
    expect(h.stepsOn(_now), 4000, reason: 'ohne Wahl: Hauptgerät, größter Wert');
    await repo.set('src/steps', ['aaaa|handy', 'aaaa|uhr']);
    h = MoveHealth(repo.state);
    expect(h.stepsOn(_now), 3000);
    await put(1, 'steps', 'aaaa', 'uhr', 5000);
    h = MoveHealth(repo.state);
    expect(h.stepsOn(DateTime(2030, 1, 13)), 5000, reason: 'oben fehlt an dem Tag, Ersatz springt ein');
    expect(h.sources(MoveGroup.steps).map((s) => s.id), ['aaaa|handy', 'aaaa|uhr', 'bbbb|uhr']);
  });

  test('Runde ab 90 Prozent zählt, darunter wird nachgefragt, Haken zählt nicht doppelt', () async {
    await put(0, 'walks', 'aaaa', 'uhr', [
      [600, 650, 3700],
    ]);
    await put(1, 'walks', 'aaaa', 'uhr', [
      [600, 640, 3000],
    ]);
    await repo.set('done/w/${_day(0)}', true);
    final r = MoveHealth(repo.state).recognize(DateTime(2030, 1, 8), DateTime(2030, 1, 15));
    expect(r.sure['w'], [DateTime(2030, 1, 14)]);
    expect(r.ask.single.$2.meters, 3000);
    expect(moveAllDone(repo.state, DateTime(2030, 1, 8), DateTime(2030, 1, 15))['w'], hasLength(1));
    await repo.set('nowalk/w/${_day(1)}', true);
    expect(MoveHealth(repo.state).recognize(DateTime(2030, 1, 8), DateTime(2030, 1, 15)).ask, isEmpty);
  });

  test('Mittel der Woche gegen die Vorwoche', () async {
    for (var i = 0; i < 7; i++) {
      await put(i, 'weight', 'aaaa', 'waage', 80.0);
      await put(i + 7, 'weight', 'aaaa', 'waage', 82.0);
    }
    final a = MoveHealth(repo.state).average('weight', _now)!;
    expect(a.value, 80);
    expect(a.before, 82);
  });

  test('Bericht: Gesundheit vertraulich, nicht gespeichert und nur mit Schalter im KI-Text', () async {
    await put(0, 'weight', 'aaaa', 'waage', 80.5);
    await put(0, 'bp', 'aaaa', 'uhr', [121, 79]);
    final report = buildMoveReport(range: BriefingRange.week, now: _now, state: repo.state);
    expect(report.health!.private, isTrue);
    expect(report.health!.rows.map((r) => r.text), containsAll(['80,5 kg', '121/79']));
    expect(briefingPlain(BriefingRange.week, [report.movement, report.health!]), isNot(contains('80,5')));
    final saved = SavedBriefing(range: BriefingRange.week, time: _now, sections: [report.movement, report.health!]).toJson();
    expect('$saved', isNot(contains('80,5')));
    final input = BriefingInput(range: BriefingRange.week, today: _now, movement: report.aiMovement, health: report.aiHealth);
    expect(AiBriefing.request(input), isNot(contains('80,5')));
    expect(AiBriefing.request(input), isNot(contains('Bewegung:')));
    expect(AiBriefing.request(input, health: true), contains('80,5 kg'));
    expect(AiBriefing.request(input, movement: true), isNot(contains('80,5')));
  });

  test('Health Connect: erstes Mal 30 Tage, danach nachlesen; gleiche Werte ändern nichts', () async {
    await repo.set('work/1', {'free': true});
    expect(MoveHealthService.daysToRead(repo, 'aaaa', _now), 30);
    MoveHealthService.source = (days) async => {
      'state': 'ok',
      'rows': [
        {'d': _day(0), 't': 'steps', 'a': 'uhr', 'v': 1200},
      ],
      'labels': {'uhr': 'Uhren-App'},
    };
    final ranked = <String>[];
    MoveHealthService.rank = (apps) async => ranked.addAll(apps);
    expect(await MoveHealthService.refresh(repo, force: true, now: _now), isTrue);
    expect(MoveHealth(repo.state).stepsOn(_now), 1200);
    expect(MoveHealth(repo.state).appLabel('uhr'), 'Uhren-App');
    expect(ranked, ['uhr']);
    expect(MoveHealthService.daysToRead(repo, 'aaaa', _now), 3);
    final stamp = repo.state.highest;
    await MoveHealthService.refresh(repo, force: true, now: _now);
    expect(repo.state.highest, stamp);
  });
}
