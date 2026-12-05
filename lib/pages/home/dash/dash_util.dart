const dashWeekdays = ['Montag', 'Dienstag', 'Mittwoch', 'Donnerstag', 'Freitag', 'Samstag', 'Sonntag'];
const dashMonths = ['Januar', 'Februar', 'März', 'April', 'Mai', 'Juni', 'Juli', 'August', 'September', 'Oktober', 'November', 'Dezember'];

String dashTwo(int n) => n.toString().padLeft(2, '0');
DateTime dashDay(DateTime d) => DateTime(d.year, d.month, d.day);

String dashDayLabel(DateTime d, {DateTime? now}) {
  final today = dashDay(now ?? DateTime.now());
  final diff = dashDay(d).difference(today).inDays;
  final date = '${dashWeekdays[d.weekday - 1]}, ${d.day}. ${dashMonths[d.month - 1]}';
  if (diff == 0) return 'Heute · $date';
  if (diff == 1) return 'Morgen · $date';
  return date;
}
