/// Die Zahlen hinter den Diagrammen; App, PDF und Excel nutzen dieselben.
library;

import 'package:saber/data/usage/usage_calc.dart';
import 'package:saber/data/usage/usage_model.dart';

const usageMonths = ['Jan', 'Feb', 'Mär', 'Apr', 'Mai', 'Jun', 'Jul', 'Aug', 'Sep', 'Okt', 'Nov', 'Dez'];

/// Feste Farbe je Zähler (keine Ampelfarben); das Vorjahr ist die hellere Variante.
int usageColor(UsageMeter m, {bool previous = false}) {
  final base = switch (m) {
    UsageMeter.gas => 0xFF6A4C93,
    UsageMeter.draw => 0xFF1565C0,
    UsageMeter.feed => 0xFF8D6E63,
    UsageMeter.water => 0xFF00838F,
  };
  if (!previous) return base;
  int light(int c) => c + ((255 - c) * 0.55).round();
  return 0xFF000000 | (light((base >> 16) & 255) << 16) | (light((base >> 8) & 255) << 8) | light(base & 255);
}

class ChartValue {
  const ChartValue(this.value, {this.estimated = false});

  /// `null` = Lücke (keine Null).
  final double? value;
  final bool estimated;
}

class ChartSet {
  const ChartSet({required this.title, required this.unit, required this.labels, required this.series});
  final String title, unit;
  final List<String> labels;
  final List<({String name, int color, List<ChartValue> values})> series;

  bool get isEmpty => series.every((s) => s.values.every((v) => v.value == null));

  double get highest => series.expand((s) => s.values).fold(0, (m, v) => (v.value ?? 0) > m ? v.value! : m);
}

ChartSet monthChart(Series s, int year) {
  ChartValue of(int y, int m) {
    final p = s.month(y, m);
    return ChartValue(p?.amount, estimated: p?.estimated ?? false);
  }

  return ChartSet(
    title: '${s.meter.label}: Monate',
    unit: s.meter.unit,
    labels: usageMonths,
    series: [
      (name: '${year - 1}', color: usageColor(s.meter, previous: true), values: [for (var m = 1; m <= 12; m++) of(year - 1, m)]),
      (name: '$year', color: usageColor(s.meter), values: [for (var m = 1; m <= 12; m++) of(year, m)]),
    ],
  );
}

/// Verbrauch je Tag über die Zeit; [months] = null zeigt alles.
ChartSet dailyChart(Series s, {int? months, DateTime? today}) {
  final end = dayOf(today ?? DateTime.now());
  final from = months == null ? null : usageTime(usageDay(end.year, end.month - months, end.day));
  final parts = [
    for (final g in s.segments)
      if (g.to - g.from >= 1 && (from == null || g.to > from)) g,
  ];
  return ChartSet(
    title: '${s.meter.label}: Verbrauch je Tag',
    unit: '${s.meter.unit} je Tag',
    labels: [for (final g in parts) usageDate(DateTime.fromMillisecondsSinceEpoch(g.to.floor() * 86400000, isUtc: true))],
    series: [
      (name: s.meter.short, color: usageColor(s.meter), values: [for (final g in parts) ChartValue(g.amount / (g.to - g.from))]),
    ],
  );
}

ChartSet yearChart(Series s) {
  final years = <int>[];
  if (s.readings.isNotEmpty) {
    for (var y = s.readings.first.day.year; y <= s.readings.last.day.year; y++) {
      years.add(y);
    }
  }
  final values = [for (final y in years) s.year(y)];
  return ChartSet(
    title: '${s.meter.label}: Jahre',
    unit: s.meter.unit,
    labels: [for (var i = 0; i < years.length; i++) '${years[i]}${values[i] != null && !values[i]!.complete ? ' *' : ''}'],
    series: [
      (
        name: s.meter.short,
        color: usageColor(s.meter),
        values: [for (final v in values) ChartValue(v?.amount, estimated: v != null && (!v.complete || v.estimated))],
      ),
    ],
  );
}
