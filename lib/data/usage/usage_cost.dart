/// Kosten je Monat und Jahr aus Verbrauch und den jeweils gültigen Preisen.
library;

import 'package:saber/data/usage/usage_calc.dart';
import 'package:saber/data/usage/usage_chart_data.dart';
import 'package:saber/data/usage/usage_model.dart';
import 'package:saber/data/usage/usage_tariff.dart';

/// Der Tarif, der an [day] gilt; bei Überschneidung der zuletzt begonnene.
Tariff? _active(List<Tariff> tariffs, DateTime day, bool feed) => tariffs
    .where((t) => t.activeOn(day) && (feed ? t.feedPrice.isNotEmpty : t.hasPrices))
    .lastOrNull;

/// Gibt es zu diesem Zeitpunkt schon einen Preis je verbrauchter Einheit?
bool _priced(Tariff t, double at) => t.components.any(
  (c) => !c.perYear && Change.latest(c.values, at) != null,
);

/// Kosten eines Kalendermonats. Die gemessene Menge je Tag wird auf die Tage
/// des Monats gerechnet, ein Tarif- oder Preiswechsel teilt den Monat.
/// `null`, wenn Ablesungen, Tarif oder Preis für einen Teil fehlen.
Cost? monthCost(
  List<Tariff> all,
  Series series,
  int year,
  int month, {
  List<GasFactor> gas = const [],
}) {
  final period = series.month(year, month);
  if (period == null) return null;
  final feed = series.meter == UsageMeter.feed;
  final tariffs = [for (final t in all) if (t.group == series.meter.group) t];
  final first = usageDay(year, month, 1), next = usageDay(year, month + 1, 1);
  var total = Cost.zero;
  var day = first;
  while (day.isBefore(next)) {
    final tariff = _active(tariffs, day, feed);
    if (tariff == null) return null;
    var end = usageDay(day.year, day.month, day.day + 1);
    while (end.isBefore(next) && _active(tariffs, end, feed)?.id == tariff.id) {
      end = usageDay(end.year, end.month, end.day + 1);
    }
    final from = usageTime(day), to = usageTime(end);
    if (!feed && !_priced(tariff, from)) return null;
    final part = tariffCost(
      tariff,
      series,
      from,
      to,
      gas: gas,
      quantity: period.perDay * (end.difference(day).inDays),
      feed: feed,
      estimated: period.estimated,
    );
    if (part == null) return null;
    total = total + part;
    day = end;
  }
  return total;
}

/// Summe eines Jahres; [months] sagt, wie viele Monate darin stecken.
({Cost cost, int months, double amount})? yearCost(
  List<Tariff> tariffs,
  Series series,
  int year, {
  List<GasFactor> gas = const [],
}) {
  var sum = Cost.zero;
  var months = 0;
  var amount = 0.0;
  for (var m = 1; m <= 12; m++) {
    final c = monthCost(tariffs, series, year, m, gas: gas);
    if (c == null) continue;
    final p = series.month(year, m)!;
    sum = sum + c;
    amount += p.perDay * (usageDay(year, m + 1, 1).difference(usageDay(year, m, 1)).inDays);
    months++;
  }
  return months == 0 ? null : (cost: sum, months: months, amount: amount);
}

String _title(Series s) => s.meter == UsageMeter.feed ? 'Gutschrift' : 'Kosten';

ChartSet costMonthChart(
  List<Tariff> tariffs,
  Series s,
  int year, {
  List<GasFactor> gas = const [],
}) {
  ChartValue of(int y, int m) {
    final c = monthCost(tariffs, s, y, m, gas: gas);
    return ChartValue(c?.gross, estimated: c != null && (c.estimated || c.preliminary));
  }

  return ChartSet(
    title: '${s.meter.label}: ${_title(s)} je Monat',
    unit: '€',
    labels: usageMonths,
    series: [
      (name: '${year - 1}', color: usageColor(s.meter, previous: true), values: [for (var m = 1; m <= 12; m++) of(year - 1, m)]),
      (name: '$year', color: usageColor(s.meter), values: [for (var m = 1; m <= 12; m++) of(year, m)]),
    ],
  );
}

/// Kosten je Jahr; „*“ = nicht alle zwölf Monate berechenbar.
ChartSet costYearChart(
  List<Tariff> tariffs,
  Series s, {
  List<GasFactor> gas = const [],
}) {
  final years = <int>[
    if (s.readings.isNotEmpty)
      for (var y = s.readings.first.day.year; y <= s.readings.last.day.year; y++) y,
  ];
  final values = [for (final y in years) yearCost(tariffs, s, y, gas: gas)];
  return ChartSet(
    title: '${s.meter.label}: ${_title(s)} je Jahr',
    unit: '€',
    labels: [
      for (var i = 0; i < years.length; i++)
        '${years[i]}${values[i] != null && values[i]!.months < 12 ? ' *' : ''}',
    ],
    series: [
      (
        name: s.meter.short,
        color: usageColor(s.meter),
        values: [
          for (final v in values)
            ChartValue(v?.cost.gross, estimated: v != null && (v.months < 12 || v.cost.estimated || v.cost.preliminary)),
        ],
      ),
    ],
  );
}
