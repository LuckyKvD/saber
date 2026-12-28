/// Tarife, Kosten, Rechnungsprüfung und Kündigungstermine. Reine Rechnung; gespeichert werden nur die Angaben.
library;

import 'dart:math' as math;

import 'package:saber/data/move/move_repo.dart';
import 'package:saber/data/move/move_state.dart';
import 'package:saber/data/usage/usage_calc.dart';
import 'package:saber/data/usage/usage_contract.dart';
import 'package:saber/data/usage/usage_model.dart';

DateTime? _day(Object? v) => parseDayKey(v);
double? _num(Object? v) => v is num ? v.toDouble() : null;
String? _key(DateTime? d) => d == null ? null : dayKey(d);

/// Ein Wert, gültig ab einem Tag (`null` = von Anfang an), auf Wunsch befristet.
class Change {
  const Change(this.from, this.value, [this.to]);
  final DateTime? from;
  final double value;

  /// Letzter Tag der Gültigkeit; `null` = bis auf Weiteres.
  final DateTime? to;

  List<Object?> toJson() => [_key(from), value, if (to != null) _key(to)];

  static List<Change> list(Object? j) => [
    for (final e in (j is List ? j : const []))
      if (e is List && e.length >= 2 && e[1] is num)
        Change(
          _day(e[0]),
          (e[1] as num).toDouble(),
          e.length > 2 ? _day(e[2]) : null,
        ),
  ];

  /// Der am Zeitpunkt [t] gültige Wert.
  static double? at(List<Change> changes, double t) {
    final best = latest(changes, t);
    return best == null || best.endedAt(t) ? null : best.value;
  }

  bool endedAt(double t) => to != null && t >= usageTime(to!) + 1;

  /// Der zuletzt begonnene Eintrag am Zeitpunkt [t], auch wenn er schon
  /// abgelaufen ist.
  static Change? latest(List<Change> changes, double t) {
    Change? best;
    for (final c in changes) {
      final start = c.from == null ? double.negativeInfinity : usageTime(c.from!);
      if (start > t) continue;
      if (best == null || best.from == null || (c.from != null && c.from!.isAfter(best.from!))) best = c;
    }
    return best;
  }
}

/// Preisbestandteil: je Menge (Preis in € je Einheit) oder je Jahr (€).
class PriceComponent {
  const PriceComponent({required this.name, this.perYear = false, this.values = const [], this.tax = const [], this.share = 100});
  final String name;
  final bool perYear;
  final List<Change> values;

  /// Eigener Steuersatz in Prozent; leer = der des Tarifs.
  final List<Change> tax;

  /// Anteil der Menge in Prozent (z. B. Schmutzwasser mit Abzug).
  final double share;

  Map<String, Object?> toJson() => {
    'n': name,
    if (perYear) 'y': true,
    'v': [for (final c in values) c.toJson()],
    if (tax.isNotEmpty) 't': [for (final c in tax) c.toJson()],
    if (share != 100) 's': share,
  };

  static PriceComponent fromJson(Object? j) {
    final m = j is Map ? j : const {};
    return PriceComponent(name: '${m['n'] ?? ''}', perYear: m['y'] == true, values: Change.list(m['v']), tax: Change.list(m['t']), share: _num(m['s']) ?? 100);
  }
}

/// Ein Zahltermin ([from] gleich [to]) oder die Summe eines Zeitraums.
class Payment {
  const Payment({
    required this.from,
    required this.to,
    required this.amount,
    this.year,
    this.skipped = false,
    this.name = 'Abschlag',
  });
  final DateTime from, to;
  final double amount;

  /// Zählt zur Abrechnung dieses Jahres.
  final int? year;
  final bool skipped;
  final String name;

  Map<String, Object?> toJson() => {
    'f': dayKey(from),
    't': dayKey(to),
    'a': amount,
    'y': ?year,
    if (skipped) 's': true,
    'n': name,
  };

  static List<Payment> list(Object? j) => [
    for (final m in (j is List ? j : const []))
      if (m is Map && _day(m['f']) != null && m['a'] is num)
        Payment(
          from: _day(m['f'])!,
          to: _day(m['t']) ?? _day(m['f'])!,
          amount: (m['a'] as num).toDouble(),
          year: _num(m['y'])?.toInt(),
          skipped: m['s'] == true,
          name: '${m['n'] ?? 'Abschlag'}',
        ),
  ]..sort((a, b) => a.from.compareTo(b.from));
}

class Bonus {
  const Bonus({required this.amount, required this.day, this.onBill = false, this.received = false, this.name = ''});
  final String name;
  final double amount;
  final DateTime day;
  final bool onBill, received;

  Map<String, Object?> toJson() => {'a': amount, 'd': dayKey(day), if (onBill) 'b': true, if (received) 'r': true, if (name.isNotEmpty) 'n': name};

  bool overdue(DateTime today) => !onBill && !received && today.difference(day).inDays > 14;
}

class Contract {
  const Contract({
    this.end,
    this.start,
    this.minMonths,
    this.notice,
    this.noticeUnit = 'm',
    this.renew,
    this.renewUnit = 'm',
    this.fixedLastDay,
    this.priceUntil,
    this.note = '',
    this.cancelled,
    this.confirmed = false,
    this.kept = const [],
  });

  final DateTime? end, start, fixedLastDay, priceUntil, cancelled;
  final int? minMonths, notice, renew;

  /// Frist: `d` Tage, `w` Wochen, `m` Monate. Verlängerung: `d`, `m` oder `u` (unbefristet).
  final String noticeUnit, renewUnit;
  final String note;
  final bool confirmed;

  /// Enddaten, für die „Vertrag behalten“ gewählt wurde.
  final List<String> kept;

  Map<String, Object?> toJson() => {
    'e': _key(end),
    's': _key(start),
    'mm': minMonths,
    'n': notice,
    'nu': noticeUnit,
    'r': renew,
    'ru': renewUnit,
    'fx': _key(fixedLastDay),
    'pu': _key(priceUntil),
    'no': note,
    'k': _key(cancelled),
    if (confirmed) 'kb': true,
    if (kept.isNotEmpty) 'kk': kept,
  }..removeWhere((_, v) => v == null || v == '');

  static Contract fromJson(Object? j) {
    final m = j is Map ? j : const {};
    return Contract(
      end: _day(m['e']),
      start: _day(m['s']),
      minMonths: _num(m['mm'])?.toInt(),
      notice: _num(m['n'])?.toInt(),
      noticeUnit: '${m['nu'] ?? 'm'}',
      renew: _num(m['r'])?.toInt(),
      renewUnit: '${m['ru'] ?? 'm'}',
      fixedLastDay: _day(m['fx']),
      priceUntil: _day(m['pu']),
      note: '${m['no'] ?? ''}',
      cancelled: _day(m['k']),
      confirmed: m['kb'] == true,
      kept: [for (final k in (m['kk'] is List ? m['kk'] as List : const [])) '$k'],
    );
  }

  Contract copyWith({DateTime? cancelled, bool? confirmed, List<String>? kept}) => fromJson({
    ...toJson(),
    if (cancelled != null) 'k': dayKey(cancelled),
    'kb': ?confirmed,
    'kk': ?kept,
  });
}

class Tariff {
  const Tariff({
    required this.id,
    required this.group,
    required this.provider,
    required this.from,
    this.to,
    this.gross = false,
    this.tax = const [Change(null, 19)],
    this.components = const [],
    this.feedPrice = const [],
    this.installments = const [],
    this.dueDay = 1,
    this.unpaid = const [],
    this.boni = const [],
    this.billingDay,
    this.contract = const Contract(),
    this.payments = const [],
    this.carryOn = false,
  });

  /// Einzelne Zahlungen; gibt es welche, ersetzen sie den Abschlagsplan.
  final List<Payment> payments;

  /// Fehlende Preise: mit den letzten bekannten weiterrechnen.
  final bool carryOn;

  bool get hasInstallments => installments.isNotEmpty || payments.isNotEmpty;

  final String id, provider;
  final UsageGroup group;
  final DateTime from;
  final DateTime? to, billingDay;

  /// Die eingetragenen Preise enthalten die Steuer.
  final bool gross;
  final List<Change> tax, feedPrice, installments;
  final List<PriceComponent> components;
  final int dueDay;

  /// Monate (`2030-01`), deren Abschlag nicht gezahlt wurde.
  final List<String> unpaid;
  final List<Bonus> boni;
  final Contract contract;

  bool activeOn(DateTime d) => !d.isBefore(from) && (to == null || !d.isAfter(to!));
  bool get hasPrices => components.any((c) => c.values.isNotEmpty);

  Map<String, Object?> toJson() => {
    'g': group.name,
    'p': provider,
    'f': dayKey(from),
    'to': _key(to),
    if (gross) 'b': true,
    'x': [for (final c in tax) c.toJson()],
    'c': [for (final c in components) c.toJson()],
    'fp': [for (final c in feedPrice) c.toJson()],
    'i': [for (final c in installments) c.toJson()],
    'dd': dueDay,
    'u': unpaid,
    'bo': [for (final b in boni) b.toJson()],
    'bd': _key(billingDay),
    'v': contract.toJson(),
    'z': [for (final p in payments) p.toJson()],
    if (carryOn) 'co': true,
  }..removeWhere((_, v) => v == null || (v is List && v.isEmpty));

  static Tariff? fromJson(String id, Object? j) {
    if (j is! Map) return null;
    final group = UsageGroup.values.where((g) => g.name == j['g']).firstOrNull;
    final from = _day(j['f']);
    if (group == null || from == null) return null;
    return Tariff(
      id: id,
      group: group,
      provider: '${j['p'] ?? ''}',
      from: from,
      to: _day(j['to']),
      gross: j['b'] == true,
      tax: Change.list(j['x']),
      components: [for (final c in (j['c'] is List ? j['c'] as List : const [])) PriceComponent.fromJson(c)],
      feedPrice: Change.list(j['fp']),
      installments: Change.list(j['i']),
      dueDay: _num(j['dd'])?.toInt() ?? 1,
      unpaid: [for (final k in (j['u'] is List ? j['u'] as List : const [])) '$k'],
      boni: [
        for (final b in (j['bo'] is List ? j['bo'] as List : const []))
          if (b is Map && b['a'] is num && _day(b['d']) != null)
            Bonus(amount: (b['a'] as num).toDouble(), day: _day(b['d'])!, onBill: b['b'] == true, received: b['r'] == true, name: '${b['n'] ?? ''}'),
      ],
      billingDay: _day(j['bd']),
      contract: Contract.fromJson(j['v']),
      payments: Payment.list(j['z']),
      carryOn: j['co'] == true,
    );
  }

  Tariff withContract(Contract c) => fromJson(id, {...toJson(), 'v': c.toJson()})!;
}

/// Brennwert und Zustandszahl, gültig ab einem Tag.
class GasFactor {
  const GasFactor(this.from, this.heat, this.state);
  final DateTime from;
  final double heat, state;

  double get kwhPerM3 => heat * state;

  static List<GasFactor> list(Object? j) => [
    for (final e in (j is List ? j : const []))
      if (e is List && e.length == 3 && _day(e[0]) != null && e[1] is num && e[2] is num) GasFactor(_day(e[0])!, (e[1] as num).toDouble(), (e[2] as num).toDouble()),
  ]..sort((a, b) => a.from.compareTo(b.from));

  List<Object?> toJson() => [dayKey(from), heat, state];
}

class Bill {
  const Bill({
    required this.id,
    required this.meter,
    required this.from,
    required this.to,
    required this.startValue,
    required this.endValue,
    this.startEstimated = false,
    this.endEstimated = false,
    this.quantity,
    this.amount,
    this.bonusListed = false,
    this.replaces = '',
  });

  final String id, replaces;
  final UsageMeter meter;
  final DateTime from, to;
  final double startValue, endValue;
  final bool startEstimated, endEstimated, bonusListed;

  /// Abgerechnete Menge in der Zählereinheit; `null` = Ende minus Anfang.
  final double? quantity, amount;

  double get billed => quantity ?? endValue - startValue;

  Map<String, Object?> toJson() => {
    'm': meter.name,
    'f': dayKey(from),
    't': dayKey(to),
    'a': startValue,
    'e': endValue,
    if (startEstimated) 'as': true,
    if (endEstimated) 'es': true,
    'q': ?quantity,
    'eur': ?amount,
    if (bonusListed) 'bo': true,
    if (replaces.isNotEmpty) 'r': replaces,
  };

  static Bill? fromJson(String id, Object? j) {
    if (j is! Map) return null;
    final m = UsageMeter.byName(j['m']), f = _day(j['f']), t = _day(j['t']), a = _num(j['a']), e = _num(j['e']);
    if (m == null || f == null || t == null || a == null || e == null) return null;
    return Bill(id: id, meter: m, from: f, to: t, startValue: a, endValue: e, startEstimated: j['as'] == true, endEstimated: j['es'] == true, quantity: _num(j['q']), amount: _num(j['eur']), bonusListed: j['bo'] == true, replaces: '${j['r'] ?? ''}');
  }
}

extension TariffData on MoveState {
  List<Tariff> get tariffs => [
    for (final e in withPrefix('t/').entries)
      if (Tariff.fromJson(e.key, e.value) case final t?) t,
  ]..sort((a, b) => a.from != b.from ? a.from.compareTo(b.from) : a.id.compareTo(b.id));

  List<Bill> get bills => [
    for (final e in withPrefix('bill/').entries)
      if (Bill.fromJson(e.key, e.value) case final b?) b,
  ]..sort((a, b) => a.from.compareTo(b.from));

  List<GasFactor> get gasFactors => GasFactor.list(value('gasf'));
}

extension TariffWrite on MoveRepo {
  Future<bool> saveTariff(Tariff t) => set('t/${t.id}', t.toJson());
  Future<bool> saveBill(Bill b) => set('bill/${b.id}', b.toJson());
  Future<bool> saveGasFactors(List<GasFactor> list) => set('gasf', [for (final f in list) f.toJson()]);
}

// ------------------------------------------------------------------ Kosten

class Cost {
  const Cost(this.net, this.gross, {this.estimated = false, this.preliminary = false});
  final double net, gross;
  final bool estimated, preliminary;

  Cost operator +(Cost o) => Cost(net + o.net, gross + o.gross, estimated: estimated || o.estimated, preliminary: preliminary || o.preliminary);
  static const zero = Cost(0, 0);
}

/// Kosten eines Tarifs zwischen zwei Zeitpunkten (Grundpreis taggenau, Preiswechsel werden aufgeteilt).
/// `null`, wenn Ablesungen, Preise oder beim Gas Brennwert und Zustandszahl fehlen.
/// [quantity] ersetzt den gemessenen Verbrauch (gleichmäßig verteilt), z. B. für eine Rechnung.
Cost? tariffCost(Tariff t, Series series, double from, double to, {List<GasFactor> gas = const [], double? quantity, bool feed = false, bool estimated = false}) {
  if (to <= from || (feed ? t.feedPrice.isEmpty : !t.hasPrices)) return null;
  final cuts = <double>{from, to};
  void cut(DateTime? d) {
    if (d == null) return;
    final x = usageTime(d);
    if (x > from && x < to) cuts.add(x);
  }

  for (final c in t.components) {
    for (final v in [...c.values, ...c.tax]) {
      cut(v.from);
      final end = v.to;
      if (end != null) cut(usageDay(end.year, end.month, end.day + 1));
    }
  }
  for (final v in [...t.tax, ...t.feedPrice]) {
    cut(v.from);
  }
  for (final f in gas) {
    cut(f.from);
  }
  for (var y = DateTime.fromMillisecondsSinceEpoch(from.floor() * 86400000, isUtc: true).year + 1; usageTime(usageDay(y, 1, 1)) < to; y++) {
    cut(usageDay(y, 1, 1));
  }
  final points = cuts.toList()..sort();

  var net = 0.0, gross = 0.0, preliminary = false;
  for (var i = 1; i < points.length; i++) {
    final a = points[i - 1], b = points[i], mid = (a + b) / 2;
    final q = quantity != null ? quantity * (b - a) / (to - from) : series.between(a, b);
    if (q == null) return null;
    final rate = Change.at(t.tax, mid) ?? 0;
    if (feed) {
      final price = Change.at(t.feedPrice, mid);
      if (price == null) return null;
      // Vergütung als eingetragen: netto und brutto gleich.
      net += q * price;
      gross += q * price;
      continue;
    }
    var billed = q;
    if (t.group == UsageGroup.gas) {
      final factor = gas.where((f) => usageTime(f.from) <= mid).lastOrNull;
      if (factor == null) return null;
      billed = q * factor.kwhPerM3;
      final newest = gas.last.from;
      if (mid > usageTime(newest) + 365) preliminary = true;
    }
    final date = DateTime.fromMillisecondsSinceEpoch(mid.floor() * 86400000, isUtc: true);
    final yearDays = DateTime.utc(date.year + 1).difference(DateTime.utc(date.year)).inDays;
    for (final c in t.components) {
      var price = Change.at(c.values, mid);
      if (price == null) {
        final ended = Change.latest(c.values, mid);
        if (ended == null) continue;
        // Preis abgelaufen: ohne ausdrücklichen Wunsch wird nichts geraten.
        if (!t.carryOn) return null;
        price = ended.value;
        preliminary = true;
      }
      final value = c.perYear ? price * (b - a) / yearDays : price * billed * c.share / 100;
      final own = c.tax.isEmpty ? rate : Change.at(c.tax, mid) ?? rate;
      final factor = 1 + own / 100;
      // Jede Position kaufmännisch auf Cent, wie auf der Rechnung.
      net += _cents(t.gross ? value / factor : value);
      gross += _cents(t.gross ? value : value * factor);
    }
  }
  return Cost(net, gross, estimated: estimated, preliminary: preliminary);
}

double _cents(double v) => (v * 100).roundToDouble() / 100;

/// Ab wann ein Preisbestandteil abgelaufen ist, ohne Nachfolger.
DateTime? priceMissingFrom(Tariff t, DateTime today) {
  DateTime? first;
  for (final c in t.components) {
    final last = Change.latest(c.values, usageTime(today));
    final end = last?.to;
    if (end == null || !end.isBefore(today)) continue;
    final from = usageDay(end.year, end.month, end.day + 1);
    if (t.to != null && from.isAfter(t.to!)) continue;
    if (first == null || from.isBefore(first)) first = from;
  }
  return first;
}

/// Das laufende Abrechnungsjahr eines Tarifs, das [today] enthält.
(DateTime, DateTime) billingYear(Tariff t, DateTime today) {
  var start = t.from;
  final b = t.billingDay;
  if (b != null) {
    var s = usageDay(today.year, b.month, math.min(b.day, lastDayOfMonth(today.year, b.month)));
    if (s.isAfter(today)) s = addMonths(s, -12);
    if (s.isAfter(start)) start = s;
  } else {
    while (!addMonths(start, 12).isAfter(today)) {
      start = addMonths(start, 12);
    }
  }
  var end = addMonths(start, 12);
  if (b != null) {
    final next = usageDay(start.year, b.month, math.min(b.day, lastDayOfMonth(start.year, b.month)));
    end = next.isAfter(start) ? next : addMonths(next, 12);
  }
  if (t.to != null && t.to!.isBefore(end)) end = t.to!.add(const Duration(days: 1));
  return (start, end);
}

/// Abschläge mit Fälligkeit in [start, bis] ohne die als nicht gezahlt markierten.
double installmentsPaid(Tariff t, DateTime start, DateTime until, {DateTime? yearEnd}) {
  var sum = 0.0;
  if (t.payments.isNotEmpty) {
    final last = (yearEnd ?? addMonths(start, 12)).subtract(const Duration(days: 1));
    for (final p in t.payments) {
      final belongs = p.year != null
          ? p.year == last.year
          : !p.from.isBefore(start) && !p.to.isAfter(last);
      // Bis zum Jahresende zählt alles, was zum Jahr gehört.
      final due = !until.isBefore(last) || !p.to.isAfter(until);
      if (belongs && due && !p.skipped) sum += p.amount;
    }
    return sum;
  }
  for (var m = usageDay(start.year, start.month, 1); !m.isAfter(until); m = usageDay(m.year, m.month + 1, 1)) {
    final due = usageDay(m.year, m.month, math.min(math.max(t.dueDay, 1), lastDayOfMonth(m.year, m.month)));
    if (due.isBefore(start) || due.isAfter(until)) continue;
    if (t.unpaid.contains('${m.year}-${m.month.toString().padLeft(2, '0')}')) continue;
    sum += Change.at(t.installments, usageTime(due)) ?? 0;
  }
  return sum;
}

class CostOverview {
  const CostOverview({required this.start, required this.end, this.soFar, this.paid = 0, this.forecast, this.balance});
  final DateTime start, end;
  final Cost? soFar;
  final double paid;

  /// Voraussichtliche Kosten des Abrechnungsjahres; nur, wenn der Rest aus dem Vorjahr belegt ist.
  final Cost? forecast;

  /// Positiv = voraussichtliches Guthaben, negativ = Nachzahlung.
  final double? balance;
}

CostOverview costOverview(Tariff t, Series series, DateTime today, {List<GasFactor> gas = const []}) {
  final (start, end) = billingYear(t, today);
  final from = usageTime(start);
  final last = series.readings.isEmpty ? from : math.min(series.readings.last.time, usageTime(end));
  final soFar = tariffCost(t, series, from, last, gas: gas);
  Cost? forecast;
  if (soFar != null) {
    final rest = usageTime(end) - last;
    if (rest <= 0.5) {
      forecast = soFar;
    } else {
      // Rest wie im selben Zeitraum ein Jahr früher.
      final before = series.between(last - 365, usageTime(end) - 365);
      final next = before == null ? null : tariffCost(t, series, last, usageTime(end), gas: gas, quantity: before, estimated: true);
      if (next != null) forecast = soFar + next;
    }
  }
  final paid = installmentsPaid(t, start, today, yearEnd: end);
  double? balance;
  if (forecast != null && t.hasInstallments) {
    final all = installmentsPaid(t, start, end.subtract(const Duration(days: 1)), yearEnd: end);
    final credit = t.boni.where((b) => b.onBill && !b.day.isBefore(start) && !b.day.isAfter(end)).fold(0.0, (s, b) => s + b.amount);
    balance = all + credit - forecast.gross;
  }
  return CostOverview(start: start, end: end, soFar: soFar, paid: paid, forecast: forecast, balance: balance);
}

// ------------------------------------------------------------------ Stand und Rechnung

/// Zählerstand an einem Tag: abgelesen oder zwischen zwei Ablesungen (höchstens 75 Tage) umgerechnet.
({double value, bool estimated})? standAt(Series series, DateTime day) {
  final exact = series.readings.where((r) => r.day == dayOf(day)).lastOrNull;
  if (exact != null) return (value: exact.value, estimated: false);
  final t = usageTime(day);
  for (var i = 1; i < series.readings.length; i++) {
    final a = series.readings[i - 1], b = series.readings[i];
    if (a.time < t && t < b.time) {
      final swapped =
          a.number.isNotEmpty && b.number.isNotEmpty && a.number != b.number;
      if (swapped || b.over || b.time - a.time > 75.5) return null;
      return (value: a.value + (b.value - a.value) * (t - a.time) / (b.time - a.time), estimated: true);
    }
  }
  return null;
}

class BillCheck {
  const BillCheck({required this.light, this.own, this.difference, this.percent, this.euro, this.kwh, this.notes = const []});
  final Light light;

  /// Eigener Verbrauch und Abweichung (abgerechnet minus eigen) in der Zählereinheit.
  final double? own, difference, percent, euro, kwh;
  final List<String> notes;
}

BillCheck checkBill(Bill bill, Series series, {Tariff? tariff, List<GasFactor> gas = const [], List<Bill> others = const []}) {
  final a = standAt(series, bill.from), b = standAt(series, bill.to);
  final from = usageTime(bill.from), to = usageTime(bill.to);
  final own = a == null || b == null ? null : series.between(a.estimated ? from : series.readings.lastWhere((r) => r.day == bill.from).time, b.estimated ? to : series.readings.lastWhere((r) => r.day == bill.to).time);
  final notes = <String>[
    if (bill.startEstimated) 'Der Anfangsstand der Rechnung ist geschätzt.',
    if (bill.endEstimated) 'Der Endstand der Rechnung ist geschätzt.',
    if ((a?.estimated ?? false) || (b?.estimated ?? false)) 'Dein Stand zum Stichtag ist zwischen zwei Ablesungen umgerechnet.',
  ];
  if (tariff != null && !bill.bonusListed && tariff.boni.any((x) => x.onBill && !x.day.isBefore(bill.from) && !x.day.isAfter(bill.to))) {
    notes.add('Auf dieser Rechnung fehlt ein erwarteter Bonus.');
  }
  if (own == null || own <= 0) return BillCheck(light: Light.grey, own: own, notes: [...notes, 'Deine Ablesungen reichen für diesen Zeitraum nicht.']);
  final difference = bill.billed - own;
  final percent = difference / own * 100;
  final light = percent.abs() <= 2.0001 ? Light.green : (percent.abs() <= 5.0001 ? Light.yellow : Light.red);
  double? euro, kwh;
  if (tariff != null) {
    final mine = tariffCost(tariff, series, from, to, gas: gas, quantity: own);
    final theirs = tariffCost(tariff, series, from, to, gas: gas, quantity: bill.billed);
    if (mine != null && theirs != null) euro = theirs.gross - mine.gross;
    if (tariff.group == UsageGroup.gas) {
      final factor = gas.where((f) => !f.from.isAfter(bill.to)).lastOrNull;
      if (factor != null) kwh = difference * factor.kwhPerM3;
    }
  }
  final startOff = bill.startValue - a!.value, endOff = bill.endValue - b!.value;
  final tolerance = own * 0.02;
  if (startOff.abs() > tolerance && endOff.abs() <= tolerance && others.any((o) => o.id != bill.id && o.meter == bill.meter && (o.endValue - bill.startValue).abs() < 0.001)) {
    notes.add('Die Abweichung liegt am Anfangsstand, der an die vorige Rechnung anschließt: Verbrauch ist zwischen zwei Abrechnungen verschoben, nicht doppelt berechnet.');
  }
  if (bill.endEstimated && endOff.abs() > 0.001) {
    notes.add('Die nächste Rechnung müsste ${usageNumber(endOff.abs(), digits: 0)} ${bill.meter.unit} ${endOff > 0 ? 'zu deinen Gunsten' : 'zu deinen Lasten'} ausgleichen. Lies zum nächsten Stichtag unbedingt ab.');
  }
  return BillCheck(light: light, own: own, difference: difference, percent: percent, euro: euro, kwh: kwh, notes: notes);
}
