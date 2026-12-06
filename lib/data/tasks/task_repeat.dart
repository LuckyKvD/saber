/// Feder: Nächster Termin einer wiederkehrenden Aufgabe (RRULE-Teilmenge:
/// DAILY, WEEKLY mit BYDAY/INTERVAL, MONTHLY, YEARLY; UNTIL wird beachtet).
abstract class TaskRepeat {
  /// Die einfachen Auswahlmöglichkeiten im Editor: Anzeigename → RRULE.
  static const presets = <String, String>{
    'Täglich': 'FREQ=DAILY',
    'Werktags': 'FREQ=WEEKLY;BYDAY=MO,TU,WE,TH,FR',
    'Wöchentlich': 'FREQ=WEEKLY',
    'Alle 2 Wochen': 'FREQ=WEEKLY;INTERVAL=2',
    'Monatlich': 'FREQ=MONTHLY',
    'Jährlich': 'FREQ=YEARLY',
  };

  static const _days = {'MO': 1, 'TU': 2, 'WE': 3, 'TH': 4, 'FR': 5, 'SA': 6, 'SU': 7};

  static String label(String? rrule) {
    if (rrule == null || rrule.isEmpty) return 'Keine';
    for (final e in presets.entries) {
      if (e.value == rrule) return e.key;
    }
    return 'Benutzerdefiniert';
  }

  /// Nächster Zeitpunkt nach [from] (Uhrzeit bleibt erhalten) oder `null`, wenn die
  /// Regel nicht unterstützt wird oder abgelaufen ist.
  static DateTime? next(DateTime from, String rrule) {
    final p = <String, String>{};
    for (final part in rrule.split(';')) {
      final i = part.indexOf('=');
      if (i > 0) p[part.substring(0, i).toUpperCase()] = part.substring(i + 1);
    }
    final interval = (int.tryParse(p['INTERVAL'] ?? '') ?? 1).clamp(1, 366);
    DateTime? n;
    switch (p['FREQ']?.toUpperCase()) {
      case 'DAILY':
        n = DateTime(from.year, from.month, from.day + interval, from.hour, from.minute);
      case 'WEEKLY':
        final by = [
          for (final d in (p['BYDAY'] ?? '').split(','))
            if (_days.containsKey(d.trim().toUpperCase())) _days[d.trim().toUpperCase()]!,
        ];
        if (by.isEmpty) {
          n = DateTime(from.year, from.month, from.day + 7 * interval, from.hour, from.minute);
        } else {
          // Wochen zählen ab Montag der Woche von [from]
          final monday = DateTime(from.year, from.month, from.day - (from.weekday - 1));
          for (var i = 1; i <= 7 * interval + 7; i++) {
            final c = DateTime(from.year, from.month, from.day + i, from.hour, from.minute);
            final cMonday = DateTime(c.year, c.month, c.day - (c.weekday - 1));
            final weeks = (DateTime.utc(cMonday.year, cMonday.month, cMonday.day).difference(DateTime.utc(monday.year, monday.month, monday.day)).inDays) ~/ 7;
            if (by.contains(c.weekday) && weeks % interval == 0) {
              n = c;
              break;
            }
          }
        }
      case 'MONTHLY':
        n = _addMonths(from, interval);
      case 'YEARLY':
        n = _addMonths(from, 12 * interval);
    }
    if (n == null) return null;
    final until = p['UNTIL'];
    if (until != null && until.length >= 8) {
      final u = DateTime(int.parse(until.substring(0, 4)), int.parse(until.substring(4, 6)), int.parse(until.substring(6, 8)), 23, 59);
      if (n.isAfter(u)) return null;
    }
    return n;
  }

  static DateTime _addMonths(DateTime d, int months) {
    final total = d.year * 12 + (d.month - 1) + months;
    final y = total ~/ 12, m = total % 12 + 1;
    final last = DateTime(y, m + 1, 0).day;
    return DateTime(y, m, d.day > last ? last : d.day, d.hour, d.minute);
  }
}
