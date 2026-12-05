import 'package:saber/data/calendar/ics.dart';

enum RepeatKind { none, daily, weekly, monthly, yearly }

enum RepeatEnd { never, count, until }

/// Einfache Wiederholung für das Terminformular (täglich bis jährlich, Intervall, Wochentage, Ende).
/// Kompliziertere Regeln (z. B. „zweiter Dienstag im Monat“) bleiben unverändert erhalten ([custom]).
class RepeatSpec {
  RepeatSpec({
    this.kind = RepeatKind.none,
    this.interval = 1,
    Set<int>? weekdays,
    this.end = RepeatEnd.never,
    this.count = 10,
    this.until,
    this.custom = false,
    this.raw,
  }) : weekdays = weekdays ?? {};

  RepeatKind kind;
  int interval;

  /// 1 = Montag … 7 = Sonntag (nur wöchentlich).
  Set<int> weekdays;
  RepeatEnd end;
  int count;
  DateTime? until;

  /// Regel, die das Formular nicht abbilden kann.
  final bool custom;
  final String? raw;

  static const _names = ['MO', 'TU', 'WE', 'TH', 'FR', 'SA', 'SU'];

  static RepeatSpec parse(String? rrule) {
    if (rrule == null || rrule.isEmpty) return RepeatSpec();
    final m = <String, String>{};
    for (final part in rrule.split(';')) {
      final eq = part.indexOf('=');
      if (eq > 0) m[part.substring(0, eq).toUpperCase()] = part.substring(eq + 1);
    }
    final kind = switch (m['FREQ']) {
      'DAILY' => RepeatKind.daily,
      'WEEKLY' => RepeatKind.weekly,
      'MONTHLY' => RepeatKind.monthly,
      'YEARLY' => RepeatKind.yearly,
      _ => null,
    };
    final simpleKeys = {'FREQ', 'INTERVAL', 'COUNT', 'UNTIL', 'BYDAY', 'WKST'};
    final byDay = m['BYDAY'];
    final days = <int>{};
    var simple = kind != null && m.keys.every(simpleKeys.contains);
    if (byDay != null) {
      if (kind != RepeatKind.weekly) simple = false;
      for (final d in byDay.split(',')) {
        final i = _names.indexOf(d.trim().toUpperCase());
        if (i < 0) {
          simple = false;
        } else {
          days.add(i + 1);
        }
      }
    }
    if (!simple) return RepeatSpec(custom: true, raw: rrule);
    final spec = RepeatSpec(kind: kind!, interval: int.tryParse(m['INTERVAL'] ?? '') ?? 1, weekdays: days, raw: rrule);
    if (m['COUNT'] != null) {
      spec
        ..end = RepeatEnd.count
        ..count = int.tryParse(m['COUNT']!) ?? 10;
    } else if (m['UNTIL'] != null) {
      final t = Ics.parseTime(IcsProp('UNTIL', const {}, m['UNTIL']!));
      if (t != null) {
        spec
          ..end = RepeatEnd.until
          ..until = DateTime(t.time.year, t.time.month, t.time.day);
      }
    }
    return spec;
  }

  /// RRULE-Text; `null` = keine Wiederholung. Bei [custom] die ursprüngliche Regel.
  String? toRrule({required bool allDay}) {
    if (custom) return raw;
    if (kind == RepeatKind.none) return null;
    final freq = switch (kind) {
      RepeatKind.daily => 'DAILY',
      RepeatKind.weekly => 'WEEKLY',
      RepeatKind.monthly => 'MONTHLY',
      _ => 'YEARLY',
    };
    final parts = ['FREQ=$freq'];
    if (interval > 1) parts.add('INTERVAL=$interval');
    if (kind == RepeatKind.weekly && weekdays.isNotEmpty) {
      final sorted = weekdays.toList()..sort();
      parts.add('BYDAY=${sorted.map((d) => _names[d - 1]).join(',')}');
    }
    switch (end) {
      case RepeatEnd.count:
        parts.add('COUNT=${count < 1 ? 1 : count}');
      case RepeatEnd.until:
        final u = until;
        if (u != null) {
          parts.add(
            allDay ? 'UNTIL=${Ics.formatDate(u)}' : 'UNTIL=${Ics.formatUtc(DateTime(u.year, u.month, u.day, 23, 59, 59))}',
          );
        }
      case RepeatEnd.never:
        break;
    }
    return parts.join(';');
  }
}
