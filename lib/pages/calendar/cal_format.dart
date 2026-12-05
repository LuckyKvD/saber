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
