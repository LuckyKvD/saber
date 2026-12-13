import 'package:material_ui/material_ui.dart';
import 'package:saber/data/calendar/cal_model.dart';

abstract class CalFormat {
  static const weekdays = ['Mo', 'Di', 'Mi', 'Do', 'Fr', 'Sa', 'So'];
  static const weekdaysLong = ['Montag', 'Dienstag', 'Mittwoch', 'Donnerstag', 'Freitag', 'Samstag', 'Sonntag'];
  static const months = [
    'Januar', 'Februar', 'März', 'April', 'Mai', 'Juni', 'Juli', 'August', 'September', 'Oktober', 'November', 'Dezember',
  ];

  static String _two(int n) => n.toString().padLeft(2, '0');

  static String time(DateTime d) => '${_two(d.hour)}:${_two(d.minute)}';
  static String date(DateTime d) => '${d.day}. ${months[d.month - 1].substring(0, 3)}. ${d.year}';
  static String dayLong(DateTime d) => '${weekdaysLong[d.weekday - 1]}, ${d.day}. ${months[d.month - 1]} ${d.year}';
  static String dayShort(DateTime d) => '${weekdays[d.weekday - 1]}, ${d.day}. ${months[d.month - 1]}';

  static bool sameDay(DateTime a, DateTime b) => a.year == b.year && a.month == b.month && a.day == b.day;

  static DateTime day(DateTime d) => DateTime(d.year, d.month, d.day);

  /// Liest ein getipptes Datum: `24.12.2026`, `24.12.26`, `24.12.` / `24.12` (aktuelles Jahr), `24.` (aktueller Monat)
  /// oder `2026-12-24`. Punkt, Schrägstrich und Bindestrich trennen. Ungültige Tage (31.2.) ergeben `null`.
  static DateTime? parseDate(String input, {DateTime? now}) {
    final today = now ?? DateTime.now();
    final t = input.trim();
    if (t.isEmpty) return null;
    final iso = RegExp(r'^(\d{4})-(\d{1,2})-(\d{1,2})$').firstMatch(t);
    int? d, m, y;
    if (iso != null) {
      y = int.parse(iso.group(1)!);
      m = int.parse(iso.group(2)!);
      d = int.parse(iso.group(3)!);
    } else {
      final parts = t.split(RegExp(r'[./-]')).map((e) => e.trim()).toList();
      if (parts.isNotEmpty && parts.last.isEmpty) parts.removeLast();
      if (parts.isEmpty || parts.length > 3 || parts.any((e) => e.isEmpty || !RegExp(r'^\d{1,4}$').hasMatch(e))) return null;
      d = int.parse(parts[0]);
      m = parts.length > 1 ? int.parse(parts[1]) : today.month;
      if (parts.length > 2) {
        y = int.parse(parts[2]);
        if (parts[2].length <= 2) y += 2000;
      } else {
        y = today.year;
      }
    }
    if (y < 1900 || y > 2200 || m < 1 || m > 12 || d < 1 || d > 31) return null;
    final r = DateTime(y, m, d);
    return r.day == d && r.month == m ? r : null;
  }

  /// Zeit eines Vorkommens für Listen („09:00–10:00“, „Ganztägig“, „bis 5. Mär.“ …).
  static String span(CalOccurrence o, {DateTime? onDay}) {
    if (o.allDay) {
      final multi = o.lastDay.isAfter(day(o.start));
      return multi ? 'Ganztägig · bis ${date(o.lastDay)}' : 'Ganztägig';
    }
    if (sameDay(o.start, o.end) || o.end == o.start) {
      return o.end == o.start ? time(o.start) : '${time(o.start)}–${time(o.end)}';
    }
    return '${time(o.start)} – ${date(o.end)} ${time(o.end)}';
  }

  static Color color(BuildContext context, int? argb) => argb == null ? Theme.of(context).colorScheme.primary : Color(argb);

  static Color onColor(Color c) => c.computeLuminance() > 0.55 ? const Color(0xFF111111) : Colors.white;
}
