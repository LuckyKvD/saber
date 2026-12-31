/// Verbrauchsrechnung und Ampel. Verglichen wird immer der Verbrauch je Tag, nie der Zählerstand.
/// Berechnete Werte werden nicht gespeichert.
library;

import 'dart:math' as math;

import 'package:saber/data/usage/usage_model.dart';

/// Ein Zeitraum mit bekanntem Verbrauch.
class Segment {
  const Segment(this.from, this.to, this.amount);
  final double from, to, amount;
}

/// Ein Zeitraum zwischen zwei Zeitpunkten samt Verbrauch.
class Period {
  const Period({required this.from, required this.to, required this.amount, required this.days, this.estimated = false});
  final DateTime from, to;
  final double amount, days;
  final bool estimated;
  double get perDay => days <= 0 ? 0 : amount / days;
}

enum Light {
  green('Grün'),
  yellow('Gelb'),
  red('Rot'),
  grey('Grau');

  const Light(this.label);
  final String label;
}

class Rating {
  const Rating(this.light, this.reason, {this.percent, this.difference, this.preliminary = false});
  final Light light;
  final String reason;

  /// Veränderung je Tag in Prozent bzw. Menge gegenüber dem Vergleich.
  final double? percent, difference;
  final bool preliminary;
}

/// Ergebnis zu einer Ablesung.
class UsageResult {
  const UsageResult({required this.current, required this.rating, this.compared, this.previous, this.lastYear, this.months = false});

  /// Zeitraum seit der vorigen Ablesung.
  final Period current;

  /// Der mit dem Vorjahr verglichene Zeitraum (kann zwei Monate umfassen).
  final Period? compared, previous, lastYear;
  final bool months;
  final Rating rating;
}

class _Point {
  const _Point(this.time, this.estimated);
  final double time;
  final bool estimated;
}

DateTime _date(double time) => DateTime.fromMillisecondsSinceEpoch(time.floor() * 86400000, isUtc: true);

/// Zählernummer je Ablesung. Ohne Nummer (nachgetragen, importiert) gilt die
/// der Nachbarn, damit daraus kein Zählerwechsel wird.
List<String> effectiveNumbers(List<Reading> list) {
  var last = list.map((r) => r.number).firstWhere((n) => n.isNotEmpty, orElse: () => '');
  return [
    for (final r in list) r.number.isEmpty ? last : (last = r.number),
  ];
}

/// Alle Ablesungen eines Zählers, zeitlich geordnet, mit den daraus bekannten Verbrauchsabschnitten.
class Series {
  Series(this.meter, Iterable<Reading> all, {Map<String, MeterSwap> swaps = const {}, this.settings = const MeterSettings()})
    : readings = [for (final r in all) if (r.meter == meter) r]..sort((a, b) => a.time != b.time ? a.time.compareTo(b.time) : a.id.compareTo(b.id)) {
    final numbers = effectiveNumbers(readings);
    for (var i = 1; i < readings.length; i++) {
      final a = readings[i - 1], b = readings[i];
      // Ohne Zählernummern: ein wartender Wechsel erklärt den gefallenen Stand.
      final waiting = numbers[i - 1] == numbers[i] && b.value < a.value && !b.over
          ? swaps.entries
                .where(
                  (e) =>
                      e.key.startsWith('@') &&
                      !e.value.day!.isBefore(a.day) &&
                      !e.value.day!.isAfter(b.day),
                )
                .firstOrNull
                ?.value
          : null;
      if (numbers[i - 1] == numbers[i] && waiting == null) {
        var amount = b.value - a.value;
        if (b.over) amount += math.pow(10, settings.digits > 0 ? settings.digits : a.value.floor().toString().length).toDouble();
        if (amount >= 0) _add(a.time, b.time, amount);
        continue;
      }
      final swap = waiting ?? swaps[numbers[i]] ?? const MeterSwap();
      final old = swap.end == null ? null : swap.end! - a.value;
      final young = swap.start == null ? null : b.value - swap.start!;
      final at = swap.day == null ? null : usageTime(swap.day!).clamp(a.time, b.time).toDouble();
      if (at != null) {
        if (old != null && old >= 0) _add(a.time, at, old);
        if (young != null && young >= 0) _add(at, b.time, young);
      } else if (old != null && young != null && old >= 0 && young >= 0) {
        _add(a.time, b.time, old + young);
      }
    }
  }

  final UsageMeter meter;
  final MeterSettings settings;
  final List<Reading> readings;
  final segments = <Segment>[];

  void _add(double from, double to, double amount) {
    // Zwei Ablesungen zur selben Zeit: nichts zu rechnen.
    if (to > from || amount == 0) segments.add(Segment(from, to, amount));
  }

  /// Verbrauch zwischen zwei Zeitpunkten; `null`, wenn dazwischen etwas fehlt.
  double? between(double from, double to) {
    if (to <= from) return null;
    var covered = 0.0, amount = 0.0;
    for (final s in segments) {
      final lo = math.max(from, s.from), hi = math.min(to, s.to);
      if (hi <= lo) continue;
      covered += hi - lo;
      amount += s.amount * (hi - lo) / (s.to - s.from);
    }
    return covered >= to - from - 1e-6 ? amount : null;
  }

  Period? period(double from, double to, {bool estimated = false}) {
    final amount = between(from, to);
    if (amount == null) return null;
    return Period(from: _date(from), to: _date(to), amount: amount, days: to - from, estimated: estimated);
  }

  Reading? _on(DateTime day) {
    for (final r in readings.reversed) {
      if (r.day == day) return r;
    }
    return null;
  }

  /// Ablesung am Tag selbst, sonst zwischen benachbarten Ablesungen (höchstens [maxSpan] Tage) umgerechnet.
  _Point? _point(DateTime day, int maxSpan) {
    final exact = _on(day);
    if (exact != null) return _Point(exact.time, false);
    final t = usageTime(day);
    for (final s in segments) {
      if (s.from < t && t < s.to && s.to - s.from <= maxSpan + 0.5) return _Point(t, true);
    }
    return null;
  }

  /// Nächste Ablesung von [early] Tagen davor bis [late] Tagen danach.
  Reading? _near(DateTime day, {int early = 3, int late = 5}) {
    Reading? best;
    var distance = 1000;
    for (final r in readings) {
      final d = r.day.difference(day).inDays;
      if (d >= -early && d <= late && d.abs() <= distance) {
        best = r;
        distance = d.abs();
      }
    }
    return best;
  }

  _Point? _monthClose(int year, int month) {
    final day = usageDay(year, month, lastDayOfMonth(year, month));
    final near = _near(day);
    if (near != null) return _Point(near.time, false);
    return _point(day, 75);
  }

  /// Verbrauch eines Monats (Monatsabschluss zu Monatsabschluss); `null` = Lücke.
  Period? month(int year, int month) {
    final before = usageDay(year, month - 1, 1);
    final a = _monthClose(before.year, before.month), b = _monthClose(year, month);
    if (a == null || b == null) return null;
    return period(a.time, b.time, estimated: a.estimated || b.estimated);
  }

  /// Jahressumme. [complete] ist falsch, wenn Teile des Jahres fehlen.
  ({double amount, bool complete, bool estimated})? year(int year) {
    final a = _monthClose(year - 1, 12), b = _monthClose(year, 12);
    if (a != null && b != null) {
      final all = between(a.time, b.time);
      if (all != null) return (amount: all, complete: true, estimated: a.estimated || b.estimated);
    }
    final from = usageTime(usageDay(year - 1, 12, 31)), to = usageTime(usageDay(year, 12, 31));
    var amount = 0.0, any = false;
    for (final s in segments) {
      final lo = math.max(from, s.from), hi = math.min(to, s.to);
      if (hi <= lo) continue;
      amount += s.amount * (hi - lo) / (s.to - s.from);
      any = true;
    }
    return any ? (amount: amount, complete: false, estimated: true) : null;
  }

  /// Ergebnis zur Ablesung [index] (ohne Angabe: zur letzten); `null`, wenn es keinen Zeitraum gibt.
  UsageResult? result([int? index]) {
    final i = index ?? readings.length - 1;
    if (i < 1 || i >= readings.length) return null;
    final a = readings[i - 1], b = readings[i];
    final current = period(a.time, b.time);
    if (current == null) return null;
    final previous = i >= 2 ? period(readings[i - 2].time, a.time) : null;
    var compared = current;
    Period? lastYear;
    var months = false;
    String? why;

    final from = _point(yearBefore(a.day), 45), to = _point(yearBefore(b.day), 45);
    if (from != null && to != null) {
      lastYear = period(from.time, to.time, estimated: from.estimated || to.estimated);
    }
    if (lastYear == null) {
      final wide = _twoMonths(a, b);
      if (wide != null) {
        (compared, lastYear) = wide;
        months = true;
      }
    }
    if (lastYear == null && current.days >= 330) {
      Reading? start;
      var off = double.infinity;
      for (var j = 0; j < i - 1; j++) {
        final span = a.time - readings[j].time;
        if (span >= 330 && (span - current.days).abs() < off) {
          start = readings[j];
          off = (span - current.days).abs();
        }
      }
      if (start != null) lastYear = period(start.time, a.time);
    }
    if (lastYear == null) why = 'Kein belastbarer Vorjahresvergleich: Zu diesen Tagen fehlen nahe Ablesungen aus dem Vorjahr.';

    final Rating rating;
    if (current.days < 7) {
      rating = const Rating(Light.grey, 'Zeitraum unter 7 Tagen: noch keine Bewertung.');
    } else if (lastYear != null) {
      rating = rate(compared.perDay, lastYear.perDay, against: months ? 'Vorjahr (2 Monate zusammen)' : 'Vorjahr');
    } else if (previous != null && meter != UsageMeter.gas) {
      final r = rate(current.perDay, previous.perDay, against: 'vorigen Zeitraum');
      rating = Rating(r.light, 'Vorläufig: ${r.reason}', percent: r.percent, difference: r.difference, preliminary: true);
    } else {
      rating = Rating(Light.grey, why ?? 'Kein belastbarer Vergleich.');
    }
    return UsageResult(current: current, compared: compared, previous: previous, lastYear: lastYear, months: months, rating: rating);
  }

  /// Fehlt in einem Jahr genau ein Monatsstand, werden beide Monate zusammen verglichen.
  (Period, Period)? _twoMonths(Reading a, Reading b) {
    final from = usageTime(yearBefore(a.day)), to = usageTime(yearBefore(b.day));
    var lo = from, hi = to;
    var widened = false;
    for (final s in segments) {
      if (s.to - s.from <= 45.5 || s.to - s.from > 75.5) continue;
      if (s.from < to && s.to > from) {
        lo = math.min(lo, s.from);
        hi = math.max(hi, s.to);
        widened = true;
      }
    }
    if (!widened || hi - lo > 76) return null;
    DateTime next(DateTime d) => usageDay(d.year + 1, d.month, math.min(d.day, lastDayOfMonth(d.year + 1, d.month)));
    final start = _near(next(_date(lo))), end = _near(next(_date(hi)));
    if (start == null || end == null) return null;
    final then = period(lo, hi), now = period(start.time, end.time);
    return then == null || now == null ? null : (now, then);
  }

  /// Ampel für den Verbrauch je Tag [now] gegenüber [then].
  Rating rate(double now, double then, {required String against}) {
    final diff = now - then;
    final percent = then.abs() < 1e-6 ? null : diff / then * 100;
    final change = percent == null
        ? '${diff >= 0 ? 'mehr' : 'weniger'}: ${usageNumber(diff.abs(), digits: 2)} ${meter.unit} je Tag'
        : '${percent >= 0 ? '+' : '−'}${usageNumber(percent.abs(), digits: 0)} %';
    final base = '$change gegenüber dem $against';
    if (meter == UsageMeter.feed) {
      final low = percent != null && percent < -25 - 1e-9;
      return Rating(low ? Light.yellow : Light.green, low ? 'Weniger eingespeist, $base.' : 'Einspeisung in Ordnung, $base.', percent: percent, difference: diff);
    }
    Rating make(Light l, String text) => Rating(l, text, percent: percent, difference: diff);
    if (diff <= 1e-9) return make(Light.green, 'Gesunken oder gleich, $base.');
    if (percent != null && percent <= settings.yellow + 1e-9) return make(Light.green, 'Kaum verändert, $base.');
    if (diff <= settings.trivialOf(meter) + 1e-9) return make(Light.green, 'Gestiegen, aber kleine Menge, $base.');
    final gas = meter == UsageMeter.gas ? ' Ein kälterer Zeitraum kann die Ursache sein.' : '';
    if (percent != null && percent <= settings.red + 1e-9) return make(Light.yellow, 'Gestiegen, $base.$gas');
    return make(percent == null ? Light.yellow : Light.red, 'Deutlich gestiegen, $base.$gas');
  }

  /// Ampel eines Monats gegenüber demselben Monat im Vorjahr; `null` ohne belastbare Werte.
  Rating? monthRating(int year, int m) {
    final now = month(year, m), then = month(year - 1, m);
    if (now == null || then == null) return null;
    bool long(Period p) =>
        p.estimated && segments.any((s) => s.to - s.from > 45.5 && s.from < usageTime(p.to) && s.to > usageTime(p.from));
    if (long(now) || long(then)) return null;
    return rate(now.perDay, then.perDay, against: 'Vorjahr');
  }

  /// Warum der Stand nicht passt (`null` = passt). [skip] ist die Ablesung, die gerade geändert wird.
  String? check({required DateTime day, int? minute, required double value, required String number, bool over = false, String? skip}) {
    final t = usageTime(day, minute);
    Reading? before, after;
    final numbers = effectiveNumbers(readings);
    for (var i = 0; i < readings.length; i++) {
      final r = readings[i];
      if (r.id == skip || numbers[i] != number) continue;
      if (r.time <= t) {
        before = r;
      } else {
        after ??= r;
      }
    }
    if (before != null && value < before.value && !over) {
      return 'Der Stand ${usageNumber(value)} ist kleiner als ${usageNumber(before.value)} vom ${usageDate(before.day)}. Ein Zähler läuft nicht rückwärts.';
    }
    if (after != null && value > after.value && !after.over) {
      return 'Der Stand ${usageNumber(value)} ist größer als ${usageNumber(after.value)} vom ${usageDate(after.day)}.';
    }
    return null;
  }

  /// Wäre der Verbrauch je Tag mehr als dreimal so hoch wie im Vergleichszeitraum?
  bool suspicious({required DateTime day, int? minute, required double value, required String number}) {
    final t = usageTime(day, minute);
    Reading? before;
    final numbers = effectiveNumbers(readings);
    for (var i = 0; i < readings.length; i++) {
      if (numbers[i] == number && readings[i].time < t) before = readings[i];
    }
    if (before == null || t - before.time < 1) return false;
    final rate = (value - before.value) / (t - before.time);
    final from = _point(yearBefore(before.day), 45), to = _point(yearBefore(dayOf(day)), 45);
    var other = from != null && to != null ? period(from.time, to.time) : null;
    if (other == null) {
      final i = readings.indexOf(before);
      if (i >= 1) other = period(readings[i - 1].time, before.time);
    }
    return other != null && other.perDay > 0 && rate > 3 * other.perDay && rate - other.perDay > settings.trivialOf(meter);
  }
}
