import 'dart:convert';

import 'package:flutter/foundation.dart';

/// Ein Geburtstag aus den Kontakten; [year] fehlt, wenn er nicht bekannt ist.
@immutable
class Birthday {
  const Birthday(this.name, this.month, this.day, [this.year]);

  final String name;
  final int month, day;
  final int? year;

  /// Aus `JJJJ-MM-TT` oder `--MM-TT`.
  static Birthday? parse(String name, String raw) {
    final m = RegExp(r'^(\d{4}|-)-(\d{2})-(\d{2})$').firstMatch(raw);
    if (m == null || name.trim().isEmpty) return null;
    final month = int.parse(m.group(2)!), day = int.parse(m.group(3)!);
    if (month < 1 || month > 12 || day < 1 || day > 31) return null;
    return Birthday(name.trim(), month, day, m.group(1) == '-' ? null : int.parse(m.group(1)!));
  }

  /// Der Tag im Jahr [y]; der 29. Februar wird sonst am 28. gefeiert.
  DateTime inYear(int y) {
    final d = DateTime(y, month, day);
    return d.month == month ? d : DateTime(y, month + 1, 0);
  }

  /// Der nächste Geburtstag ab dem Tag von [now] (heute zählt).
  DateTime next(DateTime now) {
    final today = DateTime(now.year, now.month, now.day);
    final d = inYear(now.year);
    return d.isBefore(today) ? inYear(now.year + 1) : d;
  }

  /// „Name (wird 40)“ bzw. nur der Name.
  String label(DateTime on) => year == null || on.year <= year! ? name : '$name (wird ${on.year - year!})';

  Map<String, Object?> toJson() => {'n': name, 'm': month, 'd': day, 'y': ?year};

  static Birthday? tryJson(Object? o) => o is Map && o['n'] is String && o['m'] is int && o['d'] is int
      ? Birthday(o['n'] as String, o['m'] as int, o['d'] as int, o['y'] is int ? o['y'] as int : null)
      : null;

  @override
  bool operator ==(Object other) => other is Birthday && other.name == name && other.month == month && other.day == day;

  @override
  int get hashCode => Object.hash(name, month, day);
}

List<Birthday> decodeBirthdays(String raw) {
  try {
    final v = jsonDecode(raw);
    if (v is List) return [for (final e in v) ?Birthday.tryJson(e)];
  } on FormatException {
    // Kaputte Datei: wie leer behandeln.
  }
  return const [];
}

List<Birthday> birthdaysOn(List<Birthday> all, DateTime day) => [
  for (final b in all)
    if (b.next(day) == DateTime(day.year, day.month, day.day)) b,
]..sort((a, b) => a.name.compareTo(b.name));

/// Die nächsten [count] Meldetermine nach [now] zur Uhrzeit [minute] (Minuten seit Mitternacht).
List<({DateTime when, List<Birthday> who})> birthdayPlan(List<Birthday> all, DateTime now, int minute, {int count = 14}) {
  final days = <DateTime>{for (final b in all) b.next(now)};
  // Ist es für heute schon zu spät, zählt der Termin im nächsten Jahr.
  DateTime at(DateTime d) => DateTime(d.year, d.month, d.day, minute ~/ 60, minute % 60);
  for (final b in all) {
    final n = b.next(now);
    if (!at(n).isAfter(now)) days.add(b.inYear(n.year + 1));
  }
  final future = [for (final d in days) if (at(d).isAfter(now)) d]..sort();
  return [for (final d in future.take(count)) (when: at(d), who: birthdaysOn(all, d))];
}
