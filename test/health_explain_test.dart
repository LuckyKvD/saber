import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/flavor_config.dart';
import 'package:saber/data/move/health_due.dart';
import 'package:saber/data/move/health_explain.dart';
import 'package:saber/data/move/health_findings.dart';
import 'package:saber/data/move/health_records.dart';
import 'package:saber/data/move/health_report_pdf.dart';
import 'package:saber/data/move/move_repo.dart';
import 'package:saber/pages/move/health_page.dart';

import 'move_sync_test.dart' show MemExchange, MemStore;

class NoFindings implements FindingFiles {
  @override
  Future<List<String>> names() async => [];
  @override
  Future<Uint8List?> read(String name) async => null;
  @override
  Future<void> write(String name, List<int> bytes) async {}
  @override
  Future<void> delete(String name) async {}
}

void main() {
  setUpAll(FlavorConfig.setup);

  Future<MoveRepo> repo() async {
    final r = MoveRepo(store: MemStore(), exchange: MemExchange({}), device: () => 'aaaa');
    await r.load();
    return r;
  }

  test('Werte werden richtig zugeordnet und eingeordnet', () {
    String name(String n) => HealthExplain.labMeaning(n)!.name;
    expect(name('LDL-Cholesterin'), startsWith('LDL'));
    expect(name('Non-HDL-Cholesterin'), 'Cholesterin ohne HDL');
    expect(name('HDL'), startsWith('HDL'));
    expect(name('HbA1c'), 'Langzeitzucker');
    expect(name('Hämoglobin'), 'Roter Blutfarbstoff');
    expect(name('MCHC'), startsWith('Farbstoffdichte'));
    expect(name('MCH'), startsWith('Blutfarbstoff je'));
    expect(name('GOT (AST)'), contains('GOT'));
    expect(name('GPT (ALT)'), contains('GPT'));
    expect(HealthExplain.verdict(const LabValue('LDL', 130, high: 116)), startsWith('Zu hoch.'));
    expect(HealthExplain.verdict(const LabValue('Natrium', 130, low: 135, high: 145)), startsWith('Zu niedrig.'));
    expect(HealthExplain.verdict(const LabValue('Natrium', 140, low: 135, high: 145)), 'Im Bereich.');
    expect(HealthExplain.labMeaning('Unbekannter Wert'), isNull);
    expect(HealthExplain.ekgTerms('Sinusrhythmus, QRS 90 ms').map((m) => m.name), ['Regelmäßiger Normaltakt (Sinusrhythmus)', 'Kammerzacke (QRS)']);
    expect(HealthExplain.vaccine('Tdap'), contains('Keuchhusten'));
  });

  test('Blut-, EKG- und Impfbericht entstehen', () async {
    final r = await repo();
    await r.set(RecordKind.vaccine.key, [{'name': 'Tetanus', 'date': '05/2029'}]);
    final findings = [
      Finding(id: 'l', kind: FindingKind.labor, date: DateTime(2030), values: const [LabValue('LDL', 130, high: 116)]),
      Finding(id: 'e', kind: FindingKind.ekg, date: DateTime(2030, 2, 1), text: 'Sinusrhythmus.'),
    ];
    final now = DateTime(2030, 3, 1);
    for (final pdf in [await HealthReportPdf.lab(findings, now, repo: r), await HealthReportPdf.ekg(findings, now), await HealthReportPdf.vaccines(r, now)]) {
      expect(String.fromCharCodes(pdf.take(5)), '%PDF-');
    }
  });

  test('Termine: übernehmen, verschieben, löschen', () async {
    final r = await repo();
    await r.set(RecordKind.checkup.key, [{'name': 'Zahnkontrolle', 'last': '02/2028', 'months': '12'}]);
    final split = HealthFindings.splitData('Text.\nDATEN:\n{"appointments":[{"title":"Kontrolle beim Zahnarzt","due":"2029-02"},{"title":"Blutwerte prüfen","due":"2030-03"},{"title":"Augen prüfen","due":"2030-06"}]}\nWERTE:\n[{"name":"LDL","value":1}]');
    expect(HealthFindings.parse(split.text).values.single.name, 'LDL');
    final findings = [Finding(id: 'a', kind: FindingKind.arzt, date: DateTime(2030), data: split.data)];
    final now = DateTime(2030, 3, 10);
    // Gleiche Art im selben Monat erscheint nur einmal.
    final open = HealthDue.open(r.state, findings, now);
    expect(open.map((d) => d.title), ['Zahnkontrolle', 'Blutwerte prüfen', 'Augen prüfen']);

    final old = HealthDue.createTask, oldLookup = HealthDue.lookup;
    addTearDown(() {
      HealthDue.createTask = old;
      HealthDue.lookup = oldLookup;
    });
    HealthDue.createTask = (list, title, due) async => 'uid-1';
    await HealthDue.take(r, open[0], (url: 'u', name: 'Liste'), now);
    await HealthDue.move(r, open[1], DateTime(2030, 5, 2));
    await HealthDue.drop(r, open[2]);
    expect(HealthDue.open(r.state, findings, now), isEmpty);
    expect(HealthDue.report(r.state, findings, now).map((d) => d.status(now)), ['als Aufgabe eingetragen für 10.3.2030', 'verschoben auf 2.5.2030']);
    // Am neuen Datum meldet sich der verschobene Termin wieder.
    expect(HealthDue.open(r.state, findings, DateTime(2030, 5, 2)).single.title, 'Blutwerte prüfen');

    HealthDue.lookup = (list, uid) async => (due: DateTime(2030, 4, 1), done: false);
    await HealthDue.sync(r);
    expect(HealthDue.report(r.state, findings, now).first.status(now), 'als Aufgabe eingetragen für 1.4.2030');
  });

  testWidgets('Vier Reiter, alle Berichte an einem Ort', (t) async {
    t.view.physicalSize = const Size(400, 900);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final r = await repo();
    // „Berichte“ liest die Befunde; im Test gibt es keinen Dokumentenordner.
    HealthFindings.files = NoFindings();
    await t.pumpWidget(MaterialApp(home: HealthPage(repo: r, now: DateTime(2030, 3, 1))));
    await t.pumpAndSettle();
    for (final tab in ['Eingaben', 'Befunde', 'Meine Akte', 'Berichte']) {
      expect(find.text(tab), findsOneWidget);
    }
    await t.tap(find.text('Berichte'));
    await t.pumpAndSettle();
    for (final key in ['health-export', 'report-lab', 'report-ekg', 'report-vaccines']) {
      expect(find.byKey(Key(key)), findsOneWidget);
    }
  });
}
