import 'dart:math' as math;
import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:saber/data/move/health_coach.dart';
import 'package:saber/data/move/health_findings.dart';
import 'package:saber/data/move/health_goals.dart';
import 'package:saber/data/move/health_person.dart';
import 'package:saber/data/move/lab_overview.dart';
import 'package:saber/data/move/medication.dart';
import 'package:saber/data/move/move_health.dart';
import 'package:saber/data/move/move_repo.dart';
import 'package:saber/pages/move/health_charts.dart';

/// Der Gesundheitsbericht zum Weitergeben, z. B. an die Arztpraxis.
abstract class HealthReportPdf {
  /// Die PDF-Grundschrift kennt nur westeuropäische Zeichen.
  static String plain(String text) {
    final t = text
        .replaceAll(RegExp('[–—]'), '-')
        .replaceAll('…', '...')
        .replaceAll(RegExp('[„“”]'), '"')
        .replaceAll(RegExp('[‚‘’]'), "'")
        .replaceAll('•', '-')
        .replaceAll('→', '->')
        .replaceAll('≤', '<=')
        .replaceAll('≥', '>=')
        .replaceAll('\u03BC', 'µ')
        .replaceAll('**', '')
        .replaceAll(RegExp(r'^#+\s*', multiLine: true), '');
    return String.fromCharCodes(t.runes.where((c) => c < 256));
  }

  static String _date(DateTime d) => '${d.day}.${d.month}.${d.year}';
  static String _n(double v) => (v == v.roundToDouble() ? '${v.round()}' : v.toStringAsFixed(1)).replaceAll('.', ',');

  static Future<Uint8List> build(MoveRepo repo, List<Finding> findings, DateTime now) async {
    final state = repo.state;
    final health = MoveHealth(state);
    final person = HealthPerson.of(state);
    final meds = Medication.of(state);
    final series = labSeries(findings);
    final report = HealthCoach.reports(repo).firstOrNull;


    final charts = _trends(health, now);

    final doc = pw.Document();
    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(32),
        maxPages: 60,
        footer: (c) => pw.Text(plain('Gesundheitsbericht vom ${_date(now)} - Seite ${c.pageNumber} von ${c.pagesCount}'), style: const pw.TextStyle(fontSize: 8)),
        build: (_) => [
          pw.Text('Gesundheitsbericht', style: pw.TextStyle(fontSize: 20, fontWeight: pw.FontWeight.bold)),
          line('Stand ${_date(now)}. Eigene Angaben und Messwerte, keine ärztliche Untersuchung.'),
          head('Zur Person'),
          if (person.birth != null) line('Geburtsdatum ${_date(person.birth!)}'),
          for (final l in person.lines(now, healthWeight(health, now))) line(l),
          if (meds.isNotEmpty) ...[
            head('Medikamente'),
            pw.TableHelper.fromTextArray(
              cellStyle: const pw.TextStyle(fontSize: 9),
              headerStyle: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold),
              headers: ['Medikament', 'Dosis', 'Tage', 'Zeit'],
              data: [for (final m in meds) [plain(m.name), plain(m.dose), plain(m.dayText), plain(m.timeText)]],
            ),
          ],
          head('Messwerte'),
          for (final l in healthLines(state, now)) line(l),
          for (final l in activityLines(health, now)) line(l),
          if (charts.isNotEmpty) pw.Wrap(spacing: 12, runSpacing: 10, children: charts),
          ..._labWidgets(series),
          if (report != null) ...[
            head('${report.title} (KI)'),
            for (final p in report.text.split('\n')) line(p),
          ],
          for (final f in findings.where((f) => f.text.isNotEmpty)) ...[
            head('${f.title} - Einordnung durch die KI'),
            for (final p in f.text.split('\n')) line(p),
          ],
          pw.SizedBox(height: 10),
          line(HealthFindings.note),
        ],
      ),
    );
    return Uint8List.fromList(await doc.save());
  }

  static pw.Widget head(String t) => pw.Padding(
    padding: const pw.EdgeInsets.only(top: 14, bottom: 6),
    child: pw.Text(plain(t), style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold)),
  );

  static pw.Widget line(String t) => pw.Text(plain(t), style: const pw.TextStyle(fontSize: 10));

  static List<pw.Widget> _trends(MoveHealth health, DateTime now) => [
    for (final (title, type, index) in const [('Gewicht (kg)', 'weight', null), ('Blutdruck oben', 'bp', 0), ('Blutdruck unten', 'bp', 1), ('Puls', 'pulse', null), ('Schritte', 'steps', null)])
      if (healthSeries(health, type, now, index: index) case final s when s.length > 1) _chart('$title, 90 Tage', s),
  ];

  static List<pw.Widget> _labWidgets(List<LabSeries> series) {
    if (series.isEmpty) return const [];
    final dates = {for (final s in series) for (final p in s.points) p.$1}.toList()..sort();
    return [
      head('Blutwerte im Vergleich'),
      line('Mit * markiert: außerhalb des Bereichs auf dem Laborblatt.'),
      // Fünf Untersuchungen je Tabelle passen auf die Seitenbreite.
      for (var from = 0; from < dates.length; from += 5)
        pw.Padding(
          padding: const pw.EdgeInsets.only(bottom: 8),
          child: pw.TableHelper.fromTextArray(
            cellStyle: const pw.TextStyle(fontSize: 8),
            headerStyle: pw.TextStyle(fontSize: 8, fontWeight: pw.FontWeight.bold),
            headers: ['Wert', for (final d in dates.skip(from).take(5)) '${_date(d)} ${Finding.clock(d)}'.trim(), 'Bereich'],
            data: [
              for (final s in series)
                [
                  plain(s.last.unit.isEmpty ? s.name : '${s.name} (${s.last.unit})'),
                  for (final d in dates.skip(from).take(5))
                    switch (s.points.where((p) => p.$1 == d).lastOrNull?.$2) {
                      final v? => '${_n(v.value)}${v.outside ? ' *' : ''}',
                      null => '-',
                    },
                  s.last.low == null && s.last.high == null ? '' : '${s.last.low == null ? '' : _n(s.last.low!)} - ${s.last.high == null ? '' : _n(s.last.high!)}',
                ],
            ],
          ),
        ),
      pw.Wrap(
        spacing: 12,
        runSpacing: 10,
        children: [for (final s in series) if (s.points.length > 1) _chart(s.name, [for (final p in s.points) (p.$1, p.$2.value)])],
      ),
    ];
  }

  static Future<Uint8List> _document(String title, DateTime now, List<pw.Widget> body) async {
    final doc = pw.Document();
    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(32),
        maxPages: 30,
        footer: (c) => pw.Text(plain('$title - erstellt am ${_date(now)} - Seite ${c.pageNumber} von ${c.pagesCount}'), style: const pw.TextStyle(fontSize: 8)),
        build: (_) => [pw.Text(plain(title), style: pw.TextStyle(fontSize: 18, fontWeight: pw.FontWeight.bold)), pw.SizedBox(height: 8), ...body, pw.SizedBox(height: 10), line(HealthFindings.note)],
      ),
    );
    return Uint8List.fromList(await doc.save());
  }

  /// Ein einzelner Bericht: Einschätzung des Coaches oder ein Befund. [health] ergänzt die Kurven.
  static Future<Uint8List> single(String title, String text, DateTime now, {List<LabValue> values = const [], MoveHealth? health}) => _document(title, now, [
    for (final p in text.split('\n')) line(p),
    if (values.isNotEmpty) head('Abgelesene Werte'),
    for (final v in values) line('${v.outside ? '* ' : ''}${v.text}'),
    if (health != null) ...[pw.SizedBox(height: 10), pw.Wrap(spacing: 12, runSpacing: 10, children: _trends(health, now))],
  ]);

  /// „Blutwerte im Vergleich“ als eigener Bericht.
  static Future<Uint8List> lab(List<Finding> findings, DateTime now) => _document('Blutwerte im Vergleich', now, _labWidgets(labSeries(findings)));

  static pw.Widget _chart(String title, List<(DateTime, double)> s) {
    final low = s.map((p) => p.$2).reduce(math.min), high = s.map((p) => p.$2).reduce(math.max);
    final span = math.max(s.last.$1.difference(s.first.$1).inHours, 1);
    final range = high - low < 0.001 ? 1.0 : high - low;
    return pw.SizedBox(
      width: 250,
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Text(plain('$title: ${_n(low)} bis ${_n(high)}, zuletzt ${_n(s.last.$2)}'), style: const pw.TextStyle(fontSize: 8)),
          pw.Text(plain('${_date(s.first.$1)} bis ${_date(s.last.$1)}'), style: const pw.TextStyle(fontSize: 7)),
          pw.CustomPaint(
            size: const PdfPoint(250, 60),
            painter: (g, size) {
              // In der PDF liegt der Nullpunkt unten links.
              PdfPoint at((DateTime, double) p) => PdfPoint(2 + (size.x - 4) * p.$1.difference(s.first.$1).inHours / span, 2 + (size.y - 4) * (p.$2 - low) / range);
              g
                ..setStrokeColor(PdfColors.grey400)
                ..drawLine(0, 0, size.x, 0)
                ..strokePath()
                ..setStrokeColor(PdfColors.blue800)
                ..setLineWidth(1.2)
                ..moveTo(at(s.first).x, at(s.first).y);
              for (final p in s.skip(1)) {
                g.lineTo(at(p).x, at(p).y);
              }
              g.strokePath();
            },
          ),
        ],
      ),
    );
  }
}
