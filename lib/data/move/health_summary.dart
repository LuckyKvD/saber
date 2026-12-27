import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:pdf/pdf.dart' hide PdfDocument;
import 'package:pdf/widgets.dart' as pw;
import 'package:saber/data/move/health_coach.dart';
import 'package:saber/data/move/health_explain.dart';
import 'package:saber/data/move/health_findings.dart';
import 'package:saber/data/move/health_report_pdf.dart';
import 'package:saber/data/move/lab_overview.dart';

/// Ein Befund auf Seite 1. [level]: 0 = gut, 1 = beobachten, 2 = bald klären.
typedef SummaryFinding = ({String title, String meaning, int level});

/// Der von der KI geschriebene Teil der Kurzfassung.
class SummaryText {
  const SummaryText({this.headline = '', this.findings = const [], this.steps = const [], this.terms = const []});
  final String headline;
  final List<SummaryFinding> findings;
  final List<String> steps;
  final List<(String, String)> terms;

  bool get isEmpty => headline.isEmpty && findings.isEmpty;

  /// Liest die Antwort der KI; `null`, wenn sie nicht brauchbar ist.
  static SummaryText? parse(String answer) {
    final from = answer.indexOf('{'), to = answer.lastIndexOf('}');
    if (from < 0 || to <= from) return null;
    try {
      final j = jsonDecode(answer.substring(from, to + 1)) as Map<String, dynamic>;
      List<Map<dynamic, dynamic>> maps(Object? v) => v is List ? [for (final e in v) if (e is Map) e] : const [];
      final out = SummaryText(
        headline: '${j['kurz'] ?? ''}'.trim(),
        findings: [
          for (final f in maps(j['befunde']))
            if ('${f['titel'] ?? ''}'.trim().isNotEmpty)
              (
                title: '${f['titel']}'.trim(),
                meaning: '${f['bedeutung'] ?? ''}'.trim(),
                level: switch ('${f['stufe']}') { 'klaeren' || 'klären' => 2, 'gut' => 0, _ => 1 },
              ),
        ]..sort((a, b) => b.level.compareTo(a.level)),
        steps: [if (j['schritte'] is List) for (final s in j['schritte'] as List) if ('$s'.trim().isNotEmpty) '$s'.trim()],
        terms: [for (final t in maps(j['begriffe'])) if ('${t['wort'] ?? ''}'.isNotEmpty) ('${t['wort']}', '${t['erklaerung'] ?? ''}')],
      );
      return out.isEmpty ? null : out;
    } on Object {
      return null;
    }
  }
}

/// Liefert zum Berichtstext den KI-Teil, oder `null` für die Fassung ohne KI.
typedef SummaryWriter = Future<SummaryText?> Function(String report);

abstract class HealthSummaryAi {
  static const system =
      '${HealthFindings.plainLanguage}'
      'Du fasst einen Gesundheitsbericht für die erste Seite zusammen und sprichst die Person mit „du“ an. Antworte nur mit einem JSON-Objekt, ohne Text davor oder danach: '
      '{"kurz": "zwei Sätze Gesamtbild, höchstens 240 Zeichen", '
      '"befunde": [{"titel": "Feststellung, höchstens 55 Zeichen", "bedeutung": "was das bedeutet bzw. bedeuten kann, höchstens 150 Zeichen", "stufe": "klaeren | beobachten | gut"}], '
      '"schritte": ["höchstens drei nächste Schritte, je höchstens 100 Zeichen"], '
      '"begriffe": [{"wort": "Fachbegriff oder Abkürzung aus dem Bericht", "erklaerung": "ein Satz"}]}. '
      'Höchstens sechs Befunde: alle wesentlichen aus allen Teilen des Berichts, das Dringendste zuerst, auch mindestens ein guter, wenn es einen gibt. '
      'Nimm alle medizinischen Begriffe und Abkürzungen des Berichts in die Begriffe auf. Stelle keine Diagnose, ändere keine Medikamente, erfinde nichts.';

  static const _extension = '.sum';

  /// Fragt die KI höchstens einmal je Berichtsstand; [kind] trennt die Berichtsarten.
  static Future<SummaryText?> write(String kind, String report) async {
    final name = '$kind--${sha256.convert(utf8.encode(report)).toString().substring(0, 24)}$_extension';
    try {
      final cached = await HealthFindings.files.read(name);
      if (cached != null) {
        final text = SummaryText.parse(utf8.decode(cached));
        if (text != null) return text;
      }
    } on Object {
      // Ohne gespeicherte Fassung wird neu gefragt.
    }
    try {
      final answer = await HealthCoach.ask(system, report);
      final text = SummaryText.parse(answer);
      if (text == null) return null;
      try {
        for (final old in await HealthFindings.files.names()) {
          if (old.startsWith('$kind--') && old.endsWith(_extension)) await HealthFindings.files.delete(old);
        }
        await HealthFindings.files.write(name, utf8.encode(answer));
      } on Object {
        // Dann wird beim nächsten Mal erneut gefragt.
      }
      return text;
    } on Object {
      return null;
    }
  }
}

/// Die gestaltete erste Seite eines Berichts. Sie bleibt immer genau eine Seite.
class SummaryPage {
  SummaryPage({
    required this.title,
    required this.date,
    this.tiles = const [],
    this.lab = const [],
    this.trends = const [],
    this.findings = const [],
    this.steps = const [],
    this.ai,
    this.picture,
    this.pictureTitle = '',
  });
  final String title, date;
  final List<({String label, String value, String note})> tiles;
  final List<LabSeries> lab;
  final List<({String label, List<(DateTime, double)> points})> trends;

  /// Fassung ohne KI; [ai] ersetzt sie.
  final List<SummaryFinding> findings;
  final List<String> steps;
  final SummaryText? ai;

  /// Ein Originalbild (z. B. das neueste EKG); dann passen nur vier Befunde auf die Seite.
  final ({Uint8List rgba, int width, int height})? picture;
  final String pictureTitle;

  static const width = 539.0;
  static const _navy = PdfColor.fromInt(0xFF0B2A55);
  static const _blue = PdfColor.fromInt(0xFF1C6DD0);
  static const _ink = PdfColor.fromInt(0xFF1F2933);
  static const _muted = PdfColor.fromInt(0xFF6B7785);
  static const _card = PdfColor.fromInt(0xFFF4F7FB);
  static const _colors = [PdfColor.fromInt(0xFF1F9D55), PdfColor.fromInt(0xFFE8920C), PdfColor.fromInt(0xFFD13B3B)];
  static const _soft = [PdfColor.fromInt(0xFFEAF7EF), PdfColor.fromInt(0xFFFDF4E3), PdfColor.fromInt(0xFFFCEDED)];
  static const _labels = ['GUT', 'BEOBACHTEN', 'BALD KLÄREN'];

  static String _cut(String t, int max) => t.length <= max ? t : '${t.substring(0, max - 3).trimRight()}...';
  static String _n(double v) => (v == v.roundToDouble() ? '${v.round()}' : v.toStringAsFixed(1)).replaceAll('.', ',');

  static pw.Widget _text(String t, double size, {PdfColor color = _ink, bool bold = false, int? lines}) => pw.Text(
    HealthReportPdf.plain(t),
    maxLines: lines,
    style: pw.TextStyle(fontSize: size, color: color, fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal, lineSpacing: 1),
  );

  static pw.Widget _box(pw.Widget child, {double? w, double? h, PdfColor color = _card, double pad = 8}) => pw.Container(
    width: w,
    height: h,
    padding: pw.EdgeInsets.all(pad),
    decoration: pw.BoxDecoration(color: color, borderRadius: pw.BorderRadius.circular(8)),
    child: child,
  );

  /// Ring: Anteil der Blutwerte im Bereich.
  pw.Widget _ring() {
    final out = lab.where((s) => s.last.outside).length, inside = lab.length - out;
    return _box(
      w: 170,
      h: 122,
      pw.Column(
        children: [
          _text('Blutwerte', 9, bold: true),
          pw.SizedBox(height: 4),
          pw.Stack(
            alignment: pw.Alignment.center,
            children: [
              pw.CustomPaint(
                size: const PdfPoint(72, 72),
                painter: (g, size) {
                  void arc(double from, double to, PdfColor color) {
                    if (to <= from) return;
                    g
                      ..setStrokeColor(color)
                      ..setLineWidth(11);
                    const c = 36.0, r = 30.0;
                    final n = math.max(2, ((to - from) * 90).round());
                    for (var i = 0; i <= n; i++) {
                      final a = math.pi / 2 - 2 * math.pi * (from + (to - from) * i / n);
                      final x = c + r * math.cos(a), y = c + r * math.sin(a);
                      i == 0 ? g.moveTo(x, y) : g.lineTo(x, y);
                    }
                    g.strokePath();
                  }

                  final share = inside / lab.length;
                  arc(0, share, _colors[0]);
                  arc(share, 1, _colors[2]);
                },
              ),
              _text('$inside/${lab.length}', 14, bold: true),
            ],
          ),
          pw.SizedBox(height: 4),
          _text(out == 0 ? 'alle im Bereich' : '$out außerhalb des Bereichs', 8, color: out == 0 ? _colors[0] : _colors[2], bold: true),
        ],
      ),
    );
  }

  /// Die Werte außerhalb (sonst die ersten) mit ihrer Lage zum Bereich.
  pw.Widget _ranges() {
    final shown = [...lab.where((s) => s.last.outside), ...lab.where((s) => !s.last.outside)].where((s) => s.last.low != null || s.last.high != null).take(5).toList();
    return _box(
      w: width - 176,
      h: 122,
      pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          _text('Wo deine Werte liegen (grün = Bereich)', 9, bold: true),
          pw.SizedBox(height: 5),
          for (final s in shown)
            pw.Padding(
              padding: const pw.EdgeInsets.only(bottom: 5),
              child: pw.Row(
                children: [
                  pw.SizedBox(width: 108, child: _text(_cut(s.name, 24), 8, lines: 1)),
                  _bar(s.last),
                  pw.SizedBox(width: 8),
                  _text('${_n(s.last.value)} ${_cut(s.last.unit, 9)} ${s.arrow == '↑' ? '(gestiegen)' : (s.arrow == '↓' ? '(gesunken)' : '')}', 8, color: s.last.outside ? _colors[2] : _ink, bold: s.last.outside, lines: 1),
                ],
              ),
            ),
        ],
      ),
    );
  }

  static pw.Widget _bar(LabValue v) {
    final lo = v.low, hi = v.high;
    final from = lo ?? 0, to = hi ?? math.max(lo! * 2, v.value * 1.2);
    final gap = math.max((to - from) * 0.35, 0.001);
    final min = math.max(0.0, from - gap), max = to + gap;
    const w = 130.0;
    double x(double value) => w * ((value - min) / (max - min)).clamp(0.0, 1.0);
    return pw.CustomPaint(
      size: const PdfPoint(w, 10),
      painter: (g, size) {
        g
          ..setFillColor(PdfColors.grey300)
          ..drawRRect(0, 3, w, 4, 2, 2)
          ..fillPath()
          ..setFillColor(_colors[0])
          ..drawRect(x(from), 3, x(hi == null ? max : to) - x(from), 4)
          ..fillPath()
          ..setFillColor(PdfColors.white)
          ..drawEllipse(x(v.value), 5, 5, 5)
          ..fillPath()
          ..setFillColor(v.outside ? _colors[2] : _navy)
          ..drawEllipse(x(v.value), 5, 3.6, 3.6)
          ..fillPath();
      },
    );
  }

  static pw.Widget _spark(({String label, List<(DateTime, double)> points}) t, double w) {
    final p = t.points;
    final values = [for (final e in p) e.$2];
    final low = values.reduce(math.min), high = values.reduce(math.max);
    final range = high - low < 0.001 ? 1.0 : high - low;
    final span = math.max(p.last.$1.difference(p.first.$1).inHours, 1);
    final diff = p.last.$2 - p.first.$2;
    return _box(
      w: w,
      h: 70,
      pad: 7,
      pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          _text(t.label, 7.5, color: _muted, lines: 1),
          _text('${_n(p.last.$2)}  (${diff >= 0 ? '+' : ''}${_n(diff)})', 10, bold: true, lines: 1),
          pw.SizedBox(height: 3),
          pw.CustomPaint(
            size: PdfPoint(w - 14, 26),
            painter: (g, size) {
              PdfPoint at((DateTime, double) e) => PdfPoint(2 + (size.x - 4) * e.$1.difference(p.first.$1).inHours / span, 3 + (size.y - 6) * (e.$2 - low) / range);
              g
                ..setStrokeColor(_blue)
                ..setLineWidth(1.4)
                ..moveTo(at(p.first).x, at(p.first).y);
              for (final e in p.skip(1)) {
                g.lineTo(at(e).x, at(e).y);
              }
              g
                ..strokePath()
                ..setFillColor(_navy)
                ..drawEllipse(at(p.last).x, at(p.last).y, 2.4, 2.4)
                ..fillPath();
            },
          ),
        ],
      ),
    );
  }

  static pw.Widget _finding(SummaryFinding f, double w) => pw.Container(
    width: w,
    height: 74,
    padding: const pw.EdgeInsets.fromLTRB(10, 7, 8, 6),
    decoration: pw.BoxDecoration(color: _soft[f.level], border: pw.Border(left: pw.BorderSide(color: _colors[f.level], width: 4))),
    child: pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        _text(_labels[f.level], 6.5, color: _colors[f.level], bold: true),
        pw.SizedBox(height: 2),
        _text(_cut(f.title, 60), 9.5, bold: true, lines: 1),
        pw.SizedBox(height: 2),
        _text(_cut(f.meaning, 155), 9, lines: 3),
      ],
    ),
  );

  List<SummaryFinding> get _all => ai?.findings.isNotEmpty == true ? ai!.findings : ([...findings]..sort((a, b) => b.level.compareTo(a.level)));

  int get _fits => picture == null ? 6 : 4;

  /// Befunde, die nicht mehr auf Seite 1 passen; sie stehen im Bericht darunter.
  List<pw.Widget> rest() => [
    if (_all.length > _fits) ...[
      HealthReportPdf.head('Weitere Punkte aus der Kurzfassung'),
      for (final f in _all.skip(_fits)) HealthReportPdf.line('${_labels[f.level]}: ${f.title}. ${f.meaning}'),
    ],
  ];

  pw.Widget build() {
    final all = _all;
    final shown = all.take(_fits).toList();
    final next = (ai?.steps.isNotEmpty == true ? ai!.steps : steps).take(3).toList();
    final headline = ai?.headline.isNotEmpty == true ? ai!.headline : _plainHeadline();
    final half = (width - 6) / 2;
    final sparks = trends.where((t) => t.points.length > 1).take(4).toList();
    final counts = [for (var l = 2; l >= 0; l--) if (all.where((f) => f.level == l).length case final n when n > 0) (l, n)];

    return pw.Column(
      mainAxisSize: pw.MainAxisSize.min,
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.Container(
          width: width,
          padding: const pw.EdgeInsets.fromLTRB(14, 11, 14, 11),
          decoration: pw.BoxDecoration(gradient: const pw.LinearGradient(colors: [_navy, _blue]), borderRadius: pw.BorderRadius.circular(10)),
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              _text('AUF EINEN BLICK · $date', 8, color: PdfColors.blue100, bold: true),
              pw.SizedBox(height: 2),
              _text(title, 20, color: PdfColors.white, bold: true, lines: 1),
              pw.SizedBox(height: 5),
              _text(_cut(headline, 260), 10, color: PdfColors.white, lines: 3),
            ],
          ),
        ),
        if (all.isNotEmpty) ...[
          pw.SizedBox(height: 6),
          pw.Row(
            children: [
              for (final (l, n) in counts)
                pw.Container(
                  margin: const pw.EdgeInsets.only(right: 6),
                  padding: const pw.EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                  decoration: pw.BoxDecoration(color: _colors[l], borderRadius: pw.BorderRadius.circular(9)),
                  child: _text('$n ${_labels[l].toLowerCase()}', 8, color: PdfColors.white, bold: true),
                ),
            ],
          ),
        ],
        if (tiles.isNotEmpty) ...[
          pw.SizedBox(height: 6),
          pw.Row(
            children: [
              for (final (i, t) in tiles.take(5).indexed) ...[
                if (i > 0) pw.SizedBox(width: 6),
                _box(
                  w: (width - 6 * (math.min(tiles.length, 5) - 1)) / math.min(tiles.length, 5),
                  h: 52,
                  pad: 7,
                  pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      _text(t.label, 7.5, color: _muted, lines: 1),
                      _text(t.value, 15, color: _navy, bold: true, lines: 1),
                      _text(t.note, 7, color: _muted, lines: 1),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ],
        if (tiles.isNotEmpty && sparks.isNotEmpty)
          pw.Padding(padding: const pw.EdgeInsets.only(top: 3), child: _text('Kacheln: Mittel der letzten vier Wochen. Kurven: Verlauf mit letztem Wert und Veränderung.', 7, color: _muted)),
        if (picture case final i?) ...[
          pw.SizedBox(height: 7),
          _box(
            w: width,
            pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                _text(pictureTitle, 9, bold: true),
                pw.SizedBox(height: 4),
                pw.SizedBox(width: width - 16, height: 200, child: pw.Image(pw.RawImage(bytes: i.rgba, width: i.width, height: i.height), fit: pw.BoxFit.contain)),
              ],
            ),
          ),
        ],
        if (lab.isNotEmpty) ...[pw.SizedBox(height: 6), pw.Row(children: [_ring(), pw.SizedBox(width: 6), _ranges()])],
        if (sparks.isNotEmpty) ...[
          pw.SizedBox(height: 6),
          pw.Row(
            children: [
              for (final (i, t) in sparks.indexed) ...[
                if (i > 0) pw.SizedBox(width: 6),
                _spark(t, (width - 6 * (sparks.length - 1)) / sparks.length),
              ],
            ],
          ),
        ],
        if (shown.isNotEmpty) ...[
          pw.SizedBox(height: 9),
          _text('Das Wichtigste und was es bedeutet', 12, color: _navy, bold: true),
          pw.SizedBox(height: 5),
          pw.Wrap(spacing: 6, runSpacing: 6, children: [for (final f in shown) _finding(f, half)]),
          if (all.length > shown.length) pw.Padding(padding: const pw.EdgeInsets.only(top: 4), child: _text(all.length - shown.length == 1 ? 'Ein weiterer Punkt ab Seite 2.' : '${all.length - shown.length} weitere Punkte ab Seite 2.', 8, color: _muted)),
        ],
        if (next.isNotEmpty) ...[
          pw.SizedBox(height: 9),
          _box(
            w: width,
            pad: 10,
            pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                _text('Deine nächsten Schritte', 11, color: _navy, bold: true),
                for (final (i, s) in next.indexed)
                  pw.Padding(
                    padding: const pw.EdgeInsets.only(top: 5),
                    child: pw.Row(
                      crossAxisAlignment: pw.CrossAxisAlignment.start,
                      children: [
                        pw.Container(
                          width: 14,
                          height: 14,
                          alignment: pw.Alignment.center,
                          decoration: const pw.BoxDecoration(color: _blue, shape: pw.BoxShape.circle),
                          child: _text('${i + 1}', 8, color: PdfColors.white, bold: true),
                        ),
                        pw.SizedBox(width: 6),
                        pw.SizedBox(width: width - 45, child: _text(_cut(s, 130), 9, lines: 2)),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ],
        pw.SizedBox(height: 7),
        _text('${ai == null ? 'Kurzfassung ohne KI.' : 'Kurzfassung von der KI, sie kann irren.'} Keine ärztliche Untersuchung. Einzelheiten und Begriffe ab Seite 2.', 7, color: _muted),
      ],
    );
  }

  String _plainHeadline() {
    final out = lab.where((s) => s.last.outside).length;
    final parts = [
      if (lab.isNotEmpty) out == 0 ? 'Alle ${lab.length} Blutwerte liegen im Bereich.' : '$out von ${lab.length} Blutwerten liegen außerhalb des Bereichs.',
      if (steps.isNotEmpty) steps.length == 1 ? 'Ein Punkt steht an.' : '${steps.length} Punkte stehen an.',
    ];
    return parts.isEmpty ? 'Die Übersicht über diesen Bericht.' : parts.join(' ');
  }

  /// Die Seite, die jedem Bericht voransteht.
  pw.Page page() => pw.Page(
    pageFormat: PdfPageFormat.a4,
    margin: const pw.EdgeInsets.all(28),
    build: (_) => pw.FittedBox(fit: pw.BoxFit.scaleDown, alignment: pw.Alignment.topCenter, child: pw.SizedBox(width: width, child: build())),
  );

  /// Befunde ohne KI aus den auffälligen Blutwerten.
  static List<SummaryFinding> fromLab(List<LabSeries> lab) => [
    for (final s in lab)
      if (s.last.outside) (title: '${s.name}: ${_n(s.last.value)} ${s.last.unit}'.trim(), meaning: HealthExplain.verdict(s.last), level: HealthExplain.verdict(s.last).contains('bald abklären') ? 2 : 1),
    if (lab.isNotEmpty && lab.every((s) => !s.last.outside)) (title: 'Blutwerte unauffällig', meaning: 'Alle Werte liegen im Bereich auf dem Laborblatt.', level: 0),
  ];
}
