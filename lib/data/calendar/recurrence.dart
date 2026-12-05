import 'package:saber/data/calendar/cal_model.dart';
import 'package:saber/data/calendar/ics.dart';

/// Berechnet die Vorkommen von Serienterminen (RRULE, EXDATE, RDATE, abweichende Instanzen).
abstract class Recurrence {
  static const _maxSteps = 20000;
  static const _days = {'MO': 1, 'TU': 2, 'WE': 3, 'TH': 4, 'FR': 5, 'SA': 6, 'SU': 7};

  static Map<String, String> _rule(String rrule) {
    final out = <String, String>{};
    for (final part in rrule.split(';')) {
      final eq = part.indexOf('=');
      if (eq > 0) out[part.substring(0, eq).toUpperCase()] = part.substring(eq + 1);
    }
    return out;
  }

  static List<({int? n, int wd})> _byDay(String? v) {
    if (v == null || v.isEmpty) return const [];
    final out = <({int? n, int wd})>[];
    for (final p in v.split(',')) {
      final m = RegExp(r'^([+-]?\d+)?(MO|TU|WE|TH|FR|SA|SU)$').firstMatch(p.trim().toUpperCase());
      if (m != null) out.add((n: m.group(1) == null ? null : int.parse(m.group(1)!), wd: _days[m.group(2)]!));
    }
    return out;
  }

  static List<int> _ints(String? v) =>
      v == null || v.isEmpty ? const [] : [for (final s in v.split(',')) if (int.tryParse(s.trim()) != null) int.parse(s.trim())];

  static int _daysIn(int y, int m) => DateTime(y, m + 1, 0).day;

  /// Alle Starttage eines Monats, die zu Wochentag-Angaben (mit/ohne Nummer) passen.
  static List<int> _monthDays(int y, int m, List<({int? n, int wd})> by) {
    final out = <int>{};
    final last = _daysIn(y, m);
    for (final b in by) {
      final all = [for (var d = 1; d <= last; d++) if (DateTime(y, m, d).weekday == b.wd) d];
      if (b.n == null) {
        out.addAll(all);
      } else if (b.n! > 0 && b.n! <= all.length) {
        out.add(all[b.n! - 1]);
      } else if (b.n! < 0 && -b.n! <= all.length) {
        out.add(all[all.length + b.n!]);
      }
    }
    return out.toList()..sort();
  }

  static DateTime? _until(String? v, bool allDay) {
    if (v == null) return null;
    final t = Ics.parseTime(IcsProp('UNTIL', const {}, v));
    if (t == null) return null;
    return t.allDay ? DateTime(t.time.year, t.time.month, t.time.day, 23, 59, 59) : t.time;
  }

  /// Anfangszeitpunkte der Serie, die vor [to] liegen (höchstens bis zur Grenze der Schritte).
  static Iterable<DateTime> starts(CalEvent e, DateTime to) sync* {
    final s = e.start;
    final rule = e.rrule == null ? <String, String>{} : _rule(e.rrule!);
    DateTime at(int y, int m, int d) => DateTime(y, m, d, s.hour, s.minute, s.second);
    final freq = rule['FREQ'];
    final interval = (int.tryParse(rule['INTERVAL'] ?? '') ?? 1).clamp(1, 1000).toInt();
    final count = int.tryParse(rule['COUNT'] ?? '');
    final until = _until(rule['UNTIL'], e.allDay);
    final byDay = _byDay(rule['BYDAY']);
    final byMonthDay = _ints(rule['BYMONTHDAY']);
    final byMonth = _ints(rule['BYMONTH']);
    final wkst = _days[(rule['WKST'] ?? 'MO').toUpperCase()] ?? 1;

    var emitted = 0;
    var steps = 0;

    bool stop(DateTime t) => t.isAfter(to) || (until != null && t.isAfter(until));

    if (freq == null) {
      yield s;
    } else {
      // Zeitraum für Zeitraum (Tag, Woche, Monat, Jahr) abarbeiten.
      for (var k = 0; steps < _maxSteps; k++, steps++) {
        final cands = <DateTime>[];
        late final DateTime periodStart;
        switch (freq) {
          case 'DAILY':
            final d = DateTime(s.year, s.month, s.day + k * interval);
            periodStart = d;
            final ok = (byDay.isEmpty || byDay.any((b) => b.wd == d.weekday)) &&
                (byMonthDay.isEmpty || byMonthDay.contains(d.day)) &&
                (byMonth.isEmpty || byMonth.contains(d.month));
            if (ok) cands.add(at(d.year, d.month, d.day));
          case 'WEEKLY':
            final shift = (s.weekday - wkst + 7) % 7;
            final weekStart = DateTime(s.year, s.month, s.day - shift + 7 * k * interval);
            periodStart = weekStart;
            final wds = byDay.isEmpty ? [s.weekday] : byDay.map((b) => b.wd).toList();
            for (var i = 0; i < 7; i++) {
              final d = DateTime(weekStart.year, weekStart.month, weekStart.day + i);
              if (wds.contains(d.weekday) && (byMonth.isEmpty || byMonth.contains(d.month))) {
                cands.add(at(d.year, d.month, d.day));
              }
            }
          case 'MONTHLY':
            final idx = s.month - 1 + k * interval;
            final y = s.year + idx ~/ 12;
            final m = idx % 12 + 1;
            periodStart = DateTime(y, m);
            if (byMonth.isEmpty || byMonth.contains(m)) {
              final days = <int>{};
              if (byDay.isNotEmpty) {
                days.addAll(_monthDays(y, m, byDay));
                if (byMonthDay.isNotEmpty) days.removeWhere((d) => !_matchMonthDay(byMonthDay, y, m, d));
              } else if (byMonthDay.isNotEmpty) {
                for (final n in byMonthDay) {
                  final d = n > 0 ? n : _daysIn(y, m) + n + 1;
                  if (d >= 1 && d <= _daysIn(y, m)) days.add(d);
                }
              } else if (s.day <= _daysIn(y, m)) {
                days.add(s.day);
              }
              for (final d in days.toList()..sort()) {
                cands.add(at(y, m, d));
              }
            }
          case 'YEARLY':
            final y = s.year + k * interval;
            periodStart = DateTime(y);
            final months = byMonth.isEmpty ? [s.month] : byMonth;
            for (final m in months) {
              final days = <int>{};
              if (byDay.isNotEmpty) {
                days.addAll(_monthDays(y, m, byDay));
              } else if (byMonthDay.isNotEmpty) {
                for (final n in byMonthDay) {
                  final d = n > 0 ? n : _daysIn(y, m) + n + 1;
                  if (d >= 1 && d <= _daysIn(y, m)) days.add(d);
                }
              } else if (s.day <= _daysIn(y, m)) {
                days.add(s.day);
              }
              for (final d in days.toList()..sort()) {
                cands.add(at(y, m, d));
              }
            }
          default:
            // Unbekannte Regel (z. B. SECONDLY): nur den ersten Termin zeigen.
            yield s;
            return;
        }
        cands.sort();
        for (final c in cands) {
          if (c.isBefore(s)) continue;
          if (stop(c)) return;
          emitted++;
          yield c;
          if (count != null && emitted >= count) return;
        }
        if (stop(periodStart) && cands.isEmpty) return;
        if (periodStart.isAfter(to)) return;
      }
    }
  }

  static bool _matchMonthDay(List<int> by, int y, int m, int d) {
    for (final n in by) {
      final dd = n > 0 ? n : _daysIn(y, m) + n + 1;
      if (dd == d) return true;
    }
    return false;
  }

  /// Vorkommen im Zeitraum [from, to) – ohne Serien-Ausnahmen/-Abweichungen zu vergessen.
  /// [group] enthält alle Einträge mit gleicher UID (Haupttermin + abweichende Instanzen).
  static List<CalOccurrence> expand(List<CalEvent> group, DateTime from, DateTime to) {
    final masters = group.where((e) => e.rid == null).toList();
    final overrides = {for (final e in group.where((e) => e.rid != null)) e.rid!: e};
    final out = <CalOccurrence>[];

    bool overlaps(DateTime s, DateTime e) => s.isBefore(to) && (e.isAfter(from) || (e == s && !s.isBefore(from)));

    for (final m in masters) {
      if (m.isCancelled) continue;
      if (m.rrule == null && m.rdates.isEmpty) {
        if (overlaps(m.start, m.end)) out.add(CalOccurrence(m, m.start, m.end));
        continue;
      }
      final dur = m.duration;
      DateTime endOf(DateTime s) => m.allDay ? DateTime(s.year, s.month, s.day + dur.inDays.clamp(1, 100000).toInt()) : s.add(dur);
      final seen = <DateTime>{};
      final all = <DateTime>[
        if (m.rrule != null) ...starts(m, to) else m.start,
        ...m.rdates,
      ];
      for (final s in all) {
        if (!seen.add(s)) continue;
        if (m.exdates.any((x) => m.allDay ? DateTime(x.year, x.month, x.day) == DateTime(s.year, s.month, s.day) : x == s)) continue;
        final o = overrides[s];
        if (o != null) {
          if (!o.isCancelled && overlaps(o.start, o.end)) out.add(CalOccurrence(o, o.start, o.end));
          continue;
        }
        final e = endOf(s);
        if (overlaps(s, e)) out.add(CalOccurrence(m, s, e));
      }
      // Abweichende Instanzen, deren Original-Zeit nicht in der Regel liegt.
      for (final o in overrides.values) {
        if (!seen.contains(o.rid) && !o.isCancelled && overlaps(o.start, o.end)) out.add(CalOccurrence(o, o.start, o.end));
      }
    }
    if (masters.isEmpty) {
      for (final o in overrides.values) {
        if (!o.isCancelled && overlaps(o.start, o.end)) out.add(CalOccurrence(o, o.start, o.end));
      }
    }
    return out;
  }
}
