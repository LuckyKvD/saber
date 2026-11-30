import 'package:saber/data/sheet/sheet_format.dart';

/// Logische Fortsetzung einer Reihe („Januar, Februar → März“).
///
/// [seeds] sind die vorgegebenen Eingaben (Rohtext) am Anfang, [count] die Zahl
/// der zu erzeugenden Folgewerte. Formeln werden über [shift] fortgeschrieben
/// (`shift(raw, schritte)`), alles Unbekannte zyklisch wiederholt.
List<String> continueSeries(
  List<String> seeds,
  int count, {
  String Function(String raw, int steps)? shift,
}) {
  if (count <= 0) return const [];
  final n = seeds.length;
  if (n == 0) return List.filled(count, '');
  final cyc = <String>[for (var i = 0; i < count; i++) seeds[i % n]];
  List<String> cyclicCopy() => [
    for (var i = 0; i < count; i++)
      shift != null && seeds[i % n].startsWith('=')
          ? shift(seeds[i % n], n + i - (i % n))
          : seeds[i % n],
  ];
  if (seeds.any((s) => s.startsWith('='))) return cyclicCopy();
  if (seeds.any((s) => s.trim().isEmpty)) return cyc;

  // 1. Namenslisten (Monate, Wochentage, Quartale)
  for (final list in _lists) {
    final idx = <int>[];
    for (final s in seeds) {
      final i = list.indexWhere((e) => e.toLowerCase() == s.trim().toLowerCase());
      if (i < 0) break;
      idx.add(i);
    }
    if (idx.length != n) continue;
    final len = list.length;
    var step = 1;
    if (n >= 2) {
      step = (idx[1] - idx[0]) % len;
      for (var i = 2; i < n; i++) {
        if ((idx[i] - idx[i - 1]) % len != step) return cyc;
      }
      if (step == 0) return cyc;
    }
    final up = seeds.every((s) => s == s.toUpperCase() && s != s.toLowerCase());
    final low = seeds.every((s) => s == s.toLowerCase() && s != s.toUpperCase());
    return [
      for (var i = 1; i <= count; i++)
        () {
          final e = list[(idx.last + step * i) % len];
          return up ? e.toUpperCase() : (low ? e.toLowerCase() : e);
        }(),
    ];
  }

  // 2. Zahlen
  final nums = <double>[];
  for (final s in seeds) {
    final v = parseNumber(s);
    if (v == null) break;
    nums.add(v);
  }
  if (nums.length == n) {
    final step = _step(nums);
    return [for (var i = 1; i <= count; i++) rawNumber(_clean(nums.last + step * i))];
  }

  // 3. Datum (Tage oder ganze Monate)
  final dates = <double>[];
  for (final s in seeds) {
    final p = parseLiteral(s);
    if (p.value is double && p.fmt != null && p.fmt!.kind == FmtKind.date) {
      dates.add(p.value as double);
    } else {
      break;
    }
  }
  if (dates.length == n) {
    final ds = [for (final d in dates) serialToDate(d)];
    var monthStep = 0;
    if (n >= 2) {
      final m = (ds[1].year - ds[0].year) * 12 + ds[1].month - ds[0].month;
      bool isEnd(DateTime d) => d.day == DateTime.utc(d.year, d.month + 1, 0).day;
    final ends = ds.every(isEnd);
    var ok = m != 0 && (ends || ds.every((d) => d.day == ds[0].day));
      for (var i = 2; ok && i < n; i++) {
        if ((ds[i].year - ds[i - 1].year) * 12 + ds[i].month - ds[i - 1].month != m) ok = false;
      }
      if (ok) monthStep = m;
    }
    if (monthStep != 0) {
      final endMode = ds.every((d) => d.day == DateTime.utc(d.year, d.month + 1, 0).day);
      return [
        for (var i = 1; i <= count; i++)
          () {
            final tot = ds.last.year * 12 + ds.last.month - 1 + monthStep * i;
            final y = tot ~/ 12;
            final mo = tot % 12 + 1;
            final dim = DateTime.utc(y, mo + 1, 0).day;
            return formatDate(dateToSerial(DateTime.utc(y, mo, endMode || ds.last.day > dim ? dim : ds.last.day)));
          }(),
      ];
    }
    final step = _step(dates);
    return [for (var i = 1; i <= count; i++) formatDate(dates.last + step.roundToDouble() * i)];
  }

  // 4. Text mit Zahl („Woche 1“, „Nr. 007“, „A-01“)
  final re = RegExp(r'^(\D*?)(\d+)(\D*)$');
  final ms = [for (final s in seeds) re.firstMatch(s)];
  if (ms.every((m) => m != null) &&
      ms.every((m) => m![1] == ms.first![1] && m[3] == ms.first![3]) &&
      (ms.first![1]!.isNotEmpty || ms.first![3]!.isNotEmpty)) {
    final digits = [for (final m in ms) m![2]!];
    final vals = [for (final d in digits) double.parse(d)];
    final step = vals.length == 1 ? 1.0 : _step(vals);
    final width = digits.any((d) => d.length > 1 && d.startsWith('0')) ? digits.last.length : 0;
    return [
      for (var i = 1; i <= count; i++)
        () {
          final v = (vals.last + step * i).round();
          final t = v.abs().toString().padLeft(width, '0');
          return '${ms.first![1]}${v < 0 ? '-' : ''}$t${ms.first![3]}';
        }(),
    ];
  }
  return cyc;
}

double _clean(double v) => double.parse(v.toStringAsPrecision(12));

/// Schrittweite: konstante Differenz, sonst lineare Regression (wie Excel).
double _step(List<double> v) {
  if (v.length < 2) return 1;
  final d = v[1] - v[0];
  var constant = true;
  for (var i = 2; i < v.length; i++) {
    if ((v[i] - v[i - 1] - d).abs() > 1e-9 * (1 + d.abs())) constant = false;
  }
  if (constant) return d;
  final n = v.length;
  final mx = (n - 1) / 2;
  final my = v.reduce((a, b) => a + b) / n;
  var sxy = 0.0, sxx = 0.0;
  for (var i = 0; i < n; i++) {
    sxy += (i - mx) * (v[i] - my);
    sxx += (i - mx) * (i - mx);
  }
  return sxy / sxx;
}

const _lists = <List<String>>[
  [
    'Januar', 'Februar', 'März', 'April', 'Mai', 'Juni', 'Juli', 'August',
    'September', 'Oktober', 'November', 'Dezember',
  ],
  ['Jan', 'Feb', 'Mär', 'Apr', 'Mai', 'Jun', 'Jul', 'Aug', 'Sep', 'Okt', 'Nov', 'Dez'],
  ['Montag', 'Dienstag', 'Mittwoch', 'Donnerstag', 'Freitag', 'Samstag', 'Sonntag'],
  ['Mo', 'Di', 'Mi', 'Do', 'Fr', 'Sa', 'So'],
  ['Q1', 'Q2', 'Q3', 'Q4'],
  ['Quartal 1', 'Quartal 2', 'Quartal 3', 'Quartal 4'],
];
