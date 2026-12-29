import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/move/health_archive.dart';
import 'package:saber/data/move/health_findings.dart';
import 'package:saber/data/move/health_person.dart';
import 'package:saber/data/move/health_records.dart';
import 'package:saber/data/move/health_report_pdf.dart';
import 'package:saber/data/move/move_health.dart';
import 'package:saber/data/move/move_repo.dart';
import 'package:saber/data/move/move_state.dart';

import 'move_sync_test.dart' show MemExchange, MemStore;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  Future<MoveRepo> repo() async {
    final r = MoveRepo(store: MemStore(), exchange: MemExchange({}), device: () => 'aaaa');
    await r.load();
    return r;
  }

  final doc = Finding(
    id: 'd',
    kind: FindingKind.arzt,
    date: DateTime(2030, 3, 1),
    text: 'Alles gut.',
    data: HealthFindings.splitData('Alles gut.\nDATEN:\n{"vaccinations":[{"name":"Tetanus","date":"05/2029"}],"allergies":["Beispielstoff"],"diagnoses":[]}').data,
  );

  test('Vorschläge erst nach Bestätigung, abgelehnte kommen nicht wieder', () async {
    final r = await repo();
    final s = HealthRecords.suggestions(r.state, [doc]);
    expect(s.length, 2);
    expect(HealthRecords.of(r.state, RecordKind.vaccine), isEmpty);
    await r.setAll(HealthRecords.accept(r.state, [s.first], [s.last]));
    expect(HealthRecords.of(r.state, RecordKind.vaccine).single['name'], 'Tetanus');
    expect(HealthRecords.emergency(r.state)['allergies'], isNull);
    expect(HealthRecords.suggestions(r.state, [doc]), isEmpty);
    expect(Finding.fromJson('d', doc.toJson())!.data, doc.data);
  });

  test('Fälligkeit und Zeilen für die KI ohne Namen und Kontakte', () async {
    final r = await repo();
    await r.set(HealthRecords.emergencyKey, {'name': 'Beispielperson', 'contact': 'Kontakt 123', 'allergies': 'Beispielstoff'});
    await r.set(RecordKind.checkup.key, [{'name': 'Check', 'last': '02/2028', 'months': '12'}]);
    expect(HealthRecords.status(HealthRecords.due(HealthRecords.of(r.state, RecordKind.checkup).single), DateTime(2030, 1, 1)), 'überfällig');
    final lines = HealthRecords.lines(r.state, DateTime(2030, 1, 1)).join('\n');
    expect(lines, contains('Beispielstoff'));
    expect(lines, isNot(contains('Beispielperson')));
    expect(lines, isNot(contains('Kontakt 123')));
  });

  test('Gesamtbericht mit einem Jahr Werten und EKG-Seite', () async {
    final r = await repo();
    final values = <String, Object?>{
      HealthPerson.key: HealthPerson(birth: DateTime(2000), height: 180).toJson(),
      HealthRecords.emergencyKey: {'name': 'Beispielperson'},
      RecordKind.operation.key: [{'date': '2029', 'name': 'Beispieleingriff'}],
    };
    for (var i = 0; i < 360; i += 3) {
      final d = DateTime(2030, 12, 1 - i).toIso8601String().substring(0, 10);
      for (final (type, v) in <(String, Object)>[
        ('bp', [130, 80]),
        ('weight', 80.0),
        ('steps', 8000),
        ('sleep', 400),
        ('phases', [60, 80, 260]),
        ('pulse', 62),
        ('sport', [[600, 660, 5000, 'Radfahren']]),
      ]) {
        values['${MoveState.dayPrefix}$d/$type/aaaa/app'] = v;
      }
    }
    await r.setAll(values);
    expect(MoveHealth(r.state).value('phases', DateTime(2030, 12, 1)), isNotNull);
    final old = HealthReportPdf.renderPages;
    addTearDown(() => HealthReportPdf.renderPages = old);
    HealthReportPdf.renderPages = (_) async => [(rgba: Uint8List(40 * 30 * 4), width: 40, height: 30)];
    final findings = [
      doc,
      Finding(id: 'e', kind: FindingKind.ekg, date: DateTime(2030, 2, 1, 9, 30), text: 'Ruhig.'),
      for (var m = 1; m <= 6; m++) Finding(id: 'l$m', kind: FindingKind.labor, date: DateTime(2030, m), values: [const LabValue('LDL', 130, high: 116), const LabValue('Natrium', 140, low: 135, high: 145)]),
    ];
    final pdf = await HealthReportPdf.build(r, findings, DateTime(2030, 12, 2), originals: (_) async => Uint8List(1));
    expect(String.fromCharCodes(pdf.take(5)), '%PDF-');
  });

  test('Gesundheitsakte: je Jahr eine Datei, das laufende monatlich neu', () async {
    final r = await repo();
    await r.set(MoveHealth.key('2029-12-30', 'steps', 'aaaa', 'handy'), 4000);
    await r.set(MoveHealth.key('2030-02-01', 'bp', 'aaaa', 'handy'), [120, 80]);
    final written = <String>[];
    HealthArchive.ready = () => true;
    HealthArchive.findings = () async => [doc];
    HealthArchive.write = (name, bytes) async {
      expect(bytes, isNotEmpty);
      written.add(name);
    };
    expect(await HealthArchive.run(r, DateTime(2030, 3, 5)), 2);
    expect(written, ['Gesundheitsakte 2029.pdf', 'Gesundheitsakte 2030.pdf']);
    expect(await HealthArchive.run(r, DateTime(2030, 3, 20)), 0);
    written.clear();
    expect(await HealthArchive.run(r, DateTime(2030, 4, 1)), 1);
    expect(written, ['Gesundheitsakte 2030.pdf']);
    expect(await HealthArchive.run(r, DateTime(2030, 4, 2), force: true), 2);
  });
}
