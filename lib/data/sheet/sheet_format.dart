import 'dart:math' as math;

/// Fehlerwert einer Zelle (Anzeige wie in deutschen Tabellenkalkulationen).
class SheetError {
  const SheetError(this.code);
  final String code;

  static const div0 = SheetError('#DIV/0!');
  static const value = SheetError('#WERT!');
  static const ref = SheetError('#BEZUG!');
  static const name = SheetError('#NAME?');
  static const number = SheetError('#ZAHL!');
  static const na = SheetError('#NV');
  static const circular = SheetError('#ZIRKEL!');
  static const formula = SheetError('#FORMEL!');
  static const spill = SheetError('#ÜBERLAUF!');

  static const all = [div0, value, ref, name, number, na, circular, formula, spill];

  @override
  String toString() => code;

  @override
  bool operator ==(Object other) => other is SheetError && other.code == code;

  @override
  int get hashCode => code.hashCode;
}

/// Eine Währung (Euro-Raum, EWR und Großbritannien, dazu die Schweiz).
class Currency {
  const Currency(this.code, this.symbol, this.name);
  final String code, symbol, name;
}

const sheetCurrencies = <Currency>[
  Currency('EUR', '€', 'Euro'),
  Currency('GBP', '£', 'Britisches Pfund'),
  Currency('CHF', 'CHF', 'Schweizer Franken'),
  Currency('DKK', 'kr.', 'Dänische Krone'),
  Currency('SEK', 'kr', 'Schwedische Krone'),
  Currency('NOK', 'kr', 'Norwegische Krone'),
  Currency('ISK', 'kr.', 'Isländische Krone'),
  Currency('PLN', 'zł', 'Polnischer Złoty'),
  Currency('CZK', 'Kč', 'Tschechische Krone'),
  Currency('HUF', 'Ft', 'Ungarischer Forint'),
  Currency('RON', 'lei', 'Rumänischer Leu'),
  Currency('USD', r'$', 'US-Dollar'),
];

Currency currencyOf(String code) => sheetCurrencies.firstWhere(
  (c) => c.code == code,
  orElse: () => sheetCurrencies.first,
);

enum FmtKind { general, number, currency, percent, date }

/// Zahlenformat einer Zelle.
class NumFmt {
  const NumFmt(
    this.kind, {
    this.decimals = 2,
    this.thousands = true,
    this.currency = 'EUR',
  });

  final FmtKind kind;
  final int decimals;
  final bool thousands;
  final String currency;

  static const general = NumFmt(FmtKind.general);

  NumFmt withDecimals(int d) => NumFmt(
    kind,
    decimals: d.clamp(0, 10),
    thousands: thousands,
    currency: currency,
  );

  Map<String, dynamic> toJson() => {
    'k': kind.index,
    'd': decimals,
    if (!thousands) 't': 0,
    if (kind == FmtKind.currency) 'c': currency,
  };

  static NumFmt fromJson(Map<String, dynamic> j) {
    final k = (j['k'] as num?)?.toInt() ?? 0;
    return NumFmt(
      FmtKind.values[k.clamp(0, FmtKind.values.length - 1)],
      decimals: ((j['d'] as num?)?.toInt() ?? 2).clamp(0, 10),
      thousands: j['t'] != 0,
      currency: (j['c'] as String?) ?? 'EUR',
    );
  }

  @override
  bool operator ==(Object other) =>
      other is NumFmt &&
      other.kind == kind &&
      other.decimals == decimals &&
      other.thousands == thousands &&
      other.currency == currency;

  @override
  int get hashCode => Object.hash(kind, decimals, thousands, currency);
}

String _two(int n) => n.toString().padLeft(2, '0');

/// Auf 15 signifikante Stellen gerundet (so rechnet auch Excel bei der Anzeige).
double round15(double v) {
  if (v == 0 || v.isNaN || v.isInfinite) return v;
  return double.parse(v.toStringAsPrecision(15));
}

/// Kaufmännisch runden (0,5 weg von Null) auf [digits] Stellen (auch negativ).
double roundTo(double v, int digits) {
  if (v.isNaN || v.isInfinite) return v;
  final double x;
  if (digits < 0) {
    final f = math.pow(10, -digits).toDouble();
    x = round15(v.abs() / f).roundToDouble() * f;
  } else {
    final f = math.pow(10, digits).toDouble();
    x = round15(v.abs() * f).roundToDouble() / f;
  }
  return v < 0 ? -x : x;
}

String _group(String digits) {
  final b = StringBuffer();
  for (var i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0) b.write('.');
    b.write(digits[i]);
  }
  return b.toString();
}

/// Feste Nachkommastellen, deutsch (Komma), optional mit Tausenderpunkt.
String formatFixed(double v, int decimals, {bool thousands = false}) {
  if (v.isNaN || v.isInfinite) return SheetError.number.code;
  final r = roundTo(v, decimals);
  final s = r.abs().toStringAsFixed(decimals);
  final dot = s.indexOf('.');
  var ip = dot < 0 ? s : s.substring(0, dot);
  final fp = dot < 0 ? '' : s.substring(dot + 1);
  if (thousands) ip = _group(ip);
  final neg = r < 0;
  return '${neg ? '-' : ''}$ip${fp.isEmpty ? '' : ',$fp'}';
}

/// Standardanzeige einer Zahl (bis ca. 10 Stellen, deutsch).
String formatGeneral(double v) {
  if (v.isNaN || v.isInfinite) return SheetError.number.code;
  if (v == 0) return '0';
  final a = v.abs();
  if (a >= 1e11 || a < 1e-5) {
    final s = v.toStringAsExponential(5);
    final m = RegExp(r'^(-?\d(?:\.\d*?)?)0*e([+-])(\d+)$').firstMatch(s);
    if (m == null) return s;
    var mant = m.group(1)!;
    if (mant.endsWith('.')) mant = mant.substring(0, mant.length - 1);
    final exp = m.group(3)!.padLeft(2, '0');
    return '${mant.replaceAll('.', ',')}E${m.group(2)}$exp';
  }
  final r = double.parse(v.toStringAsPrecision(10));
  var s = r.toString();
  if (s.endsWith('.0')) s = s.substring(0, s.length - 2);
  return s.replaceAll('.', ',');
}

final _epoch = DateTime.utc(1899, 12, 30);

DateTime serialToDate(double serial) =>
    _epoch.add(Duration(days: serial.floor()));

double dateToSerial(DateTime d) => DateTime.utc(
  d.year,
  d.month,
  d.day,
).difference(_epoch).inDays.toDouble();

String formatDate(double v) {
  if (v < 0 || v > 2958465) return SheetError.number.code;
  final d = serialToDate(v);
  return '${_two(d.day)}.${_two(d.month)}.${d.year.toString().padLeft(4, '0')}';
}

/// Anzeigetext eines Zellwerts.
String formatValue(Object? v, NumFmt f) {
  if (v == null) return '';
  if (v is SheetError) return v.code;
  if (v is bool) return v ? 'WAHR' : 'FALSCH';
  if (v is String) return v;
  if (v is int) return formatValue(v.toDouble(), f);
  if (v is! double) return '$v';
  switch (f.kind) {
    case FmtKind.general:
      return formatGeneral(v);
    case FmtKind.number:
      return formatFixed(v, f.decimals, thousands: f.thousands);
    case FmtKind.percent:
      return '${formatFixed(v * 100, f.decimals, thousands: f.thousands)}%';
    case FmtKind.currency:
      final c = currencyOf(f.currency);
      return '${formatFixed(v, f.decimals, thousands: f.thousands)} ${c.symbol}';
    case FmtKind.date:
      return formatDate(v);
  }
}

final _numRe = RegExp(
  r'^[+-]?(?:\d+|\d{1,3}(?:\.\d{3})+)(?:,\d+)?(?:[eE][+-]?\d+)?$',
);
final _dotRe = RegExp(r'^[+-]?\d*\.\d+(?:[eE][+-]?\d+)?$');

/// Zahl aus Text (deutsch: `1.234,5`, auch `12.5`), sonst null.
double? parseNumber(String s) {
  // Leerzeichen um das Dezimalkomma (Tastatur-Autokorrektur: „100, 50“) und
  // geschützte Leerzeichen ignorieren.
  final t = s
      .replaceAll('\u00a0', ' ')
      .trim()
      .replaceAllMapped(RegExp(r'(\d)\s*,\s*(\d)'), (m) => '${m[1]},${m[2]}');
  if (t.isEmpty) return null;
  if (_numRe.hasMatch(t)) {
    return double.tryParse(t.replaceAll('.', '').replaceAll(',', '.'));
  }
  if (_dotRe.hasMatch(t)) return double.tryParse(t);
  return null;
}

/// Zahl als Eingabetext (deutsch, ohne Tausenderpunkte; verlustfrei lesbar).
String rawNumber(double v) {
  if (v == v.roundToDouble() && v.abs() < 1e15) return v.toInt().toString();
  return v.toString().replaceAll('.', ',');
}

int _decimalsOf(String s) {
  final i = s.lastIndexOf(',');
  if (i >= 0) return s.length - i - 1;
  final j = s.lastIndexOf('.');
  if (j >= 0 && !_numRe.hasMatch(s.trim())) return s.length - j - 1;
  return 0;
}

/// Liest eine Eingabe (ohne `=`) als Wert; erkennt Prozent, Währung und Datum
/// und liefert dann das passende Anzeigeformat gleich mit.
({Object? value, NumFmt? fmt}) parseLiteral(String raw) {
  final t = raw.trim();
  if (t.isEmpty) return (value: null, fmt: null);
  if (raw.startsWith("'")) return (value: raw.substring(1), fmt: null);
  final u = t.toUpperCase();
  if (u == 'WAHR' || u == 'TRUE') return (value: true, fmt: null);
  if (u == 'FALSCH' || u == 'FALSE') return (value: false, fmt: null);
  final n = parseNumber(t);
  if (n != null) return (value: n, fmt: null);
  if (t.endsWith('%')) {
    final body = t.substring(0, t.length - 1).trim();
    final p = parseNumber(body);
    if (p != null) {
      return (
        value: p / 100,
        fmt: NumFmt(FmtKind.percent, decimals: _decimalsOf(body)),
      );
    }
  }
  for (final c in sheetCurrencies) {
    final tags = [c.code, if (!c.symbol.startsWith('kr')) c.symbol];
    for (final tag in tags) {
      if (t.length > tag.length &&
          t.toUpperCase().endsWith(tag.toUpperCase())) {
        final body = t.substring(0, t.length - tag.length).trim();
        final v = parseNumber(body);
        if (v != null) {
          return (
            value: v,
            fmt: NumFmt(
              FmtKind.currency,
              decimals: math.max(2, _decimalsOf(body)),
              currency: c.code,
            ),
          );
        }
      }
    }
  }
  final dm = RegExp(r'^(\d{1,2})\.(\d{1,2})\.(\d{2}|\d{4})$').firstMatch(t);
  if (dm != null) {
    final d = int.parse(dm.group(1)!);
    final m = int.parse(dm.group(2)!);
    var y = int.parse(dm.group(3)!);
    if (dm.group(3)!.length == 2) y += y < 30 ? 2000 : 1900;
    final dt = DateTime.utc(y, m, d);
    if (dt.year == y && dt.month == m && dt.day == d) {
      return (value: dateToSerial(dt), fmt: const NumFmt(FmtKind.date));
    }
  }
  return (value: raw, fmt: null);
}
