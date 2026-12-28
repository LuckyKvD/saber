/// Kündigungstermine für Gas und Strom. Es wird nichts geraten: ohne Ende und Frist gibt es keinen Termin.
library;

import 'dart:math' as math;

import 'package:saber/data/usage/usage_model.dart';
import 'package:saber/data/usage/usage_tariff.dart';

/// Monate addieren; der letzte Tag eines Monats bleibt der letzte Tag, sonst wird gekappt.
DateTime addMonths(DateTime d, int months) {
  final first = usageDay(d.year, d.month + months, 1);
  final last = lastDayOfMonth(first.year, first.month);
  final end = d.day == lastDayOfMonth(d.year, d.month);
  return usageDay(first.year, first.month, end ? last : math.min(d.day, last));
}

/// Der Tag [value] Einheiten vor [end].
DateTime noticeBefore(DateTime end, int value, String unit) => switch (unit) {
  'd' => usageDay(end.year, end.month, end.day - value),
  'w' => usageDay(end.year, end.month, end.day - value * 7),
  _ => addMonths(end, -value),
};

DateTime noticeAfter(DateTime from, int value, String unit) => switch (unit) {
  'd' => usageDay(from.year, from.month, from.day + value),
  'w' => usageDay(from.year, from.month, from.day + value * 7),
  _ => addMonths(from, value),
};

/// Eingetragenes Ende hat Vorrang, sonst Beginn plus Mindestlaufzeit minus ein Tag.
({DateTime? end, bool computed}) contractEnd(Contract c) {
  if (c.end != null) return (end: c.end, computed: false);
  final s = c.start, m = c.minMonths;
  if (s == null || m == null || m <= 0) return (end: null, computed: false);
  final first = usageDay(s.year, s.month + m, 1);
  final same = usageDay(first.year, first.month, math.min(s.day, lastDayOfMonth(first.year, first.month)));
  return (end: usageDay(same.year, same.month, same.day - 1), computed: true);
}

enum ContractState { open, anytime, cancelled, missing }

class ContractStatus {
  const ContractStatus(this.state, {this.end, this.lastDay, this.earliest, this.computed = false, this.rolled = false});
  final ContractState state;
  final DateTime? end, lastDay;

  /// Bei „jederzeit kündbar“: frühestes Ende bei Kündigung heute.
  final DateTime? earliest;

  /// Das Ende ist aus Beginn und Mindestlaufzeit berechnet.
  final bool computed;

  /// Eine frühere Frist ist verstrichen; der Vertrag läuft jetzt bis [end].
  final bool rolled;
}

ContractStatus contractStatus(Contract c, DateTime today) {
  final first = contractEnd(c);
  if (c.cancelled != null) return ContractStatus(ContractState.cancelled, end: first.end, computed: first.computed);
  var end = first.end;
  final notice = c.notice;
  if (end == null || notice == null) return const ContractStatus(ContractState.missing);
  var rolled = false;
  for (var i = 0; i < 600; i++) {
    final current = end!;
    final last = i == 0 && c.fixedLastDay != null ? c.fixedLastDay! : noticeBefore(current, notice, c.noticeUnit);
    final kept = c.kept.contains(dayKey(current));
    if (!kept && !last.isBefore(today)) {
      return ContractStatus(ContractState.open, end: current, lastDay: last, computed: first.computed, rolled: rolled);
    }
    if (!kept) rolled = true;
    final renew = c.renew;
    if (c.renewUnit != 'm' || renew == null || renew <= 0) {
      // Tageweise oder unbefristet: keine Terminserie mehr.
      return ContractStatus(ContractState.anytime, end: current, computed: first.computed, earliest: noticeAfter(today, notice, c.noticeUnit), rolled: rolled);
    }
    end = addMonths(current, renew);
  }
  return const ContractStatus(ContractState.missing);
}

/// Wann an das Ende der Preisgarantie erinnert wird und bis wann dafür gekündigt sein muss.
({DateTime remind, DateTime? lastDay})? priceReminder(Contract c, DateTime today) {
  final until = c.priceUntil;
  if (until == null) return null;
  final sixWeeks = usageDay(until.year, until.month, until.day - 42);
  final notice = c.notice;
  if (notice == null) return (remind: sixWeeks, lastDay: null);
  final start = noticeBefore(until, notice, c.noticeUnit);
  final early = usageDay(start.year, start.month, start.day - 14);
  final state = contractStatus(c, today).state;
  return (remind: early.isBefore(sixWeeks) ? early : sixWeeks, lastDay: state == ContractState.anytime ? start : null);
}

DateTime _easter(int y) {
  final a = y % 19, b = y ~/ 100, c = y % 100, d = b ~/ 4, e = b % 4, f = (b + 8) ~/ 25, g = (b - f + 1) ~/ 3;
  final h = (19 * a + b - d - g + 15) % 30, i = c ~/ 4, k = c % 4, l = (32 + 2 * e + 2 * i - h - k) % 7, m = (a + 11 * h + 22 * l) ~/ 451;
  return usageDay(y, (h + l - 7 * m + 114) ~/ 31, (h + l - 7 * m + 114) % 31 + 1);
}

/// Wochenende oder bundesweiter Feiertag.
bool isFreeDay(DateTime d) {
  if (d.weekday >= DateTime.saturday) return true;
  for (final (m, day) in const [(1, 1), (5, 1), (10, 3), (12, 25), (12, 26)]) {
    if (d.month == m && d.day == day) return true;
  }
  final e = _easter(d.year);
  return [-2, 1, 39, 50].any((o) => usageDay(e.year, e.month, e.day + o) == dayOf(d));
}

/// Der Werktag davor, falls [d] frei ist.
DateTime? workdayBefore(DateTime d) {
  if (!isFreeDay(d)) return null;
  var x = dayOf(d);
  while (isFreeDay(x)) {
    x = usageDay(x.year, x.month, x.day - 1);
  }
  return x;
}

/// Eine Zeile für Karte und Übersicht.
String contractLine(Tariff t, DateTime today) {
  final s = contractStatus(t.contract, today);
  switch (s.state) {
    case ContractState.missing:
      return 'Kündigungstermin fehlt';
    case ContractState.cancelled:
      return 'Gekündigt am ${usageDate(t.contract.cancelled!)}${t.contract.confirmed ? ', bestätigt' : ', Bestätigung offen'}';
    case ContractState.anytime:
      return 'Jederzeit kündbar, frühestens zum ${usageDate(s.earliest!)}';
    case ContractState.open:
      final days = s.lastDay!.difference(today).inDays;
      final before = workdayBefore(s.lastDay!);
      return '${s.rolled ? 'Läuft jetzt bis ${usageDate(s.end!)}. ' : ''}Vertragsende ${usageDate(s.end!)}${s.computed ? ' (berechnet)' : ''}, Kündigung muss bis ${usageDate(s.lastDay!)} beim Anbieter eingegangen sein (noch $days Tage)${before == null ? '' : ', Werktag davor: ${usageDate(before)}'}';
  }
}
