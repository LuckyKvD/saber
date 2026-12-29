import 'package:saber/data/move/move_health.dart';

/// Zeiträume der Schritte-Übersicht.
enum StepPeriod {
  day('Tag'),
  week('Woche'),
  month('Monat'),
  year('Jahr'),
  compare('Vergleich');

  const StepPeriod(this.label);
  final String label;
}

/// Ein Balken: Summe der Schritte und Zahl der Tage mit Werten.
class StepBar {
  const StepBar(this.label, this.title, this.total, this.days);

  /// Kurz unter dem Balken, [title] ausführlich.
  final String label, title;
  final int total, days;

  /// Mittel je Tag mit Werten.
  int get average => days == 0 ? 0 : (total / days).round();
}

abstract class StepStats {
  static const months = ['Jan', 'Feb', 'Mär', 'Apr', 'Mai', 'Jun', 'Jul', 'Aug', 'Sep', 'Okt', 'Nov', 'Dez'];

  static StepBar _bar(MoveHealth health, String label, String title, DateTime from, DateTime to) {
    var total = 0, days = 0;
    for (var d = from; d.isBefore(to); d = DateTime(d.year, d.month, d.day + 1)) {
      final v = health.stepsOn(d);
      if (v == null) continue;
      total += v;
      days++;
    }
    return StepBar(label, title, total, days);
  }

  /// Kalenderwoche nach ISO 8601.
  static int isoWeek(DateTime date) {
    final d = DateTime.utc(date.year, date.month, date.day);
    final thursday = d.add(Duration(days: DateTime.thursday - d.weekday));
    return 1 + thursday.difference(DateTime.utc(thursday.year)).inDays ~/ 7;
  }

  /// Balken von alt nach neu: 14 Tage, 12 Wochen, 12 Monate oder alle Jahre mit Werten.
  static List<StepBar> bars(MoveHealth health, StepPeriod period, DateTime now) {
    final today = DateTime(now.year, now.month, now.day);
    String date(DateTime d) => '${d.day}.${d.month}.${d.year}';
    switch (period) {
      case StepPeriod.day:
        return [
          for (var i = 13; i >= 0; i--)
            if (DateTime(today.year, today.month, today.day - i) case final d) _bar(health, '${d.day}.', date(d), d, DateTime(d.year, d.month, d.day + 1)),
        ];
      case StepPeriod.week:
        final monday = DateTime(today.year, today.month, today.day - (today.weekday - 1));
        return [
          for (var i = 11; i >= 0; i--)
            if (DateTime(monday.year, monday.month, monday.day - 7 * i) case final d)
              _bar(health, '${isoWeek(d)}', 'KW ${isoWeek(d)} ab ${date(d)}', d, DateTime(d.year, d.month, d.day + 7)),
        ];
      case StepPeriod.month:
        return [
          for (var i = 11; i >= 0; i--)
            if (DateTime(today.year, today.month - i) case final d) _bar(health, months[d.month - 1], '${months[d.month - 1]} ${d.year}', d, DateTime(d.year, d.month + 1)),
        ];
      case StepPeriod.year || StepPeriod.compare:
        final years = {for (final d in health.daysOf('steps')) d.year, today.year}.toList()..sort();
        return [for (final y in years) _bar(health, '$y', 'Jahr $y', DateTime(y), DateTime(y + 1))];
    }
  }

  /// Monatssummen eines Jahres (Januar bis Dezember), für den Jahresvergleich.
  static List<StepBar> monthsOf(MoveHealth health, int year) => [
    for (var m = 1; m <= 12; m++) _bar(health, months[m - 1], '${months[m - 1]} $year', DateTime(year, m), DateTime(year, m + 1)),
  ];

  /// 12345 → „12.345“.
  static String number(int v) => '$v'.replaceAllMapped(RegExp(r'(\d)(?=(\d{3})+$)'), (m) => '${m[1]}.');
}
