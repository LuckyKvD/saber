/// Verbrauchsbericht als PDF: A4 hoch, hell, Diagramme als Vektorgrafik, Zählerfotos am Ende.
library;

import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:saber/data/usage/usage_calc.dart';
import 'package:saber/data/usage/usage_chart_data.dart';
import 'package:saber/data/usage/usage_cost.dart';
import 'package:saber/data/usage/usage_model.dart';
import 'package:saber/data/usage/usage_photos.dart';
import 'package:saber/data/usage/usage_report.dart';

class UsagePdfCancelled implements Exception {
  const UsagePdfCancelled();
}

const _lightColors = {Light.green: 0xFF2E7D32, Light.yellow: 0xFFB26A00, Light.red: 0xFFC62828, Light.grey: 0xFF6B6B6B};

pw.Widget _light(Rating r) => pw.Container(
  padding: const pw.EdgeInsets.symmetric(horizontal: 5, vertical: 1),
  color: PdfColor.fromInt(_lightColors[r.light]!),
  child: pw.Text(
    '${switch (r.light) { Light.green => 'OK', Light.yellow => '!', Light.red => '!!', Light.grey => '?' }} ${r.light.label}',
    style: const pw.TextStyle(color: PdfColors.white),
  ),
);

/// Säulen ab null; Vorjahr hell mit Rand, geschätzte Werte schraffiert (auch in Schwarz-Weiß lesbar).
pw.Widget _chart(ChartSet data) {
  if (data.isEmpty) return pw.Text('Noch nicht genug Ablesungen für dieses Diagramm.');
  final high = data.highest <= 0 ? 1.0 : data.highest;
  final magnitude = math.pow(10, (math.log(high) / math.ln10).floor()).toDouble();
  final scale = (high / magnitude).ceil() * magnitude;
  const height = 110.0, axis = 44.0;
  final n = data.labels.length;
  final step = math.max(1, (n / 12).ceil());
  // Titel, Säulen und Legende bleiben auf derselben Seite.
  return pw.Inseparable(
    child: pw.Column(
    crossAxisAlignment: pw.CrossAxisAlignment.start,
    children: [
      pw.Text('${data.title} (${data.unit})', style: pw.TextStyle(fontWeight: pw.FontWeight.bold)),
      pw.SizedBox(height: 4),
      pw.Row(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.SizedBox(
            width: axis,
            height: height,
            child: pw.Column(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              crossAxisAlignment: pw.CrossAxisAlignment.end,
              children: [
                for (var k = 4; k >= 0; k--) pw.Text('${usageNumber(scale * k / 4, digits: scale < 10 ? 2 : 0)} ', style: const pw.TextStyle(fontSize: 7)),
              ],
            ),
          ),
          pw.Expanded(
            child: pw.SizedBox(
              height: height,
              child: pw.CustomPaint(
                painter: (g, size) {
                  final slot = size.x / n, bar = slot * 0.8 / data.series.length;
                  g
                    ..setStrokeColor(PdfColors.grey400)
                    ..setLineWidth(0.4);
                  for (var k = 0; k <= 4; k++) {
                    g
                      ..drawLine(0, size.y * k / 4, size.x, size.y * k / 4)
                      ..strokePath();
                  }
                  for (var k = 0; k < data.series.length; k++) {
                    final s = data.series[k];
                    for (var i = 0; i < n; i++) {
                      final v = s.values[i];
                      if (v.value == null) continue;
                      final x = slot * i + slot * 0.1 + bar * k, h = v.value! / scale * size.y;
                      g
                        ..setFillColor(PdfColor.fromInt(s.color))
                        ..drawRect(x, 0, bar, h)
                        ..fillPath()
                        ..setStrokeColor(PdfColors.black)
                        ..setLineWidth(0.4)
                        ..drawRect(x, 0, bar, h)
                        ..strokePath();
                      if (v.estimated) {
                        g.setStrokeColor(PdfColors.white);
                        for (var y = 3.0; y < h; y += 4) {
                          g
                            ..drawLine(x, y - 3, x + bar, math.min(h, y))
                            ..strokePath();
                        }
                      }
                    }
                  }
                },
              ),
            ),
          ),
        ],
      ),
      pw.Padding(
        padding: const pw.EdgeInsets.only(left: axis, top: 2),
        child: pw.Row(
          children: [
            for (var i = 0; i < n; i += step) pw.Expanded(child: pw.Text(data.labels[i], style: const pw.TextStyle(fontSize: 7), textAlign: pw.TextAlign.center)),
          ],
        ),
      ),
      pw.Row(
        children: [
          for (final s in data.series) ...[
            pw.Container(width: 8, height: 8, color: PdfColor.fromInt(s.color)),
            pw.Text(' ${s.name}   ', style: const pw.TextStyle(fontSize: 8)),
          ],
          pw.Text('schraffiert = geschätzt', style: const pw.TextStyle(fontSize: 8)),
        ],
      ),
      pw.SizedBox(height: 10),
    ],
    ),
  );
}

pw.Widget _table(List<String> head, List<List<String>> rows) => pw.TableHelper.fromTextArray(
  headers: head,
  data: rows,
  headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 8),
  cellStyle: const pw.TextStyle(fontSize: 8),
  headerDecoration: const pw.BoxDecoration(color: PdfColors.grey300),
  cellAlignment: pw.Alignment.centerLeft,
);

String _n(double? v, [int digits = 2]) => v == null ? '–' : usageNumber(v, digits: digits);

String _time(Reading r) => r.minute == null ? '' : '${(r.minute! ~/ 60).toString().padLeft(2, '0')}:${(r.minute! % 60).toString().padLeft(2, '0')}';

/// [missing] erhält die Anzahl nicht verfügbarer Fotos. Fotos werden nacheinander verkleinert.
Future<Uint8List> usagePdf(
  UsageReport report, {
  bool photos = true,
  Future<Uint8List?> Function(String name)? load,
  void Function(int done, int total)? onProgress,
  bool Function()? cancelled,
  void Function(int missing)? missing,
}) async {
  final regular = pw.Font.ttf(await rootBundle.load('assets/fonts/liberation/LiberationSans-Regular.ttf'));
  final bold = pw.Font.ttf(await rootBundle.load('assets/fonts/liberation/LiberationSans-Bold.ttf'));
  final doc = pw.Document(theme: pw.ThemeData.withFont(base: regular, bold: bold));

  final list = photos ? report.photos : const <(Reading, String)>[];
  final images = <pw.MemoryImage?>[];
  var lost = 0;
  for (var i = 0; i < list.length; i++) {
    if (cancelled?.call() ?? false) throw const UsagePdfCancelled();
    final raw = await (load ?? UsagePhotos.load)(list[i].$2);
    final small = raw == null ? null : preparePhoto(raw, edge: 1100, limit: 160 * 1024);
    if (small == null) lost++;
    images.add(small == null ? null : pw.MemoryImage(small));
    onProgress?.call(i + 1, list.length);
  }
  missing?.call(lost);
  final numbers = [for (final p in list) p.$2];

  pw.Widget footer(pw.Context c) => pw.Align(
    alignment: pw.Alignment.centerRight,
    child: pw.Text('Seite ${c.pageNumber} von ${c.pagesCount}', style: const pw.TextStyle(fontSize: 8)),
  );

  doc.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      maxPages: 400,
      footer: footer,
      build: (_) => [
        pw.Text('Verbrauch', style: pw.TextStyle(fontSize: 20, fontWeight: pw.FontWeight.bold)),
        pw.Text('Zeitraum ${report.range} · erstellt am ${usageDate(report.created)}'),
        pw.SizedBox(height: 10),
        for (final m in report.meters)
          pw.Padding(
            padding: const pw.EdgeInsets.only(bottom: 6),
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Row(
                  children: [
                    pw.Text('${m.meter.label}  ', style: pw.TextStyle(fontWeight: pw.FontWeight.bold)),
                    if (m.series.readings.isNotEmpty && effectiveNumbers(m.series.readings).last.isNotEmpty)
                      pw.Text('Zählernummer ${effectiveNumbers(m.series.readings).last}  ', style: const pw.TextStyle(fontSize: 9)),
                    if (m.result != null) _light(m.result!.rating),
                  ],
                ),
                pw.Text(
                  m.result == null
                      ? 'Noch keine Auswertung möglich.'
                      : '${_n(m.result!.current.perDay)} ${m.meter.unit} je Tag. ${m.result!.rating.reason}',
                  style: const pw.TextStyle(fontSize: 9),
                ),
              ],
            ),
          ),
        for (final (g, line) in report.contracts) pw.Text('${g.label}: $line', style: const pw.TextStyle(fontSize: 9)),
        if (report.costs.isNotEmpty) ...[
          pw.Header(level: 1, text: 'Kosten'),
          _table(
            ['Monat', 'Gruppe', 'Netto €', 'Brutto €', 'Hinweis'],
            [
              for (final (g, year, month, c) in report.costs)
                ['${usageMonths[month - 1]} $year', g.label, _n(c.net), _n(c.gross), c.preliminary ? 'vorläufig' : (c.estimated ? 'geschätzt' : '')],
            ],
          ),
        ],
        for (final m in report.meters) ...[
          pw.Header(level: 1, text: m.meter.label),
          _chart(monthChart(m.series, report.to.year)),
          _chart(yearChart(m.series)),
          if (costMonthChart(report.tariffs, m.series, report.to.year, gas: report.gas) case final c when !c.isEmpty) _chart(c),
          if (costYearChart(report.tariffs, m.series, gas: report.gas) case final c when !c.isEmpty) _chart(c),
          if (m.months.isNotEmpty)
            _table(
              ['Monat', 'Verbrauch ${m.meter.unit}', 'Vorjahr ${m.meter.unit}', 'Änderung je Tag', 'Ampel'],
              [
                for (final x in m.months)
                  [
                    '${usageMonths[x.month - 1]} ${x.year}',
                    x.now == null ? 'Lücke' : '${_n(x.now!.amount)}${x.now!.estimated ? ' (geschätzt)' : ''}',
                    x.before == null ? '–' : '${_n(x.before!.amount)}${x.before!.estimated ? ' (geschätzt)' : ''}',
                    x.percent == null ? '–' : '${x.percent! > 0 ? '+' : ''}${_n(x.percent, 0)} %',
                    x.rating?.light.label ?? '–',
                  ],
              ],
            ),
        ],
        pw.Header(level: 1, text: 'Ablesungen'),
        _table(
          ['Datum', 'Uhrzeit', 'Zähler', 'Zählernummer', 'Stand', 'Notiz', if (photos) 'Foto'],
          [
            for (final r in report.readings)
              [
                usageDate(r.day),
                _time(r),
                r.meter.label,
                r.number,
                '${usageNumber(r.value)} ${r.meter.unit}',
                r.note,
                if (photos) r.photos.map((p) => '${numbers.indexOf(p) + 1}').join(', '),
              ],
          ],
        ),
      ],
    ),
  );

  // Vier Fotos je Seite, unverzerrt.
  for (var start = 0; start < list.length; start += 4) {
    if (cancelled?.call() ?? false) throw const UsagePdfCancelled();
    pw.Widget cell(int i) {
      if (i >= list.length) return pw.Expanded(child: pw.SizedBox());
      final r = list[i].$1;
      return pw.Expanded(
        child: pw.Padding(
          padding: const pw.EdgeInsets.all(6),
          child: pw.Column(
            children: [
              pw.Expanded(
                child: images[i] == null ? pw.Center(child: pw.Text('Foto nicht verfügbar')) : pw.Image(images[i]!, fit: pw.BoxFit.contain),
              ),
              pw.SizedBox(height: 4),
              pw.Text(
                'Foto ${i + 1}: ${r.meter.label}, ${usageDate(r.day)}${r.minute == null ? '' : ' ${_time(r)}'}, Stand ${usageNumber(r.value)} ${r.meter.unit}',
                style: const pw.TextStyle(fontSize: 8),
                textAlign: pw.TextAlign.center,
              ),
            ],
          ),
        ),
      );
    }

    doc.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4,
        build: (c) => pw.Column(
          children: [
            if (start == 0) pw.Text('Zählerfotos', style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold)),
            pw.Expanded(child: pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.stretch, children: [cell(start), cell(start + 1)])),
            pw.Expanded(child: pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.stretch, children: [cell(start + 2), cell(start + 3)])),
            footer(c),
          ],
        ),
      ),
    );
  }
  return doc.save();
}
