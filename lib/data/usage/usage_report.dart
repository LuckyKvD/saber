/// Die Zahlen eines Exports (Zeitraum und Gruppen) und die Excel-Datei daraus.
library;

import 'dart:typed_data';

import 'package:saber/data/move/move_state.dart';
import 'package:saber/data/sheet/sheet_chart.dart';
import 'package:saber/data/sheet/sheet_filter.dart';
import 'package:saber/data/sheet/sheet_format.dart';
import 'package:saber/data/sheet/sheet_model.dart';
import 'package:saber/data/sheet/xlsx_io.dart';
import 'package:saber/data/usage/usage_calc.dart';
import 'package:saber/data/usage/usage_chart_data.dart';
import 'package:saber/data/usage/usage_contract.dart';
import 'package:saber/data/usage/usage_data.dart';
import 'package:saber/data/usage/usage_model.dart';
import 'package:saber/data/usage/usage_tariff.dart';

class MonthRow {
  const MonthRow(this.year, this.month, this.now, this.before, this.rating);
  final int year, month;
  final Period? now, before;
  final Rating? rating;

  double? get percent => now == null || before == null || before!.perDay.abs() < 1e-6 ? null : (now!.perDay - before!.perDay) / before!.perDay * 100;
}

class MeterReport {
  const MeterReport(this.series, this.result, this.months, this.readings);
  final Series series;
  final UsageResult? result;
  final List<MonthRow> months;

  /// Ablesungen im Zeitraum, älteste zuerst.
  final List<Reading> readings;
  UsageMeter get meter => series.meter;
}

class UsageReport {
  UsageReport._(this.from, this.to, this.created, this.meters);
  final DateTime from, to, created;
  final List<MeterReport> meters;

  /// Kosten je Monat und Gruppe (nur mit Tarifen und wenn berechenbar).
  List<(UsageGroup, int, int, Cost)> costs = [];

  /// Vertragsende und letzter Kündigungstag je laufendem Vertrag.
  List<(UsageGroup, String)> contracts = [];

  String get range => '${usageDate(from)} – ${usageDate(to)}';

  List<Reading> get readings => [for (final m in meters) ...m.readings];

  /// Fotos in der Reihenfolge Zähler und Datum; die Nummer ist der Platz + 1.
  List<(Reading, String)> get photos => [
    for (final r in readings)
      for (final p in r.photos) (r, p),
  ];

  static UsageReport of(MoveState state, {required Set<UsageGroup> groups, DateTime? from, required DateTime to, DateTime? now, bool withCosts = true}) {
    final all = state.readings;
    final used = [for (final r in all) if (groups.contains(r.meter.group)) r]..sort((a, b) => a.time.compareTo(b.time));
    final first = dayOf(from ?? (used.isEmpty ? to : used.first.day));
    final last = dayOf(to);
    final meters = <MeterReport>[];
    for (final m in UsageMeter.values) {
      if (!groups.contains(m.group)) continue;
      final series = state.series(m, all);
      if (series.readings.isEmpty) continue;
      final inside = [for (final r in series.readings) if (!r.day.isBefore(first) && !r.day.isAfter(last)) r];
      final end = series.readings.lastIndexWhere((r) => !r.day.isAfter(last));
      final months = <MonthRow>[];
      for (var d = usageDay(first.year, first.month, 1); !d.isAfter(last); d = usageDay(d.year, d.month + 1, 1)) {
        final p = series.month(d.year, d.month);
        if (p == null && series.month(d.year - 1, d.month) == null) continue;
        months.add(MonthRow(d.year, d.month, p, series.month(d.year - 1, d.month), series.monthRating(d.year, d.month)));
      }
      meters.add(MeterReport(series, end < 0 ? null : series.result(end), months, inside));
    }
    final report = UsageReport._(first, last, now ?? DateTime.now(), meters);
    final tariffs = state.tariffs;
    final today = dayOf(now ?? DateTime.now());
    final gas = state.gasFactors;
    for (final m in meters) {
      if (!withCosts || m.meter == UsageMeter.feed) continue;
      for (final x in m.months) {
        final p = x.now;
        if (p == null) continue;
        final end = usageDay(x.year, x.month, lastDayOfMonth(x.year, x.month));
        final t = tariffs.where((t) => t.group == m.meter.group && t.activeOn(end)).lastOrNull;
        if (t == null) continue;
        final c = tariffCost(t, m.series, usageTime(p.from), usageTime(p.to), gas: gas, estimated: p.estimated);
        if (c != null) report.costs.add((m.meter.group, x.year, x.month, c));
      }
    }
    for (final t in tariffs) {
      if (groups.contains(t.group) && t.group != UsageGroup.water && t.activeOn(today)) report.contracts.add((t.group, contractLine(t, today)));
    }
    return report;
  }

  // ---------------------------------------------------------------- Excel

  Uint8List xlsx() {
    final wb = Workbook();
    wb.sheets
      ..clear()
      ..add(Sheet('Übersicht'));

    String number(double? v, [int digits = 3]) {
      if (v == null) return '';
      return rawNumber(double.parse(v.toStringAsFixed(digits)));
    }

    String text(String s) => s.isEmpty || (parseLiteral(s).value == s && !s.startsWith('=')) ? s : "'$s";

    void row(int si, int r, List<String> cells, {int at = 0, bool bold = false}) {
      for (var c = 0; c < cells.length; c++) {
        if (cells[c].isEmpty) continue;
        wb.setRaw(si, at + c, r, cells[c]);
        // Datumswerte als Datum anzeigen (sonst stünde dort die Tageszahl).
        final fmt = parseLiteral(cells[c]).fmt;
        if (fmt != null) wb.setStyle(si, at + c, r, wb.sheets[si].at(at + c, r)!.style.copyWith(fmt: fmt));
        if (bold) {
          final style = wb.sheets[si].at(at + c, r)!.style;
          wb.setStyle(si, at + c, r, style.copyWith(bold: true));
        }
      }
    }

    void widths(int si, List<double> w) {
      for (var c = 0; c < w.length; c++) {
        wb.sheets[si].colWidths[c] = w[c];
      }
    }

    row(0, 0, ['Zähler', 'Letzter Stand', 'Einheit', 'Abgelesen am', 'Verbrauch je Tag', 'Vorjahr je Tag', 'Veränderung %', 'Ampel', 'Begründung'], bold: true);
    var r = 1;
    for (final m in meters) {
      final last = m.series.readings.where((x) => !x.day.isAfter(to)).lastOrNull;
      final res = m.result;
      final then = res?.lastYear;
      final now = res?.compared ?? res?.current;
      row(0, r++, [
        m.meter.label,
        number(last?.value, 4),
        m.meter.unit,
        last == null ? '' : usageDate(last.day),
        number(res?.current.perDay),
        number(then?.perDay),
        then == null || now == null || then.perDay.abs() < 1e-6 ? '' : number((now.perDay - then.perDay) / then.perDay * 100, 1),
        res?.rating.light.label ?? '',
        text(res?.rating.reason ?? ''),
      ]);
    }
    for (final (g, line) in contracts) {
      row(0, r++, [g.label, text(line)]);
    }
    wb.sheets[0].freezeRows = 1;
    widths(0, [160, 120, 80, 110, 130, 120, 120, 70, 420]);

    for (final group in UsageGroup.values) {
      final own = [for (final m in meters) if (m.meter.group == group) m];
      if (own.isEmpty) continue;
      final si = wb.addSheet(group.label);
      var line = 0;
      for (final m in own) {
        final years = {for (final x in m.months) x.year}.toList()..sort();
        final head = line;
        row(si, line++, ['Monat (${m.meter.short})', 'Vorjahr ${m.meter.unit}', 'Zeitraum ${m.meter.unit}', 'Veränderung % je Tag', 'Ampel', 'Hinweis'], bold: true);
        for (final x in m.months) {
          row(si, line++, [
            usageDate(usageDay(x.year, x.month, lastDayOfMonth(x.year, x.month))),
            number(x.before?.amount),
            number(x.now?.amount),
            number(x.percent, 1),
            x.rating?.light.label ?? '',
            x.now == null ? 'Lücke' : (x.now!.estimated ? 'geschätzt' : ''),
          ]);
        }
        if (years.isNotEmpty) {
          wb.sheets[si].charts.add(
            SheetChart(
              type: 'column',
              c1: 0,
              r1: head,
              c2: 2,
              r2: line - 1,
              title: '${m.meter.short} je Monat',
              colors: [usageColor(m.meter, previous: true), usageColor(m.meter)],
              xTitle: 'Monat',
              yTitle: m.meter.unit,
              x: 660,
              // Der Excel-Schreiber rechnet mit 30 px je Zeile.
              y: head * 30.0,
              w: 560,
              h: 560,
            ),
          );
        }
        // Platz, damit sich die Diagramme untereinander nicht überdecken.
        line = line + 2 > head + 21 ? line + 2 : head + 21;
      }
      wb.sheets[si].freezeRows = 1;
      widths(si, [150, 120, 120, 150, 70, 90]);
    }

    if (costs.isNotEmpty) {
      final k = wb.addSheet('Kosten');
      row(k, 0, ['Monat', 'Gruppe', 'Netto €', 'Brutto €', 'Hinweis'], bold: true);
      var at = 1;
      for (final (g, year, month, c) in costs) {
        row(k, at++, [usageDate(usageDay(year, month, lastDayOfMonth(year, month))), g.label, number(c.net, 2), number(c.gross, 2), c.preliminary ? 'vorläufig' : (c.estimated ? 'geschätzt' : '')]);
      }
      wb.sheets[k].freezeRows = 1;
      widths(k, [100, 80, 90, 90, 90]);
    }

    final si = wb.addSheet('Ablesungen');
    row(si, 0, ['Datum', 'Uhrzeit', 'Zähler', 'Stand', 'Einheit', 'Zählernummer', 'Notiz', 'Foto-Nr.'], bold: true);
    final numbers = [for (final p in photos) p.$2];
    var line = 1;
    for (final x in readings) {
      row(si, line++, [
        usageDate(x.day),
        x.minute == null ? '' : "'${(x.minute! ~/ 60).toString().padLeft(2, '0')}:${(x.minute! % 60).toString().padLeft(2, '0')}",
        x.meter.label,
        number(x.value, 4),
        x.meter.unit,
        x.number.isEmpty ? '' : "'${x.number}",
        text(x.note),
        x.photos.map((p) => '${numbers.indexOf(p) + 1}').join(', '),
      ]);
    }
    wb.sheets[si]
      ..freezeRows = 1
      ..filter = SheetFilter(0, 0, 7, line > 1 ? line - 1 : 1);
    widths(si, [100, 70, 140, 110, 60, 110, 240, 70]);
    wb.chartChanged();
    return XlsxExport.build(wb);
  }
}
