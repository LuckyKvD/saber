import 'dart:math' as math;
import 'dart:typed_data';

import 'package:pdf/pdf.dart' hide PdfDocument;
import 'package:pdf/widgets.dart' as pw;
import 'package:pdfrx/pdfrx.dart' show PdfDocument;
import 'package:saber/data/move/health_coach.dart';
import 'package:saber/data/move/health_due.dart';
import 'package:saber/data/move/health_explain.dart';
import 'package:saber/data/move/health_findings.dart';
import 'package:saber/data/move/health_goals.dart';
import 'package:saber/data/move/health_person.dart';
import 'package:saber/data/move/health_records.dart';
import 'package:saber/data/move/health_summary.dart';
import 'package:saber/data/move/lab_overview.dart';
import 'package:saber/data/move/medication.dart';
import 'package:saber/data/move/mood.dart';
import 'package:saber/data/move/move_health.dart';
import 'package:saber/data/move/move_repo.dart';
import 'package:saber/data/move/move_state.dart';
import 'package:saber/pages/move/health_charts.dart';

/// Eine gerasterte Seite eines Originaldokuments (RGBA).
typedef PageImage = ({Uint8List rgba, int width, int height});

/// Der Gesundheitsbericht zum Weitergeben, z. B. an die Arztpraxis.
abstract class HealthReportPdf {
  static const _blue = PdfColor.fromInt(0xFF0B3C7D);
  static const _red = PdfColor.fromInt(0xFFB02A2A);
  static const _green = PdfColor.fromInt(0xFF1B8A3A);

  /// Seiten der Original-EKG als Bilder; in Tests ersetzbar (kein PDF-Programm vorhanden).
  static Future<List<PageImage>> Function(Uint8List pdf) renderPages = _render;

  static Future<List<PageImage>> _render(Uint8List pdf) async {
    final doc = await PdfDocument.openData(pdf, sourceName: 'ekg-${DateTime.now().microsecondsSinceEpoch}');
    try {
      final out = <PageImage>[];
      for (final page in doc.pages.take(2)) {
        const w = 1400;
        final h = (w * page.height / page.width).round().clamp(1, 2400);
        final img = await page.render(width: w, height: h, fullWidth: w.toDouble(), fullHeight: h.toDouble());
        if (img == null) continue;
        // BGRA → RGBA
        final px = Uint8List.fromList(img.pixels);
        for (var i = 0; i + 3 < px.length; i += 4) {
          final b = px[i];
          px[i] = px[i + 2];
          px[i + 2] = b;
        }
        out.add((rgba: px, width: img.width, height: img.height));
        img.dispose();
      }
      return out;
    } finally {
      await doc.dispose();
    }
  }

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
  static String _hm(double minutes) => '${minutes ~/ 60}:${'${(minutes % 60).round()}'.padLeft(2, '0')}';

  static pw.Widget head(String t) => pw.Padding(
    padding: const pw.EdgeInsets.only(top: 12, bottom: 5),
    child: pw.Text(plain(t), style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold)),
  );

  /// Überschriften der Kapitel; vor jeder muss noch Platz für den ersten Abschnitt sein.
  static final _chapters = <pw.Widget>{};

  static pw.Widget chapter(String t) {
    final w = _title(t);
    _chapters.add(w);
    return w;
  }

  static pw.Widget _title(String t) => pw.Container(
    margin: const pw.EdgeInsets.only(top: 18, bottom: 4),
    child: pw.Text(plain(t), style: pw.TextStyle(fontSize: 18, fontWeight: pw.FontWeight.bold, color: _blue)),
  );

  static pw.Widget line(String t) => pw.Text(plain(t), style: const pw.TextStyle(fontSize: 10));
  static pw.Widget small(String t) => pw.Text(plain(t), style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey700));

  static pw.Widget _table(List<String> headers, List<List<String>> rows, {double size = 9}) => pw.TableHelper.fromTextArray(
    border: const pw.TableBorder(horizontalInside: pw.BorderSide(color: PdfColors.grey300, width: 0.5), bottom: pw.BorderSide(color: PdfColors.grey300, width: 0.5)),
    cellStyle: pw.TextStyle(fontSize: size),
    headerStyle: pw.TextStyle(fontSize: size, fontWeight: pw.FontWeight.bold, color: PdfColors.grey700),
    cellAlignment: pw.Alignment.centerLeft,
    headerAlignment: pw.Alignment.centerLeft,
    headers: [for (final h in headers) plain(h)],
    data: [for (final r in rows) [for (final c in r) plain(c)]],
  );

  /// Mittel je Kalenderwoche.
  static List<(DateTime, double)> _weekly(List<(DateTime, double)> s) {
    final by = <DateTime, List<double>>{};
    for (final p in s) {
      (by[DateTime(p.$1.year, p.$1.month, p.$1.day - p.$1.weekday + 1)] ??= []).add(p.$2);
    }
    return [for (final e in by.entries) (e.key, e.value.reduce((a, b) => a + b) / e.value.length)];
  }

  static const _months = ['Jan', 'Feb', 'Mär', 'Apr', 'Mai', 'Jun', 'Jul', 'Aug', 'Sep', 'Okt', 'Nov', 'Dez'];

  /// Werte der letzten zwölf Monate, je Monat zusammengefasst.
  static List<(String, double)> _monthly(List<(DateTime, double)> s, DateTime now, double Function(List<double>) combine) => [
    for (var i = 11; i >= 0; i--)
      if (DateTime(now.year, now.month - i) case final m)
        if ([for (final p in s) if (p.$1.year == m.year && p.$1.month == m.month) p.$2] case final v when v.isNotEmpty) (_months[m.month - 1], combine(v)),
  ];

  static double _mean(List<double> v) => v.reduce((a, b) => a + b) / v.length;

  /// Verlauf mit bis zu zwei Linien und gestrichelten Grenz- oder Ziellinien.
  static pw.Widget _chart(String title, List<List<(DateTime, double)>> lines, {List<(double, String)> limits = const []}) {
    final all = [for (final l in lines) ...l];
    final values = [for (final p in all) p.$2, for (final l in limits) l.$1];
    final low = values.reduce(math.min), high = values.reduce(math.max);
    final first = all.map((p) => p.$1).reduce((a, b) => a.isBefore(b) ? a : b), last = all.map((p) => p.$1).reduce((a, b) => a.isAfter(b) ? a : b);
    final span = math.max(last.difference(first).inHours, 1);
    final range = high - low < 0.001 ? 1.0 : high - low;
    // Der Container hält Überschrift und Kurve auf einer Seite.
    return pw.Container(child: pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        head(title),
        pw.CustomPaint(
          size: const PdfPoint(500, 90),
          painter: (g, size) {
            // In der PDF liegt der Nullpunkt unten links.
            double y(double v) => 4 + (size.y - 8) * (v - low) / range;
            PdfPoint at((DateTime, double) p) => PdfPoint(2 + (size.x - 4) * p.$1.difference(first).inHours / span, y(p.$2));
            g
              ..setStrokeColor(PdfColors.grey300)
              ..setLineWidth(0.6)
              ..drawLine(0, 0, size.x, 0)
              ..strokePath();
            for (final l in limits) {
              g
                ..setStrokeColor(PdfColors.grey600)
                ..setLineDashPattern(const [4, 3])
                ..drawLine(0, y(l.$1), size.x, y(l.$1))
                ..strokePath()
                ..setLineDashPattern();
            }
            for (final (i, s) in lines.indexed) {
              if (s.isEmpty) continue;
              g
                ..setStrokeColor(i == 0 ? PdfColors.blue700 : PdfColors.orange700)
                ..setLineWidth(1.4)
                ..moveTo(at(s.first).x, at(s.first).y);
              for (final p in s.skip(1)) {
                g.lineTo(at(p).x, at(p).y);
              }
              g.strokePath();
            }
          },
        ),
        small('${_date(first)} bis ${_date(last)} · Werte ${_n(low)} bis ${_n(high)} · zuletzt ${lines.where((l) => l.isNotEmpty).map((l) => _n(l.last.$2)).join(' / ')}${limits.isEmpty ? '' : ' · gestrichelt: ${limits.map((l) => l.$2).join(', ')}'}'),
      ],
    ));
  }

  static pw.Widget _bars(String title, List<(String, double)> data, {double? goal, String goalLabel = '', String Function(double) show = _n}) {
    final top = math.max(data.map((d) => d.$2).reduce(math.max), goal ?? 0);
    const height = 70.0;
    return pw.Container(child: pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        head(title),
        pw.Row(
          crossAxisAlignment: pw.CrossAxisAlignment.end,
          children: [
            for (final d in data)
              pw.Container(
                width: 40,
                child: pw.Column(
                  children: [
                    pw.Text(show(d.$2), style: const pw.TextStyle(fontSize: 7)),
                    pw.Container(width: 22, height: top <= 0 ? 0 : height * d.$2 / top, color: goal != null && d.$2 >= goal ? _green : PdfColors.blue600),
                    pw.Text(plain(d.$1), style: const pw.TextStyle(fontSize: 7)),
                  ],
                ),
              ),
          ],
        ),
        if (goal != null) small('Grün: mindestens $goalLabel'),
      ],
    ));
  }

  static const _groups = [
    ('Blutbild', ['leukoz', 'erythroz', 'hämoglobin', 'hämatokrit', 'mcv', 'mch', 'thromboz']),
    ('Zucker- und Fettstoffwechsel', ['glu', 'hba1c', 'cholest', 'ldl', 'hdl', 'triglyc', 'lipoprot']),
    ('Niere und Elektrolyte', ['kreatinin', 'egfr', 'gfr', 'harn', 'natrium', 'kalium', 'calcium', 'magnesium']),
    ('Leber', ['gpt', 'alt', 'got', 'ast', 'ggt', 'phosphatase', 'bilirubin']),
  ];

  static String _group(String name) {
    final n = name.toLowerCase();
    bool hit(String k) => k.length <= 3 ? RegExp('(^|[^a-zäöü])$k([^a-zäöü]|\$)').hasMatch(n) || (k == 'glu' && n.startsWith(k)) : n.contains(k);
    return _groups.where((g) => g.$2.any(hit)).firstOrNull?.$1 ?? 'Weitere Werte';
  }

  /// Lage des neuesten Werts zum Bereich (blau).
  static pw.Widget _range(LabValue v) {
    final lo = v.low, hi = v.high;
    if (lo == null && hi == null) return pw.SizedBox(width: 70);
    final from = lo ?? 0, to = hi ?? math.max(lo! * 2, v.value * 1.2);
    final pad = math.max((to - from) * 0.3, 0.001);
    final min = math.max(0.0, from - pad), max = to + pad;
    double x(double value) => 70 * ((value - min) / (max - min)).clamp(0.0, 1.0);
    return pw.CustomPaint(
      size: const PdfPoint(70, 6),
      painter: (g, size) {
        g
          ..setFillColor(PdfColors.grey200)
          ..drawRect(0, 2, 70, 2)
          ..fillPath()
          ..setFillColor(PdfColors.blue200)
          ..drawRect(x(from), 2, x(hi == null ? max : to) - x(from), 2)
          ..fillPath()
          ..setFillColor(v.outside ? _red : PdfColors.black)
          ..drawEllipse(x(v.value), 3, 2.6, 2.6)
          ..fillPath();
      },
    );
  }

  static List<pw.Widget> _labWidgets(List<LabSeries> series) {
    if (series.isEmpty) return const [];
    final dates = {for (final s in series) for (final p in s.points) p.$1}.toList()..sort();
    final shown = dates.length > 4 ? dates.sublist(dates.length - 4) : dates;
    final cell = const pw.TextStyle(fontSize: 8);
    pw.Widget pad(pw.Widget w) => pw.Padding(padding: const pw.EdgeInsets.symmetric(vertical: 2, horizontal: 2), child: w);
    pw.Widget text(String t, [pw.TextStyle? s]) => pad(pw.Text(plain(t), style: s ?? cell));
    final bold = pw.TextStyle(fontSize: 8, fontWeight: pw.FontWeight.bold);
    return [
      line('Rot: außerhalb des Bereichs auf dem Laborblatt. "Lage" zeigt den neuesten Wert, blau ist der Bereich.'),
      for (final group in [..._groups.map((g) => g.$1), 'Weitere Werte'])
        if (series.where((s) => _group(s.name) == group).toList() case final list when list.isNotEmpty) ...[
          head(group),
          pw.Table(
            border: const pw.TableBorder(horizontalInside: pw.BorderSide(color: PdfColors.grey300, width: 0.5)),
            columnWidths: const {0: pw.FlexColumnWidth(3), 1: pw.FlexColumnWidth(2)},
            children: [
              pw.TableRow(
                children: [
                  text('Messwert', bold),
                  text('Bereich', bold),
                  for (final d in shown) text('${_date(d)} ${Finding.clock(d)}'.trim(), bold),
                  text('Lage', bold),
                ],
              ),
              for (final s in list)
                pw.TableRow(
                  children: [
                    text(s.last.unit.isEmpty ? s.name : '${s.name} (${s.last.unit})'),
                    text(s.last.low == null && s.last.high == null ? '' : '${s.last.low == null ? '' : _n(s.last.low!)} - ${s.last.high == null ? '' : _n(s.last.high!)}'),
                    for (final d in shown)
                      switch (s.points.where((p) => p.$1 == d).lastOrNull?.$2) {
                        final v? => text(_n(v.value), v.outside ? pw.TextStyle(fontSize: 8, color: _red, fontWeight: pw.FontWeight.bold) : cell),
                        null => text('-'),
                      },
                    pad(_range(s.last)),
                  ],
                ),
            ],
          ),
        ],
    ];
  }

  static pw.Widget _tile(String label, String value, String note) => pw.Container(
    width: 125,
    padding: const pw.EdgeInsets.symmetric(vertical: 6),
    child: pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [small(label), pw.Text(plain(value), style: pw.TextStyle(fontSize: 17, fontWeight: pw.FontWeight.bold)), small(note)],
    ),
  );

  static Future<Uint8List> build(MoveRepo repo, List<Finding> findings, DateTime now, {Future<Uint8List?> Function(String id)? originals, SummaryWriter? summary}) async {
    final state = repo.state;
    final health = MoveHealth(state);
    final person = HealthPerson.of(state);
    final goals = HealthGoals.of(state);
    final meds = Medication.of(state);
    final emergency = HealthRecords.emergency(state);
    final series = labSeries(findings);
    final report = HealthCoach.reports(repo).firstOrNull;

    List<(DateTime, double)> year(String type, {int? part}) => healthSeries(health, type, now, days: 365, index: part);
    final bpHi = year('bp', part: 0), bpLo = year('bp', part: 1);
    final weight = year('weight'), pulse = year('pulse'), rest = year('rhr'), hrv = year('hrv'), vo2 = year('vo2');
    final steps = year('steps'), sleep = year('sleep');
    final height = person.height;
    double? bmi(double? kg) => kg == null || height == null || height <= 0 ? null : kg / math.pow(height / 100, 2);

    /// Mittel der letzten vier Wochen und der ersten vier Wochen mit Werten.
    (double, double)? trend(List<(DateTime, double)> s) {
      if (s.isEmpty) return null;
      final start = s.first.$1.add(const Duration(days: 28)), end = s.last.$1.subtract(const Duration(days: 28));
      return (_mean([for (final p in s) if (p.$1.isAfter(end)) p.$2]), _mean([for (final p in s) if (p.$1.isBefore(start)) p.$2]));
    }

    final tiles = <pw.Widget>[];
    void tile(String label, List<(DateTime, double)> s, String Function(double) show) {
      if (trend(s) case (final a, final b)?) tiles.add(_tile(label, show(a), 'Anfang: ${show(b)}'));
    }

    if (trend(bpHi) case (final a, final b)?) {
      if (trend(bpLo) case (final c, final d)?) tiles.add(_tile('Blutdruck (mmHg)', '${a.round()}/${c.round()}', 'Anfang: ${b.round()}/${d.round()}'));
    }
    tile(rest.isEmpty ? 'Puls (Tagesmittel)' : 'Ruhepuls', rest.isEmpty ? pulse : rest, (v) => '${v.round()}');
    tile('Gewicht (kg)', weight, _n);
    if (trend(weight) case (final a, final b)?) {
      if (bmi(a) case final x?) tiles.add(_tile('BMI', _n(x), 'Anfang: ${_n(bmi(b)!)}'));
    }
    for (final name in const ['ldl', 'hba1c']) {
      final s = series.where((s) => s.name.toLowerCase().contains(name)).firstOrNull;
      if (s != null) tiles.add(_tile(s.last.unit.isEmpty ? s.name : '${s.name} (${s.last.unit})', _n(s.last.value), 'zuerst: ${_n(s.points.first.$2.value)}'));
    }
    tile('Schritte pro Tag', steps, (v) => '${v.round()}');
    tile('Schlaf pro Nacht (Std.)', sleep, _hm);

    final checkups = HealthRecords.of(state, RecordKind.checkup);
    final vaccines = HealthRecords.of(state, RecordKind.vaccine);
    final todo = <List<String>>[
      for (final d in HealthDue.report(state, findings, now)) [d.title, d.status(now), HealthRecords.month(d.date ?? d.due)],
      for (final s in series)
        if (s.last.outside) [s.name, 'zuletzt ${[_n(s.last.value), if (s.last.unit.isNotEmpty) s.last.unit].join(' ')}, außerhalb: mit der Praxis besprechen', ''],
    ];

    final ekg = findings.where((f) => f.kind == FindingKind.ekg).take(3).toList();
    final ekgPages = await _pages(ekg, originals);
    final ai = await summary?.call(HealthCoach.overall(repo, findings, now).join('\n'));
    final due = HealthDue.report(state, findings, now);
    final first = SummaryPage(
      title: 'Gesundheitsbericht ${now.year}',
      date: _date(now),
      ai: ai,
      lab: series,
      tiles: [
        if (trend(bpHi) case (final a, final b)?)
          if (trend(bpLo) case (final c, final d)?) (label: 'Blutdruck', value: '${a.round()}/${c.round()}', note: 'Anfang ${b.round()}/${d.round()}'),
        for (final (label, s) in [(rest.isEmpty ? 'Puls' : 'Ruhepuls', rest.isEmpty ? pulse : rest), ('Gewicht kg', weight), ('Schritte/Tag', steps)])
          if (trend(s) case (final a, final b)?) (label: label, value: label == 'Gewicht kg' ? _n(a) : '${a.round()}', note: 'Anfang ${label == 'Gewicht kg' ? _n(b) : '${b.round()}'}'),
        if (trend(sleep) case (final a, final b)?) (label: 'Schlaf Std.', value: _hm(a), note: 'Anfang ${_hm(b)}'),
      ],
      trends: [
        if (weight.length > 1) (label: 'Gewicht kg', points: _weekly(weight)),
        if (bpHi.length > 1) (label: 'Blutdruck oben', points: _weekly(bpHi)),
        if (rest.length > 1) (label: 'Ruhepuls', points: _weekly(rest)) else if (pulse.length > 1) (label: 'Puls', points: _weekly(pulse)),
        if (steps.length > 1) (label: 'Schritte je Tag', points: _weekly(steps)),
      ],
      findings: [
        ...SummaryPage.fromLab(series),
        for (final f in ekg.take(1)) (title: 'EKG vom ${_date(f.date)}', meaning: _gist(f.text), level: 1),
        for (final f in findings.where((f) => f.kind == FindingKind.arzt && f.text.isNotEmpty).take(2)) (title: f.title, meaning: _gist(f.text), level: 1),
      ],
      steps: [for (final d in due) '${d.title}: ${d.status(now)}'],
    );

    _chapters.clear();
    final body = <pw.Widget>[
      pw.Text('Gesundheitsbericht ${now.year}', style: pw.TextStyle(fontSize: 26, fontWeight: pw.FontWeight.bold, color: _blue)),
      line([?emergency['name'], if (person.birth != null) 'geb. ${_date(person.birth!)}', if (person.age(now) != null) '${person.age(now)} Jahre', if (height != null) '${height.round()} cm'].join(' · ')),
      small('Erstellt am ${_date(now)}. Zeitraum: bis zu zwölf Monate. Eigene Angaben und Messwerte, keine ärztliche Untersuchung.'),
      pw.SizedBox(height: 8),
      pw.Wrap(children: tiles),
      if (tiles.isNotEmpty) small('Mittel der letzten vier Wochen, verglichen mit den ersten vier Wochen mit Werten.'),
      if (todo.isNotEmpty) ...[head('Was zu tun ist'), _table(['Thema', 'Stand', 'Wann'], todo)],

      chapter('Notfalldaten, Diagnosen und Medikamente'),
      pw.Container(
        padding: const pw.EdgeInsets.all(8),
        decoration: pw.BoxDecoration(color: const PdfColor.fromInt(0xFFFDF0F0), border: pw.Border.all(color: const PdfColor.fromInt(0xFFF0B4B4))),
        child: pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.stretch,
          children: [
            pw.Text('Im Notfall wichtig', style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold, color: _red)),
            for (final f in HealthRecords.emergencyFields.entries.skip(1)) line('${f.value}: ${emergency[f.key] ?? 'keine Angabe'}'),
          ],
        ),
      ),
      if (person.history.trim().isNotEmpty) ...[head('Gesundheitsgeschichte'), line(person.history.trim())],
      if (HealthRecords.of(state, RecordKind.diagnosis) case final d when d.isNotEmpty) ...[
        head('Diagnosen'),
        _table(['Diagnose', 'ICD-10', 'Seit', 'Stand'], [for (final r in d) [r['name'] ?? '', r['icd'] ?? '', r['since'] ?? '', r['status'] ?? '']]),
      ],
      if (meds.isNotEmpty) ...[
        head('Medikationsplan'),
        _table(['Medikament', 'Stärke', for (final t in medTimes) t, 'Tage', 'Grund'], [
          for (final m in meds) [m.name, m.dose, for (final t in medTimes) m.times.contains(t) ? 'x' : '-', m.dayText, m.reason],
        ], size: 8),
      ],

      if (bpHi.isNotEmpty || pulse.isNotEmpty || rest.isNotEmpty) ...[
        chapter('Herz und Kreislauf'),
        if (bpHi.length > 1) _chart('Blutdruck, Wochenmittel in mmHg', [_weekly(bpHi), _weekly(bpLo)], limits: const [(135, '135 (oben)'), (85, '85 (unten)')]),
        if (pulse.length > 1) _chart('Puls, Wochenmittel', [_weekly(pulse)]),
        if (rest.length > 1) _chart('Ruhepuls, Wochenmittel', [_weekly(rest)]),
        if (hrv.length > 1) _chart('Herzfrequenzvariabilität (RMSSD) in ms', [_weekly(hrv)]),
        if ([
          for (final (label, s, unit) in [('Sauerstoffsättigung', year('spo2'), '%'), ('VO2max, geschätzt', vo2, 'ml/kg/min'), ('Atemfrequenz', year('resp'), '/min'), ('Körpertemperatur', year('temp'), '°C')])
            if (s.isNotEmpty) [label, '${_n(s.last.$2)} $unit', _date(s.last.$1)],
        ] case final other when other.isNotEmpty)
          _table(['Wert', 'Zuletzt', 'Am'], other),
      ],

      if (ekg.isNotEmpty) ...[chapter('EKG'), for (final f in ekg) ..._ekgEntry(f, ekgPages)],

      if (series.isNotEmpty) ...[
        chapter('Blutwerte'),
        ..._labWidgets(series),
        if (series.any((s) => s.last.outside)) ...[head('Was die auffälligen Werte bedeuten'), ..._meanings(series.where((s) => s.last.outside))],
      ],

      if (weight.isNotEmpty) ...[
        chapter('Gewicht und Körper'),
        if (weight.length > 1) _chart('Gewicht, Wochenmittel in kg', [_weekly(weight)], limits: [if (goals.weight != null) (goals.weight!, 'Ziel ${_n(goals.weight!)} kg')]),
        _table(['Wert', 'Anfang', 'Jetzt', 'Veränderung'], [
          for (final (label, s, unit) in [('Gewicht', weight, 'kg'), ('Körperfett', year('fat'), '%'), ('Magermasse', year('lean'), 'kg'), ('Körperwasser', year('water'), 'kg'), ('Knochenmasse', year('bone'), 'kg'), ('Grundumsatz', year('bmr'), 'kcal')])
            if (trend(s) case (final a, final b)?) [label, '${_n(b)} $unit', '${_n(a)} $unit', '${a >= b ? '+' : ''}${_n(a - b)} $unit'],
        ]),
      ],

      ..._activity(health, steps, goals, now),

      if (sleep.isNotEmpty) ...[
        chapter('Schlaf'),
        _bars('Schlafdauer je Nacht, Monatsmittel in Stunden', _monthly(sleep, now, _mean), goal: 420, goalLabel: '7 Stunden', show: _hm),
        ..._phases(health, now),
      ],

      if (HealthRecords.of(state, RecordKind.operation) case final ops when ops.isNotEmpty) ...[
        chapter('Operationen'),
        _table(['Datum', 'Eingriff', 'Einrichtung', 'Verlauf'], [for (final r in ops) [r['date'] ?? '', r['name'] ?? '', r['place'] ?? '', r['course'] ?? '']]),
      ],
      if (findings.where((f) => f.kind == FindingKind.arzt && f.text.isNotEmpty).toList() case final docs when docs.isNotEmpty) ...[
        chapter('Arzt, Klinik, sonstige Berichte'),
        for (final f in docs) ...[head(f.title), for (final p in f.text.split('\n')) line(p)],
      ],
      if (checkups.isNotEmpty || vaccines.isNotEmpty) chapter('Vorsorge und Impfungen'),
      if (checkups.isNotEmpty) ...[
        head('Vorsorge'),
        _table(['Untersuchung', 'Zuletzt', 'Nächste', 'Status'], [
          for (final r in checkups) [r['name'] ?? '', r['last'] ?? '', ..._planned(state, RecordKind.checkup, r, now)],
        ]),
      ],
      if (vaccines.isNotEmpty) ...[
        head('Impfungen'),
        _table(['Impfung gegen', 'Zuletzt', 'Nächste'], [for (final r in vaccines) [r['name'] ?? '', r['date'] ?? '', r['next'] ?? '']]),
      ],

      if (report != null) ...[chapter('${report.title} (KI)'), for (final p in report.text.split('\n')) line(p)],

      ...first.rest(),
      ..._glossary([for (final f in findings) f.text, ?report?.text, for (final s in series) s.name].join(' '), ai),

      chapter('Datenquellen und Aussagekraft'),
      _table(['Daten', 'Quelle', 'Aussagekraft'], const [
        ['Blutwerte', 'Laborblatt, von der KI abgelesen', 'hoch, Ablesefehler möglich: Original zählt'],
        ['Arzt, Klinik, sonstige', 'Praxis, Klinik, Messgerät', 'Arzt hoch, Gerät mittel'],
        ['Blutdruck, Gewicht', 'Messgerät, Waage', 'gut bei richtiger Messung'],
        ['Körperfett, Magermasse', 'Impedanzmessung', 'mittel, nur Verlauf'],
        ['EKG zu Hause', 'Heimgerät', 'mittel, nur für den Rhythmus'],
        ['Schritte, Aktivität, Puls', 'Uhr, Telefon', 'gut für Verläufe'],
        ['Schlafphasen, VO2max, HRV', 'Uhr, Ring', 'gering bis mittel, Schätzwerte'],
      ]),
      pw.SizedBox(height: 6),
      line(HealthFindings.note),
    ];

    final doc = pw.Document()..addPage(first.page());
    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(32),
        maxPages: 80,
        footer: (c) => pw.Text(plain('Gesundheitsbericht ${now.year} - Seite ${c.pageNumber} von ${c.pagesCount}'), style: const pw.TextStyle(fontSize: 8)),
        build: (_) => [
          for (final w in body) ...[if (_chapters.contains(w)) pw.NewPage(freeSpace: 170), w],
        ],
      ),
    );
    return Uint8List.fromList(await doc.save());
  }

  static List<pw.Widget> _activity(MoveHealth health, List<(DateTime, double)> steps, HealthGoals goals, DateTime now) {
    final sessions = <(DateTime, int, int, String)>[];
    for (var i = 0; i < 365; i++) {
      final day = DateTime(now.year, now.month, now.day - i);
      final v = health.value('sport', day);
      if (v is! List) continue;
      for (final s in v) {
        if (s is List && s.length >= 4 && s[0] is num && s[1] is num && s[2] is num) {
          sessions.add((day, (s[1] as num).toInt() - (s[0] as num).toInt(), (s[2] as num).toInt(), '${s[3]}'));
        }
      }
    }
    if (steps.isEmpty && sessions.isEmpty) return const [];
    // Minuten je Woche: Summe im Monat durch die Zahl der Wochen.
    final minutes = [
      for (var i = 11; i >= 0; i--)
        if (DateTime(now.year, now.month - i) case final m)
          if (sessions.where((s) => s.$1.year == m.year && s.$1.month == m.month).toList() case final l when l.isNotEmpty)
            (_months[m.month - 1], l.fold(0, (a, s) => a + s.$2) / ((i == 0 ? now.day : DateTime(m.year, m.month + 1, 0).day) / 7)),
    ];
    final names = {for (final s in sessions) s.$4};
    final longest = [...sessions]..sort((a, b) => b.$2.compareTo(a.$2));
    return [
      chapter('Aktivität und Training'),
      if (steps.isNotEmpty) _bars('Schritte pro Tag, Monatsmittel', _monthly(steps, now, _mean), goal: goals.steps?.toDouble(), goalLabel: 'dein Ziel', show: (v) => '${v.round()}'),
      if (minutes.isNotEmpty) _bars('Aktivität, Minuten pro Woche', minutes, goal: 150, goalLabel: '150 Minuten (Empfehlung der WHO)', show: (v) => '${v.round()}'),
      if (sessions.isNotEmpty) ...[
        head('Training nach Art'),
        _table(['Art', 'Einheiten', 'Dauer (Std.)', 'Strecke (km)'], [
          for (final n in names)
            if (sessions.where((s) => s.$4 == n).toList() case final l)
              [n, '${l.length}', _hm(l.fold(0, (a, s) => a + s.$2).toDouble()), _n(l.fold(0, (a, s) => a + s.$3) / 1000)],
        ]),
        head('Längste Einheiten'),
        _table(['Datum', 'Art', 'Dauer', 'Strecke (km)'], [for (final s in longest.take(3)) [_date(s.$1), s.$4, _hm(s.$2.toDouble()), _n(s.$3 / 1000)]]),
      ],
    ];
  }

  /// Schlafphasen der letzten 30 Nächte, falls Uhr oder Ring sie liefern.
  static List<pw.Widget> _phases(MoveHealth health, DateTime now) {
    final sum = [0.0, 0.0, 0.0];
    var nights = 0;
    for (var i = 0; i < 30; i++) {
      final v = health.value('phases', DateTime(now.year, now.month, now.day - i));
      if (v is! List || v.length < 3) continue;
      nights++;
      for (var p = 0; p < 3; p++) {
        sum[p] += (v[p] as num).toDouble();
      }
    }
    if (nights == 0) return const [];
    return [
      head('Schlafphasen, Mittel aus $nights Nächten'),
      _table(['Tiefschlaf', 'REM-Schlaf', 'Leichtschlaf'], [[for (final s in sum) '${_hm(s / nights)} Std.']]),
    ];
  }

  /// Der Anfang eines Befunds in einer Zeile, für die Fassung ohne KI.
  static String _gist(String text) {
    final line = plain(text).split('\n').map((l) => l.trim()).firstWhere((l) => l.length > 30, orElse: () => plain(text).trim());
    return line.isEmpty ? 'Noch nicht beurteilt.' : line;
  }

  /// Alle Fachbegriffe, die im Bericht vorkommen, am Ende erklärt.
  static List<pw.Widget> _glossary(String text, SummaryText? ai) {
    final terms = <String, String>{for (final m in HealthExplain.terms(text)) m.name: m.what};
    for (final t in ai?.terms ?? const <(String, String)>[]) {
      if (!terms.keys.any((k) => k.toLowerCase().contains(t.$1.toLowerCase()))) terms[t.$1] = t.$2;
    }
    if (terms.isEmpty) return const [];
    final names = terms.keys.toList()..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    return [
      head('Begriffe einfach erklärt'),
      for (final n in names)
        pw.Padding(
          padding: const pw.EdgeInsets.only(bottom: 3),
          child: pw.RichText(
            text: pw.TextSpan(
              style: const pw.TextStyle(fontSize: 9),
              children: [pw.TextSpan(text: plain('$n: '), style: pw.TextStyle(fontWeight: pw.FontWeight.bold)), pw.TextSpan(text: plain(terms[n]!))],
            ),
          ),
        ),
    ];
  }

  static Future<Uint8List> _document(String title, DateTime now, List<pw.Widget> body, {SummaryPage? first, int maxPages = 30}) async {
    final doc = pw.Document();
    if (first != null) doc.addPage(first.page());
    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(32),
        maxPages: maxPages,
        footer: (c) => pw.Text(plain('$title - erstellt am ${_date(now)} - Seite ${c.pageNumber} von ${c.pagesCount}'), style: const pw.TextStyle(fontSize: 8)),
        build: (_) => [chapter(title), ...body, pw.SizedBox(height: 10), line(HealthFindings.note)],
      ),
    );
    return Uint8List.fromList(await doc.save());
  }

  static List<pw.Widget> _trends(MoveHealth health, DateTime now) => [
    for (final (title, type, part) in const [('Gewicht (kg)', 'weight', null), ('Blutdruck oben', 'bp', 0), ('Blutdruck unten', 'bp', 1), ('Puls', 'pulse', null), ('Schritte', 'steps', null)])
      if (healthSeries(health, type, now, index: part) case final s when s.length > 1) _chart('$title, 90 Tage', [s]),
  ];

  static List<pw.Widget> _meanings(Iterable<LabSeries> series) => [
    for (final s in series)
      pw.Padding(padding: const pw.EdgeInsets.only(bottom: 4), child: line(HealthExplain.sentence(s.last))),
  ];

  /// Ein einzelner Bericht: Einschätzung des Coaches oder ein Befund. [health] ergänzt die Kurven.
  static Future<Uint8List> single(String title, String text, DateTime now, {List<LabValue> values = const [], MoveHealth? health, bool ekg = false, SummaryWriter? summary}) async {
    final series = labSeries([Finding(id: 'single', kind: FindingKind.labor, date: now, values: values)]);
    final ai = await summary?.call([title, text, for (final v in values) v.text].join('\n'));
    final first = SummaryPage(
      title: title,
      date: _date(now),
      ai: ai,
      lab: series,
      trends: [
        if (health != null)
          for (final (label, type, part) in const [('Gewicht kg', 'weight', null), ('Blutdruck oben', 'bp', 0), ('Puls', 'pulse', null), ('Schritte', 'steps', null)])
            if (healthSeries(health, type, now, index: part) case final s when s.length > 1) (label: label, points: s),
      ],
      findings: [...SummaryPage.fromLab(series), if (values.isEmpty) (title: ekg ? 'Ergebnis des EKG' : 'Inhalt', meaning: _gist(text), level: 1)],
    );
    return _document(title, now, first: first, [
      for (final p in text.split('\n')) line(p),
      if (values.isNotEmpty) head('Deine Werte, einfach erklärt'),
      for (final v in values) pw.Padding(padding: const pw.EdgeInsets.only(bottom: 4), child: line('${v.outside ? '* ' : ''}${HealthExplain.sentence(v)}')),
      if (health != null) ..._trends(health, now),
      ...first.rest(),
      ..._glossary([text, for (final v in values) v.name].join(' '), ai),
    ]);
  }

  /// Die verknüpfte Gesamtbeurteilung: nur der Text, ohne Anhänge. Versteht „## “, „- “ und „[ ] “.
  /// Deckblatt mit den Rahmendaten; die Beurteilung beginnt auf der nächsten Seite.
  static List<pw.Widget> _cover(MoveRepo repo, List<Finding> findings, DateTime now) {
    final state = repo.state;
    final health = MoveHealth(state);
    final person = HealthPerson.of(state);
    final emergency = HealthRecords.emergency(state);
    final meds = Medication.of(state);
    final weight = healthWeight(health, now);
    final bmi = person.bmi(weight);
    double? mean(String type, {int? part}) {
      final s = healthSeries(health, type, now, days: 28, index: part);
      return s.isEmpty ? null : _mean([for (final p in s) p.$2]);
    }

    final hi = mean('bp', part: 0), lo = mean('bp', part: 1), rest = mean('rhr') ?? mean('pulse'), steps = mean('steps'), sleep = mean('sleep');
    String count(FindingKind k) {
      final l = findings.where((f) => f.kind == k).map((f) => f.date).toList()..sort();
      return l.isEmpty ? '${k.label}: keine' : '${k.label}: ${l.length} (${_date(l.first)} bis ${_date(l.last)})';
    }

    return [
      _table(['Angabe', 'Wert'], [
        ['Name', emergency['name'] ?? 'keine Angabe'],
        ['Geburtsdatum', person.birth == null ? 'keine Angabe' : '${_date(person.birth!)} (${person.age(now)} Jahre)'],
        if (person.sex.isNotEmpty) ['Geschlecht', person.sex],
        ['Größe', person.height == null ? 'keine Angabe' : '${person.height} cm'],
        ['Gewicht', weight == null ? 'keine Angabe' : '${_n(weight)} kg'],
        if (bmi != null) ['BMI', _n(bmi)],
        if (hi != null && lo != null) ['Blutdruck (4 Wochen)', '${hi.round()}/${lo.round()} mmHg'],
        if (rest != null) ['Ruhepuls / Puls (4 Wochen)', '${rest.round()}'],
        if (steps != null) ['Schritte je Tag (4 Wochen)', '${steps.round()}'],
        if (sleep != null) ['Schlaf je Nacht (4 Wochen)', '${_hm(sleep)} Std.'],
        for (final f in HealthRecords.emergencyFields.entries.skip(1))
          if (emergency[f.key] case final v?) [f.value, v],
      ], size: 10),
      if (HealthRecords.of(state, RecordKind.diagnosis) case final d when d.isNotEmpty) ...[
        head('Diagnosen'),
        _table(['Diagnose', 'Seit', 'Stand'], [for (final r in d) [r['name'] ?? '', r['since'] ?? '', r['status'] ?? '']]),
      ],
      if (meds.isNotEmpty) ...[
        head('Medikamente'),
        _table(['Medikament', 'Stärke', 'Grund'], [for (final m in meds) [m.name, m.dose, m.reason]]),
      ],
      head('Grundlage dieser Beurteilung'),
      for (final k in FindingKind.values) line(count(k)),
      pw.NewPage(),
    ];
  }

  /// Alles, was für das Jahr [year] in Feder steht: Übersicht je Monat, Befunde, Befinden
  /// und die Werte jedes Tages. Im laufenden Jahr steht die Akte (Person, Diagnosen,
  /// Medikamente, Impfungen …) davor. Ohne KI, es verlässt nichts das Gerät.
  static Future<Uint8List> archive(MoveRepo repo, List<Finding> findings, int year, DateTime now) {
    final state = repo.state;
    final health = MoveHealth(state);
    final end = year == now.year ? DateTime(now.year, now.month, now.day) : DateTime(year, 12, 31);
    final days = [for (var d = DateTime(year); !d.isAfter(end); d = DateTime(d.year, d.month, d.day + 1)) d];
    double? number(Object? v) => v is num ? v.toDouble() : null;
    String pair(Object? v) => v is List && v.length > 1 && v[0] is num && v[1] is num ? '${(v[0] as num).round()}/${(v[1] as num).round()}' : '';
    String one(Object? v, [String Function(double)? show]) => number(v) == null ? '' : (show ?? _n)(number(v)!);
    // Je Monat das Mittel der Tage mit Werten.
    double? monthly(String type, int month, {int? part}) {
      final values = [
        for (final d in days)
          if (d.month == month)
            if (number(part == null ? health.value(type, d) : switch (health.value(type, d)) { final List l when l.length > part => l[part] as Object?, _ => null }) case final v?) v,
      ];
      return values.isEmpty ? null : _mean(values);
    }

    final months = <List<String>>[];
    final stepBars = <(String, double)>[], weightBars = <(String, double)>[], sleepBars = <(String, double)>[];
    for (var m = 1; m <= end.month; m++) {
      final steps = monthly('steps', m), sleep = monthly('sleep', m), weight = monthly('weight', m);
      final hi = monthly('bp', m, part: 0), lo = monthly('bp', m, part: 1), pulse = monthly('rhr', m) ?? monthly('pulse', m);
      if (steps != null) stepBars.add((_months[m - 1], steps));
      if (weight != null) weightBars.add((_months[m - 1], weight));
      if (sleep != null) sleepBars.add((_months[m - 1], sleep));
      if ([steps, sleep, weight, hi, pulse].every((v) => v == null)) continue;
      months.add([
        _months[m - 1],
        steps == null ? '' : '${steps.round()}',
        sleep == null ? '' : _hm(sleep),
        weight == null ? '' : _n(weight),
        hi == null || lo == null ? '' : '${hi.round()}/${lo.round()}',
        pulse == null ? '' : '${pulse.round()}',
      ]);
    }

    final daily = <List<String>>[];
    final more = <List<String>>[];
    const others = {
      'fat': ('Körperfett', '%'), 'lean': ('Magermasse', 'kg'), 'bone': ('Knochenmasse', 'kg'), 'water': ('Körperwasser', 'kg'),
      'bmr': ('Grundumsatz', 'kcal'), 'spo2': ('Sauerstoff', '%'), 'temp': ('Temperatur', '°C'), 'hrv': ('HFV', 'ms'),
      'vo2': ('VO2max', ''), 'resp': ('Atemfrequenz', '/min'),
    };
    for (final d in days) {
      final row = [
        one(health.value('steps', d)),
        one(health.value('sleep', d), _hm),
        one(health.value('weight', d)),
        pair(health.value('bp', d)),
        one(health.value('pulse', d)),
        one(health.value('rhr', d)),
      ];
      if (row.any((c) => c.isNotEmpty)) daily.add([_date(d), ...row]);
      for (final e in others.entries) {
        if (number(health.value(e.key, d)) case final v?) more.add([_date(d), e.value.$1, '${_n(v)} ${e.value.$2}'.trim()]);
      }
      if (health.value('sport', d) case final List sessions) {
        for (final s in sessions) {
          if (s is List && s.length >= 4 && s[0] is num && s[1] is num && s[2] is num) {
            final meters = (s[2] as num).toDouble();
            more.add([_date(d), '${s[3]}', '${(s[1] as num).toInt() - (s[0] as num).toInt()} Min.${meters > 0 ? ', ${_n(meters / 1000)} km' : ''}']);
          }
        }
      }
      if (health.value('phases', d) case final List phases when phases.length >= 3 && phases.every((v) => v is num)) {
        more.add([_date(d), 'Schlafphasen', 'Tief ${_hm((phases[0] as num).toDouble())}, REM ${_hm((phases[1] as num).toDouble())}, leicht ${_hm((phases[2] as num).toDouble())}']);
      }
    }

    final own = [for (final f in findings) if (f.date.year == year) f]..sort((a, b) => a.date.compareTo(b.date));
    final moods = [for (final e in MoodLog.all(state).reversed) if (e.day.startsWith('$year-')) e];
    return _document('Gesundheitsakte $year', now, maxPages: 200, [
      if (year == now.year) ...[
        ..._cover(repo, findings, now),
        for (final kind in [RecordKind.operation, RecordKind.vaccine, RecordKind.checkup])
          if (HealthRecords.of(state, kind) case final list when list.isNotEmpty) ...[
            head(kind.label),
            _table([...kind.fields.values], [for (final r in list) [for (final k in kind.fields.keys) r[k] ?? '']]),
          ],
      ],
      if (months.isNotEmpty) ...[
        chapter('Übersicht je Monat'),
        _table(['Monat', 'Schritte je Tag', 'Schlaf', 'Gewicht kg', 'Blutdruck', 'Puls'], months),
        if (stepBars.isNotEmpty) _bars('Schritte je Tag, Monatsmittel', stepBars, show: (v) => '${v.round()}'),
        if (weightBars.isNotEmpty) _bars('Gewicht (kg)', weightBars),
        if (sleepBars.isNotEmpty) _bars('Schlaf je Nacht (Stunden)', sleepBars, show: _hm),
      ],
      if (own.isNotEmpty) ...[
        chapter('Befunde'),
        for (final f in own) ...[
          head(f.title),
          for (final v in f.values) line(v.text),
          for (final t in f.text.split('\n'))
            if (t.trim().isNotEmpty) line(t),
        ],
      ],
      if (moods.isNotEmpty) ...[
        chapter('Befinden'),
        _table(['Tag', 'Zeit', 'Befinden', 'Notiz'], [for (final e in moods) [e.day, e.slot.label, e.mood.label, e.text]]),
      ],
      if (daily.isNotEmpty) ...[
        chapter('Werte je Tag'),
        _table(['Datum', 'Schritte', 'Schlaf', 'Gewicht', 'Blutdruck', 'Puls', 'Ruhepuls'], daily, size: 8),
      ],
      if (more.isNotEmpty) ...[
        chapter('Weitere Werte und Aktivitäten'),
        _table(['Datum', 'Art', 'Wert'], more, size: 8),
      ],
    ]);
  }

  static Future<Uint8List> verdict(String title, String text, DateTime now, {MoveRepo? repo, List<Finding> findings = const []}) => _document(title, now, [
    if (repo != null) ..._cover(repo, findings, now),
    for (final raw in text.replaceAll('**', '').split('\n'))
      if (raw.trim().startsWith('#'))
        head(raw.trim().replaceFirst(RegExp(r'^#+\s*'), ''))
      else if (RegExp(r'^\s*(- )?\[ ?\]').hasMatch(raw))
        pw.Padding(
          padding: const pw.EdgeInsets.only(bottom: 4),
          child: pw.Row(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Container(width: 9, height: 9, margin: const pw.EdgeInsets.only(top: 1, right: 6), decoration: pw.BoxDecoration(border: pw.Border.all(width: 0.8))),
              pw.Expanded(child: line(raw.replaceFirst(RegExp(r'^\s*(- )?\[ ?\]\s*'), ''))),
            ],
          ),
        )
      else if (raw.trim().isEmpty)
        pw.SizedBox(height: 4)
      else
        line(raw),
    ..._glossary([text, for (final f in findings) for (final v in f.values) v.name].join(' '), null),
  ]);

  /// Alle Blutwerte im Vergleich mit Erklärung, dazu das letzte Gesamtbild der KI.
  static Future<Uint8List> lab(List<Finding> findings, DateTime now, {MoveRepo? repo, SummaryWriter? summary}) async {
    final series = labSeries(findings);
    final overview = repo == null ? null : HealthCoach.reports(repo).where((r) => r.lab).firstOrNull;
    final ai = series.isEmpty ? null : await summary?.call(['Blutwerte:', ...labTable(findings), ?overview?.text].join('\n'));
    final first = SummaryPage(
      title: 'Blutbericht',
      date: _date(now),
      ai: ai,
      lab: series,
      trends: [
        for (final s in series.where((s) => s.points.length > 1).take(4)) (label: s.name, points: [for (final p in s.points) (p.$1, p.$2.value)]),
      ],
      findings: SummaryPage.fromLab(series),
    );
    return _document('Blutbericht', now, first: first, [
      if (series.isEmpty) line('Noch keine abgelesenen Blutwerte.'),
      if (overview != null) ...[head('${overview.title} (KI)'), for (final p in overview.text.split('\n')) line(p)],
      ..._labWidgets(series),
      if (series.isNotEmpty) ...[head('Welcher Wert steht wofür?'), ..._meanings(series)],
      ...first.rest(),
      ..._glossary(overview?.text ?? '', ai),
    ]);
  }

  /// Alle EKGs mit Einordnung, Originalseiten (die neuesten sechs) und Begriffen.
  static Future<Uint8List> ekg(List<Finding> findings, DateTime now, {Future<Uint8List?> Function(String id)? originals, SummaryWriter? summary}) async {
    final all = findings.where((f) => f.kind == FindingKind.ekg).toList();
    final pages = await _pages(all.take(6), originals);
    final ai = all.isEmpty ? null : await summary?.call([for (final f in all.take(6)) 'EKG vom ${f.stamp}: ${f.text}'].join('\n'));
    final first = SummaryPage(
      title: 'EKG-Bericht',
      date: _date(now),
      ai: ai,
      picture: all.isEmpty ? null : pages[all.first.id]?.firstOrNull,
      pictureTitle: all.isEmpty ? '' : 'Neueste Aufnahme: ${all.first.title}',
      tiles: [
        (label: 'Aufnahmen', value: '${all.length}', note: ''),
        if (all.isNotEmpty) (label: 'Neueste', value: _date(all.first.date), note: Finding.clock(all.first.date)),
        (label: 'Beurteilt', value: '${all.where((f) => f.text.isNotEmpty).length}', note: ''),
      ],
      findings: [for (final f in all.take(4)) (title: 'EKG vom ${_date(f.date)}', meaning: _gist(f.text), level: 1)],
    );
    return _document('EKG-Bericht', now, first: first, [
      if (all.isEmpty) line('Noch keine EKGs.'),
      if (all.isNotEmpty) _table(['Aufnahme', 'Beurteilt'], [for (final f in all) ['${_date(f.date)} ${Finding.clock(f.date)}'.trim(), f.text.isEmpty ? 'noch nicht' : 'ja']]),
      for (final f in all) ..._ekgEntry(f, pages),
      ...first.rest(),
      ..._glossary([for (final f in all) f.text].join(' '), ai),
    ]);
  }

  static Future<Uint8List> vaccines(MoveRepo repo, DateTime now) {
    final list = HealthRecords.of(repo.state, RecordKind.vaccine);
    final planned = [for (final r in list) (r['name'] ?? '', _planned(repo.state, RecordKind.vaccine, r, now))];
    final late = [for (final p in planned) if (p.$2[1] == 'überfällig') p.$1];
    final first = SummaryPage(
      title: 'Impfbericht',
      date: _date(now),
      tiles: [
        (label: 'Impfungen', value: '${list.length}', note: 'in deiner Akte'),
        (label: 'Überfällig', value: '${late.length}', note: ''),
        (label: 'Ohne Termin', value: '${planned.where((p) => p.$2[1] == 'kein Termin eingetragen').length}', note: ''),
      ],
      findings: [
        for (final p in planned)
          (
            title: p.$1,
            meaning: 'Schützt vor: ${HealthExplain.vaccine(p.$1)} ${p.$2[0].isEmpty ? p.$2[1] : 'Nächste: ${p.$2[0]} (${p.$2[1]})'}',
            level: p.$2[1] == 'überfällig' ? 2 : (p.$2[1] == 'kein Termin eingetragen' ? 1 : 0),
          ),
      ]..sort((a, b) => b.level.compareTo(a.level)),
      steps: [if (late.isNotEmpty) 'Auffrischung mit der Praxis klären: ${late.join(', ')}'],
    );
    return _document('Impfbericht', now, first: first, [
      ...first.rest(),
      if (list.isEmpty) line('Noch keine Impfungen in der Akte.'),
      if (list.isNotEmpty)
        _table(['Impfung gegen', 'Schützt vor', 'Zuletzt', 'Nächste', 'Stand'], [
          for (final r in list)
            [
              r['name'] ?? '',
              HealthExplain.vaccine(r['name'] ?? ''),
              r['date'] ?? '',
              ..._planned(repo.state, RecordKind.vaccine, r, now),
            ],
        ]),
      line('Ob eine Auffrischung nötig ist, klärt die Praxis anhand des Impfausweises.'),
    ]);
  }

  /// Nächster Termin und Stand einer Vorsorge oder Impfung; Gelöschtes bleibt leer.
  static List<String> _planned(MoveState state, RecordKind kind, HealthRecord r, DateTime now) {
    final due = HealthRecords.due(r), item = HealthDue.forRecord(state, kind, r);
    if (due == null) return ['', 'kein Termin eingetragen'];
    return switch (item?.state) {
      DueState.dropped => ['', ''],
      DueState.taken || DueState.moved => [DueItem.day(item!.date!), item.status(now)],
      _ => [HealthRecords.month(due), HealthRecords.status(due, now)],
    };
  }

  static Future<Map<String, List<PageImage>>> _pages(Iterable<Finding> findings, Future<Uint8List?> Function(String id)? originals) async {
    final out = <String, List<PageImage>>{};
    if (originals == null) return out;
    for (final f in findings) {
      try {
        final bytes = await originals(f.id);
        if (bytes != null) out[f.id] = await renderPages(bytes);
      } on Object {
        // Ohne Bild bleibt die Einordnung.
      }
    }
    return out;
  }

  static List<pw.Widget> _ekgEntry(Finding f, Map<String, List<PageImage>> pages) => [
    head(f.title),
    for (final p in (f.text.isEmpty ? 'Noch nicht beurteilt.' : f.text).split('\n')) line(p),
    for (final i in pages[f.id] ?? const <PageImage>[])
      pw.Padding(
        padding: const pw.EdgeInsets.only(top: 6),
        child: pw.Image(pw.RawImage(bytes: i.rgba, width: i.width, height: i.height), height: 300, fit: pw.BoxFit.contain),
      ),
  ];
}
