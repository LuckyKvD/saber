import 'dart:math' as math;

import 'package:saber/data/sheet/sheet_format.dart';

/// Rechenkern für Abschreibung, Anleihen und Kapitalflüsse der Tabellenformeln.
///
/// Alle Daten sind Tabellen-Seriennummern. Bei ungültigen Eingaben liefern die
/// Funktionen `double.nan`; die Formelauswertung macht daraus `#ZAHL!`.
/// Die Ergebnisse wurden gegen die Beispielwerte der Excel-Hilfe geprüft
/// (siehe test/sheet_finance_test.dart).

const double _nan = double.nan;

/// Name -> (kleinste Argumentzahl, größte Argumentzahl, Index eines Wahrheitswerts oder -1).
const Map<String, (int, int, int)> sheetFinSpec = {
  'COUPDAYBS': (3, 4, -1),
  'COUPDAYS': (3, 4, -1),
  'COUPDAYSNC': (3, 4, -1),
  'COUPNCD': (3, 4, -1),
  'COUPPCD': (3, 4, -1),
  'COUPNUM': (3, 4, -1),
  'PRICE': (6, 7, -1),
  'YIELD': (6, 7, -1),
  'DURATION': (5, 6, -1),
  'MDURATION': (5, 6, -1),
  'PRICEDISC': (4, 5, -1),
  'DISC': (4, 5, -1),
  'YIELDDISC': (4, 5, -1),
  'RECEIVED': (4, 5, -1),
  'INTRATE': (4, 5, -1),
  'PRICEMAT': (5, 6, -1),
  'YIELDMAT': (5, 6, -1),
  'ACCRINTM': (4, 5, -1),
  'ACCRINT': (6, 8, 7),
  'TBILLEQ': (3, 3, -1),
  'TBILLPRICE': (3, 3, -1),
  'TBILLYIELD': (3, 3, -1),
  'AMORLINC': (6, 7, -1),
  'AMORDEGRC': (6, 7, -1),
  'DB': (4, 5, -1),
  'DDB': (4, 5, -1),
  'VDB': (5, 7, 6),
  'ODDFPRICE': (8, 9, -1),
  'ODDFYIELD': (8, 9, -1),
  'ODDLPRICE': (7, 8, -1),
  'ODDLYIELD': (7, 8, -1),
  'DOLLARDE': (2, 2, -1),
  'DOLLARFR': (2, 2, -1),
};

int _lastDay(int y, int m) => DateTime.utc(y, m + 1, 0).day;

/// [d] um [k] Monate verschoben; [eom] hält den Monatsletzten.
DateTime _addM(DateTime d, int k, bool eom) {
  final t = d.year * 12 + (d.month - 1) + k;
  final y = (t / 12).floor();
  final m = t - y * 12 + 1;
  final ld = _lastDay(y, m);
  return DateTime.utc(y, m, eom ? ld : math.min(d.day, ld));
}

bool _isLeap(int y) => (y % 4 == 0 && y % 100 != 0) || y % 400 == 0;

int _days(DateTime a, DateTime b) => b.difference(a).inDays;

int _days360(DateTime a, DateTime b, bool euro) {
  var d1 = a.day, d2 = b.day;
  if (euro) {
    d1 = math.min(d1, 30);
    d2 = math.min(d2, 30);
  } else {
    final aFeb = a.month == 2 && a.day == _lastDay(a.year, 2);
    if (aFeb) {
      if (b.month == 2 && b.day == _lastDay(b.year, 2)) d2 = 30;
      d1 = 30;
    }
    if (d2 == 31 && d1 >= 30) d2 = 30;
    if (d1 == 31) d1 = 30;
  }
  return (b.year - a.year) * 360 + (b.month - a.month) * 30 + (d2 - d1);
}

/// Tage zwischen zwei Daten nach Zinsberechnungsmethode (0 = 30/360 US, 4 = 30/360 europäisch, sonst tatsächlich).
int _count(DateTime a, DateTime b, int basis) => basis == 0 ? _days360(a, b, false) : (basis == 4 ? _days360(a, b, true) : _days(a, b));

double _yearFrac(DateTime a, DateTime b, int basis) {
  if (a.isAfter(b)) {
    final t = a;
    a = b;
    b = t;
  }
  final n = _days(a, b);
  switch (basis) {
    case 0:
      return _days360(a, b, false) / 360;
    case 4:
      return _days360(a, b, true) / 360;
    case 2:
      return n / 360;
    case 3:
      return n / 365;
    default:
      double den;
      if (a.year == b.year) {
        den = _isLeap(a.year) ? 366 : 365;
      } else if (b.year == a.year + 1 && (b.month < a.month || (b.month == a.month && b.day <= a.day))) {
        final f1 = _isLeap(a.year) && !a.isAfter(DateTime.utc(a.year, 2, 29));
        final f2 = _isLeap(b.year) && !b.isBefore(DateTime.utc(b.year, 2, 29));
        den = f1 || f2 ? 366 : 365;
      } else {
        var sum = 0;
        for (var y = a.year; y <= b.year; y++) {
          sum += _isLeap(y) ? 366 : 365;
        }
        den = sum / (b.year - a.year + 1);
      }
      return n / den;
  }
}

DateTime _d(double serial) => serialToDate(serial.floorToDouble());

class _Coupon {
  _Coupon(this.s, this.m, this.f, this.basis) {
    final step = 12 ~/ f;
    final eom = m.day == _lastDay(m.year, m.month);
    var k = 0;
    while (k < 10000 && _addM(m, -k * step, eom).isAfter(s)) {
      k++;
    }
    pcd = _addM(m, -k * step, eom);
    ncd = k > 0 ? _addM(m, -(k - 1) * step, eom) : m;
    cnt = ((m.year - ncd.year) * 12 + (m.month - ncd.month)) ~/ step + 1;
  }

  final DateTime s, m;
  final int f, basis;
  late final DateTime pcd, ncd;
  late final int cnt;

  double get daysBs => (basis == 2 || basis == 3 ? _days(pcd, s) : _count(pcd, s, basis)).toDouble();
  double get days => basis == 1 ? _days(pcd, ncd).toDouble() : (basis == 3 ? 365.0 / f : 360.0 / f);
  double get daysNc => (basis == 0 || basis == 4) ? days - daysBs : _days(s, ncd).toDouble();
}

/// Kurs je 100 Nennwert bei Rendite [yld].
double _price(_Coupon c, double rate, double yld, double red) {
  final f = c.f.toDouble();
  final a = c.daysBs, e = c.days, dsc = c.daysNc;
  final cp = 100 * rate / f;
  if (c.cnt == 1) return (red + cp) / (1 + dsc / e * yld / f) - a / e * cp;
  var p = red / math.pow(1 + yld / f, c.cnt - 1 + dsc / e);
  for (var k = 1; k <= c.cnt; k++) {
    p += cp / math.pow(1 + yld / f, k - 1 + dsc / e);
  }
  return p - cp * a / e;
}

double _duration(_Coupon c, double rate, double yld) {
  final f = c.f.toDouble();
  final e = c.days, dsc = c.daysNc;
  final cp = 100 * rate / f;
  var sumT = 0.0, den = 0.0;
  for (var k = 1; k <= c.cnt; k++) {
    final t = k - 1 + dsc / e;
    final cf = cp + (k == c.cnt ? 100 : 0);
    final pv = cf / math.pow(1 + yld / f, t);
    sumT += t * pv;
    den += pv;
  }
  return sumT / den / f;
}

double _yield(_Coupon c, double rate, double pr, double red) {
  final f = c.f.toDouble();
  if (c.cnt == 1) {
    final cp = rate / f;
    final a = c.daysBs, e = c.days, dsc = c.daysNc;
    return ((red / 100 + cp) - (pr / 100 + a / e * cp)) / (pr / 100 + a / e * cp) * f * e / dsc;
  }
  double g(double y) => _price(c, rate, y, red) - pr;
  var lo = -0.99 * f + 1e-9, hi = 10.0;
  if (g(lo) < 0 || g(hi) > 0) return _nan;
  for (var i = 0; i < 200; i++) {
    final mid = (lo + hi) / 2;
    if (g(mid) > 0) {
      lo = mid;
    } else {
      hi = mid;
    }
  }
  return (lo + hi) / 2;
}


// ------------------------------------------------ Kurse mit unregelmäßiger Periode

/// Nennlänge einer (Quasi-)Zinsperiode nach Zinsberechnungsmethode.
double _normLen(DateTime a, DateTime b, int f, int basis) =>
    basis == 1 ? _days(a, b).toDouble() : (basis == 3 ? 365.0 / f : 360.0 / f);

DateTime _minD(DateTime a, DateTime b) => a.isBefore(b) ? a : b;
DateTime _maxD(DateTime a, DateTime b) => a.isAfter(b) ? a : b;

/// Kurs bei kurzer oder langer erster Periode (ODDFPRICE). Quasi-Kupons laufen vom
/// ersten Kupon rückwärts bis zur Emission.
double _oddfPrice(DateTime s, DateTime m, DateTime iss, DateTime fc, double rate, double yld, double red, int f, int basis) {
  final step = 12 ~/ f;
  final eomF = fc.day == _lastDay(fc.year, fc.month);
  final q = <DateTime>[fc];
  while (q.last.isAfter(iss) && q.length < 5000) {
    q.add(_addM(fc, -q.length * step, eomF));
  }
  var sumDc = 0.0, sumA = 0.0, t0 = 0.0;
  for (var j = 1; j < q.length; j++) {
    final st = q[j], en = q[j - 1];
    final nl = _normLen(st, en, f, basis);
    final lo = _maxD(st, iss);
    sumDc += _count(lo, en, basis) / nl;
    if (s.isAfter(lo)) sumA += _count(lo, _minD(s, en), basis) / nl;
    if (s.isBefore(en)) t0 += _count(_maxD(s, st), en, basis) / nl;
  }
  final months = (m.year - fc.year) * 12 + (m.month - fc.month);
  final n = (months / step).ceil() + 1;
  final cp = 100 * rate / f;
  final g = 1 + yld / f;
  var p = red / math.pow(g, n - 1 + t0) + cp * sumDc / math.pow(g, t0);
  for (var k = 2; k <= n; k++) {
    p += cp / math.pow(g, k - 1 + t0);
  }
  return p - cp * sumA;
}

double _oddfYield(DateTime s, DateTime m, DateTime iss, DateTime fc, double rate, double pr, double red, int f, int basis) {
  double g(double y) => _oddfPrice(s, m, iss, fc, rate, y, red, f, basis) - pr;
  var lo = -0.99 * f + 1e-9, hi = 10.0;
  if (g(lo) < 0 || g(hi) > 0) return _nan;
  for (var i = 0; i < 200; i++) {
    final mid = (lo + hi) / 2;
    if (g(mid) > 0) {
      lo = mid;
    } else {
      hi = mid;
    }
  }
  return (lo + hi) / 2;
}

/// Summen über die Quasi-Perioden der letzten (unregelmäßigen) Periode: (DCI/NL, A/NL, DSM/NL).
(double, double, double) _oddlParts(DateTime s, DateTime m, DateTime last, int f, int basis) {
  final step = 12 ~/ f;
  final eom = last.day == _lastDay(last.year, last.month);
  final q = <DateTime>[last];
  while (q.last.isBefore(m) && q.length < 5000) {
    q.add(_addM(last, q.length * step, eom));
  }
  var dc = 0.0, a = 0.0, dsm = 0.0;
  for (var j = 1; j < q.length; j++) {
    final st = q[j - 1], en = q[j];
    final nl = _normLen(st, en, f, basis);
    dc += _count(st, _minD(m, en), basis) / nl;
    if (s.isAfter(st)) a += _count(st, _minD(s, en), basis) / nl;
    final from = _maxD(s, st), to = _minD(m, en);
    if (to.isAfter(from)) dsm += _count(from, to, basis) / nl;
  }
  return (dc, a, dsm);
}

double _oddlPrice(DateTime s, DateTime m, DateTime last, double rate, double yld, double red, int f, int basis) {
  final (dc, a, dsm) = _oddlParts(s, m, last, f, basis);
  final cp = 100 * rate / f;
  return (red + cp * dc) / (1 + dsm * yld / f) - cp * a;
}

double _oddlYield(DateTime s, DateTime m, DateTime last, double rate, double pr, double red, int f, int basis) {
  final (dc, a, dsm) = _oddlParts(s, m, last, f, basis);
  final cp = 100 * rate / f;
  return ((red + cp * dc) - (pr + cp * a)) / (pr + cp * a) * f / dsm;
}

/// Berechnet die Funktion [name] mit den Argumenten [a] (fehlende = null).
double sheetFin(String name, List<double?> a) {
  double v(int i) => a[i]!;
  double? o(int i) => i < a.length ? a[i] : null;
  int basisAt(int i) => (o(i) ?? 0).truncate();
  bool badBasis(int b) => b < 0 || b > 4;

  switch (name) {
    case 'COUPDAYBS' || 'COUPDAYS' || 'COUPDAYSNC' || 'COUPNCD' || 'COUPPCD' || 'COUPNUM':
      final f = v(2).truncate(), b = basisAt(3);
      if (badBasis(b) || (f != 1 && f != 2 && f != 4) || v(0).floor() >= v(1).floor()) return _nan;
      final c = _Coupon(_d(v(0)), _d(v(1)), f, b);
      return switch (name) {
        'COUPDAYBS' => c.daysBs,
        'COUPDAYS' => c.days,
        'COUPDAYSNC' => c.daysNc,
        'COUPNCD' => dateToSerial(c.ncd),
        'COUPPCD' => dateToSerial(c.pcd),
        _ => c.cnt.toDouble(),
      };
    case 'PRICE' || 'YIELD':
      final f = v(5).truncate(), b = basisAt(6);
      final rate = v(2), x = v(3), red = v(4);
      if (badBasis(b) || (f != 1 && f != 2 && f != 4) || v(0).floor() >= v(1).floor()) return _nan;
      if (rate < 0 || red <= 0 || x < 0 || (name == 'YIELD' && x <= 0)) return _nan;
      final c = _Coupon(_d(v(0)), _d(v(1)), f, b);
      return name == 'PRICE' ? _price(c, rate, x, red) : _yield(c, rate, x, red);
    case 'DURATION' || 'MDURATION':
      final f = v(4).truncate(), b = basisAt(5);
      final rate = v(2), y = v(3);
      if (badBasis(b) || (f != 1 && f != 2 && f != 4) || v(0).floor() >= v(1).floor() || rate < 0 || y < 0) return _nan;
      final d = _duration(_Coupon(_d(v(0)), _d(v(1)), f, b), rate, y);
      return name == 'DURATION' ? d : d / (1 + y / f);
    case 'ODDFPRICE' || 'ODDFYIELD':
      final f = v(7).truncate(), b = basisAt(8);
      final se = _d(v(0)), ma = _d(v(1)), is_ = _d(v(2)), fc = _d(v(3));
      final isP = name == 'ODDFPRICE';
      if (badBasis(b) || (f != 1 && f != 2 && f != 4)) return _nan;
      if (!(ma.isAfter(fc) && fc.isAfter(se) && se.isAfter(is_))) return _nan;
      if (v(4) < 0 || v(6) <= 0 || (isP ? v(5) < 0 : v(5) <= 0)) return _nan;
      return isP
          ? _oddfPrice(se, ma, is_, fc, v(4), v(5), v(6), f, b)
          : _oddfYield(se, ma, is_, fc, v(4), v(5), v(6), f, b);
    case 'ODDLPRICE' || 'ODDLYIELD':
      final f = v(6).truncate(), b = basisAt(7);
      final se = _d(v(0)), ma = _d(v(1)), la = _d(v(2));
      final isP = name == 'ODDLPRICE';
      if (badBasis(b) || (f != 1 && f != 2 && f != 4)) return _nan;
      if (!(ma.isAfter(se) && se.isAfter(la))) return _nan;
      if (v(3) < 0 || v(5) <= 0 || (isP ? v(4) < 0 : v(4) <= 0)) return _nan;
      return isP
          ? _oddlPrice(se, ma, la, v(3), v(4), v(5), f, b)
          : _oddlYield(se, ma, la, v(3), v(4), v(5), f, b);
    case 'PRICEDISC' || 'DISC' || 'YIELDDISC' || 'RECEIVED' || 'INTRATE':
      final b = basisAt(4);
      if (badBasis(b) || v(0).floor() >= v(1).floor() || v(2) <= 0 || v(3) <= 0) return _nan;
      final yf = _yearFrac(_d(v(0)), _d(v(1)), b);
      switch (name) {
        case 'PRICEDISC':
          return v(3) - v(2) * v(3) * yf;
        case 'DISC':
          return (v(3) - v(2)) / v(3) / yf;
        case 'YIELDDISC':
          return (v(3) / v(2) - 1) / yf;
        case 'RECEIVED':
          return v(2) / (1 - v(3) * yf);
        default:
          return (v(3) - v(2)) / v(2) / yf;
      }
    case 'PRICEMAT' || 'YIELDMAT':
      final b = basisAt(5);
      final s = _d(v(0)), m = _d(v(1)), i = _d(v(2));
      if (badBasis(b) || !s.isBefore(m) || i.isAfter(s) || v(3) < 0 || v(4) <= 0) return _nan;
      final dim = _yearFrac(i, m, b), acc = _yearFrac(i, s, b), dsm = _yearFrac(s, m, b);
      if (name == 'PRICEMAT') return (100 + dim * v(3) * 100) / (1 + dsm * v(4)) - acc * v(3) * 100;
      final q = v(4) / 100 + acc * v(3);
      return ((1 + dim * v(3)) - q) / q / dsm;
    case 'ACCRINTM':
      final b = basisAt(4);
      if (badBasis(b) || v(0).floor() >= v(1).floor() || v(2) <= 0 || v(3) <= 0) return _nan;
      return v(3) * v(2) * _yearFrac(_d(v(0)), _d(v(1)), b);
    case 'ACCRINT':
      final f = v(5).truncate(), b = basisAt(6);
      final calc = o(7) == null || o(7) != 0;
      final issue = _d(v(0)), first = _d(v(1)), s = _d(v(2));
      if (badBasis(b) || (f != 1 && f != 2 && f != 4) || v(3) <= 0 || v(4) <= 0 || !issue.isBefore(s)) return _nan;
      final step = 12 ~/ f;
      final eom = first.day == _lastDay(first.year, first.month);
      final start = calc ? issue : first;
      var k = 0;
      while (k < 10000 && _addM(first, -k * step, eom).isAfter(start)) {
        k++;
      }
      var j = -k;
      var cur = _addM(first, j * step, eom);
      var total = 0.0;
      var guard = 0;
      while (cur.isBefore(s) && guard++ < 20000) {
        final nxt = _addM(first, (j + 1) * step, eom);
        final aStart = start.isAfter(cur) ? start : cur;
        final aEnd = s.isBefore(nxt) ? s : nxt;
        if (aEnd.isAfter(aStart)) {
          double nl, days;
          if (b == 1) {
            nl = _days(cur, nxt).toDouble();
            days = _days(aStart, aEnd).toDouble();
          } else if (b == 3) {
            nl = 365.0 / f;
            days = _days(aStart, aEnd).toDouble();
          } else if (b == 2) {
            nl = 360.0 / f;
            days = _days(aStart, aEnd).toDouble();
          } else {
            nl = 360.0 / f;
            days = _count(aStart, aEnd, b).toDouble();
          }
          total += days / nl;
        }
        cur = nxt;
        j++;
      }
      return v(4) * v(3) / f * total;
    case 'TBILLEQ' || 'TBILLPRICE' || 'TBILLYIELD':
      final s = _d(v(0)), m = _d(v(1));
      final dsm = _days(s, m);
      if (!s.isBefore(m) || dsm > 365 || v(2) <= 0) return _nan;
      if (name == 'TBILLPRICE') return 100 * (1 - v(2) * dsm / 360);
      if (name == 'TBILLYIELD') return (100 - v(2)) / v(2) * 360 / dsm;
      if (v(2) * dsm / 360 >= 1) return _nan;
      if (dsm <= 182) return 365 * v(2) / (360 - v(2) * dsm);
      final p = 100 * (1 - v(2) * dsm / 360);
      final qa = dsm / 730 - 0.25, qb = dsm / 365, qc = (p - 100) / p;
      return (-qb + math.sqrt(qb * qb - 4 * qa * qc)) / (2 * qa);
    case 'AMORLINC' || 'AMORDEGRC':
      final b = basisAt(6);
      var cost = v(0);
      final salv = v(3), rate = v(5);
      final per = v(4).truncate();
      if (badBasis(b) || cost <= 0 || salv < 0 || salv > cost || rate <= 0 || per < 0 || v(1).floor() > v(2).floor()) return _nan;
      final pur = _d(v(1)), first = _d(v(2));
      if (name == 'AMORLINC') {
        final one = cost * rate;
        final f0 = _yearFrac(pur, first, b) * rate * cost;
        final n = ((cost - salv - f0) / one).truncate();
        if (per == 0) return f0;
        if (per <= n) return one;
        if (per == n + 1) return cost - salv - one * n - f0;
        return 0;
      }
      final life = 1 / rate;
      final co = life < 3 ? 1.0 : (life < 5 ? 1.5 : (life <= 6 ? 2.0 : 2.5));
      final r = rate * co;
      var dep = (_yearFrac(pur, first, b) * r * cost).roundToDouble();
      cost -= dep;
      var rest = cost - salv;
      if (per == 0) return dep;
      for (var n = 0; n < per; n++) {
        dep = (r * cost).roundToDouble();
        rest -= dep;
        if (rest < 0) return per - n <= 1 ? (cost * 0.5).roundToDouble() : 0;
        cost -= dep;
      }
      return dep;
    case 'DB':
      final cost = v(0), salv = v(1), life = v(2);
      final per = v(3).truncate();
      final month = (o(4) ?? 12).truncate();
      if (cost <= 0 || salv < 0 || life <= 0 || per < 1 || month < 1 || month > 12) return _nan;
      if (per > life.ceil() + (month < 12 ? 1 : 0)) return _nan;
      final rate = (1 - math.pow(salv / cost, 1 / life)).toDouble();
      final r = (rate * 1000).roundToDouble() / 1000;
      var total = 0.0, d = 0.0;
      for (var p = 1; p <= per; p++) {
        if (p == 1) {
          d = cost * r * month / 12;
        } else if (p == life.floor() + 1) {
          d = (cost - total) * r * (12 - month) / 12;
        } else {
          d = (cost - total) * r;
        }
        total += d;
      }
      return d;
    case 'DDB':
      final cost = v(0), salv = v(1), life = v(2);
      final per = v(3).truncate();
      final factor = o(4) ?? 2;
      if (cost < 0 || salv < 0 || life <= 0 || per < 1 || per > life || factor <= 0) return _nan;
      var total = 0.0, d = 0.0;
      for (var p = 1; p <= per; p++) {
        d = math.min((cost - total) * factor / life, cost - salv - total);
        if (d < 0) d = 0;
        total += d;
      }
      return d;
    case 'VDB':
      final cost = v(0), salv = v(1), life = v(2), start = v(3), end = v(4);
      final factor = o(5) ?? 2;
      final noSwitch = (o(6) ?? 0) != 0;
      if (cost < 0 || salv < 0 || life <= 0 || start < 0 || end < start || end > life || factor <= 0) return _nan;
      var book = cost, total = 0.0;
      for (var i = 0; i < end.ceil(); i++) {
        final ddb = book * factor / life;
        final sl = life - i > 0 ? (book - salv) / (life - i) : 0.0;
        var dep = noSwitch ? ddb : math.max(ddb, sl);
        dep = math.min(dep, math.max(book - salv, 0.0));
        final w = math.max(0.0, math.min(i + 1.0, end) - math.max(i.toDouble(), start));
        total += dep * w;
        book -= dep;
      }
      return total;
    case 'DOLLARDE' || 'DOLLARFR':
      final x = v(0);
      final fr = v(1).truncate();
      if (fr < 0) return _nan;
      if (fr == 0) return _nan;
      final k = math.pow(10, (math.log(fr) / math.ln10).ceil()).toDouble();
      final i = x.truncateToDouble();
      final frac = x - i;
      return name == 'DOLLARDE' ? i + frac * k / fr : i + frac * fr / k;
  }
  return _nan;
}

/// Modifizierter interner Zinsfuß.
double sheetMirr(List<double> v, double finance, double reinvest) {
  final n = v.length;
  if (n < 2) return _nan;
  var pos = 0.0, neg = 0.0;
  var hasPos = false, hasNeg = false;
  for (var i = 0; i < n; i++) {
    if (v[i] > 0) {
      pos += v[i] / math.pow(1 + reinvest, i + 1);
      hasPos = true;
    } else if (v[i] < 0) {
      neg += v[i] / math.pow(1 + finance, i + 1);
      hasNeg = true;
    }
  }
  if (!hasPos || !hasNeg) return _nan;
  return math.pow(-pos * math.pow(1 + reinvest, n) / (neg * (1 + finance)), 1 / (n - 1)).toDouble() - 1;
}

/// Nettobarwert für unregelmäßige Zeitpunkte (Tage/365).
double sheetXnpv(double rate, List<double> v, List<double> d) {
  if (v.length != d.length || v.isEmpty || rate <= -1) return _nan;
  final d0 = d.first.floorToDouble();
  var s = 0.0;
  for (var i = 0; i < v.length; i++) {
    final t = d[i].floorToDouble() - d0;
    if (t < 0) return _nan;
    s += v[i] / math.pow(1 + rate, t / 365);
  }
  return s;
}

/// Interner Zinsfuß für unregelmäßige Zeitpunkte.
double sheetXirr(List<double> v, List<double> d) {
  if (v.length != d.length || v.length < 2) return _nan;
  if (!v.any((e) => e > 0) || !v.any((e) => e < 0)) return _nan;
  var lo = -0.999999, hi = 1e6;
  final flo = sheetXnpv(lo, v, d), fhi = sheetXnpv(hi, v, d);
  if (flo.isNaN || fhi.isNaN || flo * fhi > 0) return _nan;
  for (var i = 0; i < 300; i++) {
    final mid = (lo + hi) / 2;
    if (sheetXnpv(mid, v, d) > 0) {
      lo = mid;
    } else {
      hi = mid;
    }
  }
  return (lo + hi) / 2;
}
