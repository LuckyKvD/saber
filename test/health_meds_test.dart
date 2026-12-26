import 'package:saber/data/move/move_health.dart';
import 'package:saber/data/move/health_goals.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/kino/trakt.dart';
import 'package:saber/data/move/health_coach.dart';
import 'package:saber/data/move/health_report_pdf.dart';
import 'package:saber/data/move/health_findings.dart';
import 'package:saber/data/move/health_person.dart';
import 'package:saber/data/move/lab_overview.dart';
import 'package:saber/data/move/medication.dart';
import 'package:saber/data/move/move_repo.dart';
import 'package:saber/data/move/move_state.dart';
import 'package:saber/pages/move/lab_overview_page.dart';
import 'package:saber/pages/move/medication_card.dart';
import 'package:saber/pages/move/person_card.dart';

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

  test('Alter, BMI und Datum', () {
    final p = HealthPerson(birth: DateTime(2000, 6, 15), height: 200);
    expect(p.age(DateTime(2030, 6, 14)), 29);
    expect(p.age(DateTime(2030, 6, 15)), 30);
    expect(p.lines(DateTime(2030, 7, 1), 100).single, 'Zur Person: Alter 30 Jahre, Größe 200 cm, BMI 25,0');
    expect(HealthPerson.parseBirth('31.2.2000', DateTime(2030)), isNull);
    expect(HealthPerson.parseBirth('1.3.2000', DateTime(2030)), DateTime(2000, 3, 1));
  });

  testWidgets('Fehlende Angaben werden erbeten und gespeichert', (t) async {
    final repo = MoveRepo(store: MemStore(), exchange: MemExchange({}), device: () => 'aaaa');
    await repo.load();
    await t.pumpWidget(MaterialApp(home: Scaffold(body: PersonCard(repo: repo, now: DateTime(2030, 1, 7)))));
    expect(find.textContaining('Magst du'), findsOneWidget);
    await t.tap(find.byKey(const Key('person-edit')));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const Key('person-birth')), '1.1.2000');
    await t.enterText(find.byKey(const Key('person-height')), '180');
    await t.tap(find.byKey(const Key('person-save')));
    await t.pumpAndSettle();
    expect(find.text('30 Jahre · 180 cm'), findsOneWidget);
  });

  test('Dosis wird geteilt, Gesamtbeurteilung enthält alles, Bericht ist eine PDF', () async {
    expect(Medication.splitDose('100 µg'), ('100', 'µg'));
    expect(Medication.splitDose('eine halbe'), ('eine halbe', ''));
    expect(HealthReportPdf.plain('„Gut“ – 5 µg 🎉'), '"Gut" - 5 µg ');
    final repo = MoveRepo(store: MemStore(), exchange: MemExchange({}), device: () => 'aaaa');
    await repo.load();
    await repo.set(HealthPerson.key, HealthPerson(birth: DateTime(2000), height: 180, history: 'Beispiel-Operation').toJson());
    await repo.set(Medication.key, [const Medication(name: 'Beispielmittel', dose: '5 µg').toJson()]);
    final withText = [Finding(id: 'd', kind: FindingKind.arzt, date: DateTime(2030, 3, 1), text: 'Kontrolle in einem Jahr.'), Finding(id: 'e', kind: FindingKind.ekg, date: DateTime(2030, 2, 1), text: 'Ruhig und regelmäßig.'), ...findings];
    final input = HealthCoach.overall(repo, withText, DateTime(2030, 7, 1)).join('\n');
    for (final part in ['Beispiel-Operation', 'Beispielmittel 5 µg', 'LDL', 'Ruhig und regelmäßig', 'Arztbericht vom 2030-03-01']) {
      expect(input, contains(part));
    }
    final pdf = await HealthReportPdf.build(repo, withText, DateTime(2030, 7, 1));
    expect(String.fromCharCodes(pdf.take(5)), '%PDF-');
    for (final one in [
      await HealthReportPdf.single('Arztbericht', 'Alles „gut“ 🎉\n' * 200, DateTime(2030, 7, 1), values: const [LabValue('LDL', 130, high: 116)]),
      await HealthReportPdf.lab(findings, DateTime(2030, 7, 1)),
    ]) {
      expect(String.fromCharCodes(one.take(5)), '%PDF-');
    }
  });

  test('Uhrzeit aus dem Dokument bleibt erhalten', () {
    final f = Finding(id: 't', kind: FindingKind.ekg, date: DateTime(2030, 2, 1, 14, 5));
    final back = Finding.fromJson('t', f.toJson())!;
    expect(back.date, f.date);
    expect(back.title, 'EKG vom 1.2.2030, 14:05 Uhr');
    expect(HealthFindings.splitDate('DATUM: 2020-02-01 14:05\nText').date, DateTime(2020, 2, 1, 14, 5));
  });

  test('Aktivitäten werden je Sportart zusammengefasst', () async {
    final repo = MoveRepo(store: MemStore(), exchange: MemExchange({}), device: () => 'aaaa');
    await repo.load();
    await repo.set('${MoveState.dayPrefix}2030-07-01/sport/aaaa/app', [[600, 645, 12000, 'Radfahren'], [700, 730, 0, 'Yoga']]);
    final lines = activityLines(MoveHealth(repo.state), DateTime(2030, 7, 2)).join('\n');
    expect(lines, contains('Radfahren 1×, 45 Min., 12,0 km'));
    expect(lines, contains('Yoga 1×, 30 Min.'));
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
    await t.enterText(find.byKey(const Key('med-dose')), '5');
    await t.tap(find.byKey(const Key('med-unit-µg')));
    await t.tap(find.byKey(const Key('med-day-2')));
    await t.tap(find.byKey(const Key('med-save')));
    await t.pumpAndSettle();
    final m = Medication.of(repo.state).single;
    expect(m.days, {1, 3, 4, 5, 6, 7});
    expect(find.text('morgens: Beispielmittel 5 µg'), findsOneWidget);
    await t.tap(find.byKey(const Key('plan-day-2')));
    await t.pumpAndSettle();
    expect(find.text('An diesem Tag nichts eingetragen.'), findsOneWidget);
    expect(Medication.lines([m]).single, contains('Beispielmittel 5 µg'));
  });

  testWidgets('Vergleichsseite zeigt Tabelle und Kurve', (t) async {
    await t.pumpWidget(MaterialApp(home: LabOverviewPage(all: findings)));
    expect(find.byType(DataTable), findsOneWidget);
    expect(find.text('↓'), findsOneWidget);
    expect(t.takeException(), isNull);
  });
}
