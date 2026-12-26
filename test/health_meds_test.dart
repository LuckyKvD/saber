import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/kino/trakt.dart';
import 'package:saber/data/move/health_findings.dart';
import 'package:saber/data/move/lab_overview.dart';
import 'package:saber/data/move/medication.dart';
import 'package:saber/data/move/move_repo.dart';
import 'package:saber/pages/move/lab_overview_page.dart';
import 'package:saber/pages/move/medication_card.dart';

import 'move_sync_test.dart' show MemExchange, MemStore;

void main() {
  final findings = [
    Finding(id: 'b', kind: FindingKind.labor, date: DateTime(2030, 6, 1), values: const [LabValue('LDL', 130, high: 116)]),
    Finding(id: 'a', kind: FindingKind.labor, date: DateTime(2030, 1, 1), values: const [LabValue('ldl', 150, high: 116), LabValue('HDL', 50)]),
  ];

  test('Werte über alle Befunde, auffällige zuerst', () {
    final s = labSeries(findings);
    expect(s.map((e) => e.name), ['LDL', 'HDL']);
    expect(s.first.points.map((p) => p.$2.value), [150, 130]);
    expect(s.first.arrow, '↓');
    expect(labTable(findings).first, contains('2030-01-01 150.0, 2030-06-01 130.0'));
  });

  test('Trakt-Verlauf wird gelesen', () {
    final l = TraktSeen.parse([
      {'watched_at': '2030-01-02T20:00:00.000Z', 'type': 'movie', 'movie': {'title': 'Ein Film', 'ids': {'tmdb': 5}}},
      {'watched_at': '2030-01-02T21:00:00.000Z', 'type': 'episode', 'episode': {'season': 1, 'number': 2}, 'show': {'title': 'Serie', 'ids': {'tmdb': 9}}},
    ]);
    expect(l.map((e) => e.title), ['Ein Film', 'Serie 1×2']);
    expect(l.map((e) => e.key), ['m:5', 'e:9:1:2']);
  });

  testWidgets('Medikament eintragen und im Wochenplan sehen', (t) async {
    t.view.physicalSize = const Size(420, 1600);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final repo = MoveRepo(store: MemStore(), exchange: MemExchange({}), device: () => 'aaaa');
    await repo.load();
    await t.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(child: MedicationCard(repo: repo, now: DateTime(2030, 1, 7))))));
    await t.tap(find.byKey(const Key('med-add')));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const Key('med-name')), 'Beispielmittel');
    await t.enterText(find.byKey(const Key('med-dose')), '5 mg');
    await t.tap(find.byKey(const Key('med-day-2')));
    await t.tap(find.byKey(const Key('med-save')));
    await t.pumpAndSettle();
    final m = Medication.of(repo.state).single;
    expect(m.days, {1, 3, 4, 5, 6, 7});
    expect(find.text('morgens: Beispielmittel 5 mg'), findsOneWidget);
    await t.tap(find.byKey(const Key('plan-day-2')));
    await t.pumpAndSettle();
    expect(find.text('An diesem Tag nichts eingetragen.'), findsOneWidget);
    expect(Medication.lines([m]).single, contains('Beispielmittel 5 mg'));
  });

  testWidgets('Vergleichsseite zeigt Tabelle und Kurve', (t) async {
    await t.pumpWidget(MaterialApp(home: LabOverviewPage(all: findings)));
    expect(find.byType(DataTable), findsOneWidget);
    expect(find.text('↓'), findsOneWidget);
    expect(t.takeException(), isNull);
  });
}
