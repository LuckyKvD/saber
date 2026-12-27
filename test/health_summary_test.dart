import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/flavor_config.dart';
import 'package:saber/data/move/health_coach.dart';
import 'package:saber/data/move/health_explain.dart';
import 'package:saber/data/move/health_findings.dart';
import 'package:saber/data/move/health_records.dart';
import 'package:saber/data/move/health_report_pdf.dart';
import 'package:saber/data/move/health_summary.dart';
import 'package:saber/data/move/move_repo.dart';
import 'package:saber/data/move/move_state.dart';

import 'move_sync_test.dart' show MemExchange, MemStore;

class _Files implements FindingFiles {
  final data = <String, List<int>>{};
  @override
  Future<List<String>> names() async => [...data.keys];
  @override
  Future<Uint8List?> read(String name) async => data[name] == null ? null : Uint8List.fromList(data[name]!);
  @override
  Future<void> write(String name, List<int> bytes) async => data[name] = bytes;
  @override
  Future<void> delete(String name) async => data.remove(name);
}

final _answer = jsonEncode({
  'kurz': 'Deine Bewegung und dein Gewicht entwickeln sich gut. Das Cholesterin und ein Punkt im EKG solltest du in Ruhe besprechen.',
  'befunde': [
    {'titel': 'Gewicht sinkt stetig', 'bedeutung': 'Das entlastet Herz, Gefäße und Gelenke. Das Tempo ist maßvoll.', 'stufe': 'gut'},
    {'titel': 'LDL-Cholesterin erhöht', 'bedeutung': 'Über Jahre kann sich mehr Fett in den Gefäßen ablagern. Kein Notfall, aber ein Thema für die Praxis.', 'stufe': 'beobachten'},
    {'titel': 'Blutdruck oben leicht erhöht', 'bedeutung': 'Einzelne Werte sagen wenig. Bleibt er so, sollte die Praxis eine Langzeitmessung prüfen.', 'stufe': 'beobachten'},
    {'titel': 'P-Wellen im EKG gut erkennbar', 'bedeutung': 'Der Takt kommt von der richtigen Stelle im Herzen. Das spricht für einen normalen Rhythmus.', 'stufe': 'gut'},
    {'titel': 'Kalium außerhalb des Bereichs', 'bedeutung': 'Kann den Herzrhythmus stören, kann aber auch ein Fehler bei der Abnahme sein. Bitte bald nachmessen.', 'stufe': 'klaeren'},
    {'titel': 'Schlaf meist unter 7 Stunden', 'bedeutung': 'Wenig Schlaf kann Blutdruck und Erholung verschlechtern.', 'stufe': 'beobachten'},
    {'titel': 'Ein siebter Punkt', 'bedeutung': 'Steht nur ab Seite 2.', 'stufe': 'gut'},
  ],
  'schritte': ['Kalium in den nächsten Tagen in der Praxis nachmessen lassen.', 'Zwei Wochen lang morgens den Blutdruck messen und notieren.', 'An drei Abenden pro Woche eine halbe Stunde früher ins Bett.'],
  'begriffe': [{'wort': 'P-Welle', 'erklaerung': 'Die kleine erste Zacke.'}, {'wort': 'Langzeitmessung', 'erklaerung': 'Ein Gerät misst den Blutdruck über einen Tag.'}],
});

void main() {
  setUpAll(FlavorConfig.setup);

  test('Antwort der KI wird gelesen, Dringendes steht vorn', () {
    final t = SummaryText.parse('Gern:\n```json\n$_answer\n```')!;
    expect(t.findings.first.level, 2);
    expect(t.findings, hasLength(7));
    expect(t.steps, hasLength(3));
    expect(SummaryText.parse('Kein JSON'), isNull);
    expect(SummaryText.parse('{"kurz": '), isNull);
    expect(SummaryText.parse('{}'), isNull);
  });

  test('Die KI wird je Berichtsstand nur einmal gefragt', () async {
    final files = _Files(), oldFiles = HealthFindings.files, oldAsk = HealthCoach.ask;
    addTearDown(() {
      HealthFindings.files = oldFiles;
      HealthCoach.ask = oldAsk;
    });
    HealthFindings.files = files;
    var calls = 0;
    HealthCoach.ask = (_, _) async {
      calls++;
      return _answer;
    };
    await HealthSummaryAi.write('lab', 'Stand A');
    await HealthSummaryAi.write('lab', 'Stand A');
    expect(calls, 1);
    await HealthSummaryAi.write('lab', 'Stand B');
    expect(calls, 2);
    expect(files.data, hasLength(1));
    HealthCoach.ask = (_, _) async => throw Exception('kein Netz');
    expect(await HealthSummaryAi.write('lab', 'Stand C'), isNull);
  });

  test('Begriffe werden im Text gefunden, nicht mitten im Wort', () {
    final names = HealthExplain.terms('Die P-Wellen sind erkennbar, der QRS-Komplex schmal. Ergotherapie.').map((m) => m.name);
    expect(names, containsAll(['P-Welle', 'Kammerzacke (QRS)']));
    expect(names, isNot(contains('Leberwert GOT (AST)')));
  });

  test('Berichte mit Kurzfassung entstehen (Ansicht unter build/summary)', () async {
    final r = MoveRepo(store: MemStore(), exchange: MemExchange({}), device: () => 'aaaa');
    await r.load();
    final values = <String, Object?>{
      RecordKind.vaccine.key: [{'name': 'Tetanus', 'date': '05/2015', 'next': '05/2025'}, {'name': 'FSME', 'date': '05/2029', 'next': '05/2034'}],
    };
    for (var i = 0; i < 360; i += 2) {
      final d = DateTime(2030, 12, 1 - i).toIso8601String().substring(0, 10);
      for (final (type, v) in <(String, Object)>[
        ('bp', [132 + i % 9, 82 + i % 5]),
        ('weight', 80.0 + i / 40),
        ('steps', 9000 - i * 6 + (i % 14) * 80),
        ('sleep', 390 + i % 30),
        ('rhr', 58 + i % 4),
      ]) {
        values['${MoveState.dayPrefix}$d/$type/aaaa/app'] = v;
      }
    }
    await r.setAll(values);
    LabValue v(String n, double x, String unit, double? lo, double? hi) => LabValue(n, x, unit: unit, low: lo, high: hi);
    final findings = [
      for (var m = 1; m <= 3; m++)
        Finding(id: 'l$m', kind: FindingKind.labor, date: DateTime(2030, m * 3), values: [
          v('LDL-Cholesterin', 150.0 - m * 5, 'mg/dl', null, 116),
          v('Kalium', 4.6 + m * 0.3, 'mmol/l', 3.5, 5.1),
          v('Hämoglobin', 14.8, 'g/dl', 13.5, 17.5),
          v('HbA1c', 5.4, '%', null, 5.7),
          v('Kreatinin', 0.9 + m * 0.02, 'mg/dl', 0.7, 1.2),
          v('TSH', 1.8, 'mU/l', 0.4, 4.0),
        ]),
      Finding(id: 'e', kind: FindingKind.ekg, date: DateTime(2030, 9, 3, 9, 30), text: 'Sinusrhythmus, die P-Wellen sind in der ersten Ableitung gut erkennbar. Das heißt: normaler Takt.'),
    ];
    final now = DateTime(2030, 12, 2);
    final oldRender = HealthReportPdf.renderPages;
    addTearDown(() => HealthReportPdf.renderPages = oldRender);
    // Ersatzbild: hellrotes Raster mit dunkler Linie.
    HealthReportPdf.renderPages = (_) async {
      const w = 600, h = 220;
      final px = Uint8List(w * h * 4);
      for (var y = 0; y < h; y++) {
        for (var x = 0; x < w; x++) {
          final line = (y - (110 - (x % 100 < 8 ? (x % 100) * 8 : 0))).abs() < 2;
          final grid = x % 25 == 0 || y % 25 == 0;
          px.setAll((y * w + x) * 4, line ? [20, 20, 20, 255] : (grid ? [240, 190, 190, 255] : [255, 255, 255, 255]));
        }
      }
      return [(rgba: px, width: w, height: h)];
    };
    Future<SummaryText?> ai(String _) async => SummaryText.parse(_answer);
    final out = Directory('build/summary')..createSync(recursive: true);
    for (final (name, pdf) in [
      ('gesamt', await HealthReportPdf.build(r, findings, now, summary: ai)),
      ('gesamt-ohne-ki', await HealthReportPdf.build(r, findings, now)),
      ('blut', await HealthReportPdf.lab(findings, now, summary: ai)),
      ('ekg', await HealthReportPdf.ekg(findings, now, summary: ai, originals: (_) async => Uint8List(1))),
      ('impf', await HealthReportPdf.vaccines(r, now)),
      ('einzel', await HealthReportPdf.single('EKG vom 3.9.2030', findings.last.text, now, ekg: true, summary: ai)),
    ]) {
      expect(String.fromCharCodes(pdf.take(5)), '%PDF-');
      File('${out.path}/$name.pdf').writeAsBytesSync(pdf);
    }
  });

  test('Gesamtbeurteilung: alle Befunde gehen mit, die Antwort wird gespeichert', () async {
    final repo = MoveRepo(store: MemStore(), exchange: MemExchange({}), device: () => 'aaaa');
    final findings = [
      for (var i = 1; i <= 8; i++) Finding(id: 'a$i', kind: FindingKind.arzt, date: DateTime(2020 + i, 1, 1), text: 'Bericht $i'),
      Finding(id: 'e1', kind: FindingKind.ekg, date: DateTime(2029, 2, 2), text: 'Kurve ruhig'),
    ];
    final now = DateTime(2030, 1, 1);
    final joined = HealthCoach.verdictLines(repo, findings, now).join('\n');
    for (var i = 1; i <= 8; i++) {
      expect(joined, contains('Bericht $i'));
    }
    expect(joined, contains('Kurve ruhig'));
    final before = HealthCoach.ask;
    addTearDown(() => HealthCoach.ask = before);
    HealthCoach.ask = (_, _) async => '## Kurz gesagt\nAlles erfunden.\n- Punkt\n[ ] Frage eins';
    final text = await HealthCoach.verdict(repo, findings, now);
    expect(HealthCoach.reports(repo).single.verdict, isTrue);
    expect((await HealthReportPdf.verdict('Gesamtbeurteilung', text, now)).length, greaterThan(500));
  });
}
