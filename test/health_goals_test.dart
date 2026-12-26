import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/flavor_config.dart';
import 'package:saber/data/move/health_coach.dart';
import 'package:saber/data/move/health_findings.dart';
import 'package:saber/data/move/health_goals.dart';
import 'package:saber/data/move/move_config.dart';
import 'package:saber/data/move/move_health.dart';
import 'package:saber/data/move/move_health_service.dart';
import 'package:saber/data/move/move_repo.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/pages/move/health_page.dart';

import 'health_findings_test.dart' show MemFindings;
import 'move_sync_test.dart' show MemExchange, MemStore;

final _now = DateTime(2030, 1, 14, 12);
final _today = moveDateKey(_now);

void main() {
  FlavorConfig.setup();
  late MoveRepo repo;

  setUp(() async {
    HealthFindings.files = MemFindings();
    repo = MoveRepo(store: MemStore(), exchange: MemExchange({}), device: () => 'aaaa');
    await repo.set('mainDevice', 'aaaa');
  });

  Future<void> put(String type, String app, Object value) => repo.set(MoveHealth.key(_today, type, 'aaaa', app), value);

  test('Nachgetragenes gilt vor Messungen und ist keine eigene Quelle', () async {
    await put('weight', 'waage', 90.0);
    await put('weight', MoveHealth.manual, 88.5);
    final h = MoveHealth(repo.state);
    expect(h.value('weight', _now), 88.5);
    expect(h.sources(MoveGroup.body).map((s) => s.app), ['waage']);
    expect(MoveHealthService.daysToRead(repo, 'aaaa', _now), 3);
  });

  test('Korridor zwischen 5 Prozent im Jahr und 10 Prozent im Halbjahr', () {
    final plan = WeightPlan(100, 90, DateTime(2030, 1, 14));
    expect(plan.earliest, DateTime(2030, 1, 14 + 7 * 26));
    expect(plan.latest, DateTime(2030, 1, 14 + 7 * 104));
    expect(plan.status(100, DateTime(2030, 1, 14)), 'im Korridor');
    expect(plan.status(100, DateTime(2030, 4, 14)), 'langsamer als der Korridor');
    expect(plan.status(92, DateTime(2030, 2, 14)), 'schneller als der Korridor');
    expect(plan.status(90, DateTime(2030, 2, 14)), 'Ziel erreicht');
  });

  test('Ziele werden gegen die Werte gerechnet', () async {
    await repo.setAll(HealthGoals(steps: 8000, weight: 80, weightStart: 90, since: _now, sys: 135, dia: 85).toValues());
    await put('steps', 'uhr', 4000);
    await put('bp', 'manschette', [130, 80]);
    await put('weight', 'waage', 85.0);
    final p = {for (final g in healthProgress(repo.state, _now)) g.id: g};
    expect(p['steps']!.progress, 0.5);
    expect(p['steps']!.reached, isFalse);
    expect(p['bp']!.reached, isTrue);
    expect(p['weight']!.progress, 0.5);
    final lines = healthLines(repo.state, _now).join('\n');
    expect(lines, contains('Ziel Gewicht: 80,0 kg'));
    expect(lines, isNot(contains('aaaa')));
    expect(lines, isNot(contains('waage')));
  });

  test('Handeingabe prüft Grenzen', () {
    expect(parseManual('bp', '130/85'), [130, 85]);
    expect(parseManual('bp', '85/130'), isNull);
    expect(parseManual('temp', '36,8'), 36.8);
    expect(parseManual('temp', '368'), isNull);
    expect(parseManual('weight', 'abc'), isNull);
  });

  test('Einschätzung wird gespeichert und lässt sich löschen', () async {
    HealthCoach.ask = (s, u) async => ' Antwort ';
    await HealthCoach.create(repo, ['Gewicht: 7 Tage 85,0 kg'], _now, weekly: true);
    final r = HealthCoach.reports(repo).single;
    expect(r.text, 'Antwort');
    expect(r.weekly, isTrue);
    expect(r.id, 'week-2030-01-14');
    await HealthCoach.delete(repo, r.id);
    expect(HealthCoach.reports(repo), isEmpty);
  });

  testWidgets('Seite zeigt Ziele, nimmt Nachtrag an und passt aufs Telefon', (t) async {
    t.view.physicalSize = const Size(360, 3000);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await repo.setAll(HealthGoals(steps: 8000, weight: 80, weightStart: 90, since: _now).toValues());
    await t.pumpWidget(MaterialApp(home: HealthPage(repo: repo, now: _now)));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('health-corridor')), findsOneWidget);
    await t.tap(find.byKey(const Key('health-manual')));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const Key('manual-value')), '88,5');
    await t.tap(find.byKey(const Key('manual-save')));
    await t.pumpAndSettle();
    expect(healthWeight(MoveHealth(repo.state), _now), 88.5);
    await t.tap(find.byKey(const Key('health-goals')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('goal-save')));
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
    expect(HealthGoals.of(repo.state).since, DateTime(2030, 1, 14));

    // Kopfzeile: Hauptschalter steht oben und sperrt die Einzelwerte.
    await t.tap(find.byKey(const Key('health-settings')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('health-show')));
    await t.pumpAndSettle();
    expect(stows.healthShow.value, isFalse);
    expect(t.widget<FilterChip>(find.byKey(const Key('show-weight'))).onSelected, isNull);
    stows.healthShow.value = true;
  });

  testWidgets('Gespeicherte Einschätzung öffnet sich als Fenster mit Kurve', (t) async {
    t.view.physicalSize = const Size(360, 3000);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await put('weight', 'waage', 90.0);
    await repo.set(MoveHealth.key(moveDateKey(DateTime(2030, 1, 10)), 'weight', 'aaaa', 'waage'), 91.0);
    HealthCoach.ask = (s, u) async => 'Stand: gut';
    await HealthCoach.create(repo, ['x'], _now);
    await t.pumpWidget(MaterialApp(home: HealthPage(repo: repo, now: _now)));
    await t.pumpAndSettle();
    await t.tap(find.text('Berichte'));
    await t.pumpAndSettle();
    await t.tap(find.textContaining('Einschätzung vom'));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('report-dialog')), findsOneWidget);
    expect(find.textContaining('Gewicht (kg) · zuletzt 90'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  test('Ohne Ordner für den Hintergrundlauf passiert nichts', () async {
    expect(await MoveHealthService.importPending(repo), isFalse);
  });
}
