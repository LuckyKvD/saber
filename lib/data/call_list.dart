import 'package:saber/data/call_log.dart';

/// Die letzten [n] Ziffern einer Rufnummer. Damit lassen sich „+49 6701 123“ und „06701 123“ vergleichen.
String numberTail(String number, {int n = 9}) {
  final d = number.replaceAll(RegExp(r'[^0-9]'), '');
  return d.length <= n ? d : d.substring(d.length - n);
}

/// Ordnet Rufnummern ihren Kontaktnamen zu (über die letzten Ziffern). Der erste Treffer gewinnt.
Map<String, String> buildNameIndex(Iterable<({String name, List<String> numbers})> contacts) {
  final out = <String, String>{};
  for (final c in contacts) {
    for (final n in c.numbers) {
      final t = numberTail(n);
      if (t.length >= 5) out.putIfAbsent(t, () => c.name);
    }
  }
  return out;
}

/// Name zum Eintrag: der von Android gespeicherte, sonst der aus den Kontakten, sonst die Nummer.
String callEntryTitle(CallEntry e, Map<String, String> index) {
  final own = e.name?.trim();
  if (own != null && own.isNotEmpty) return own;
  final t = numberTail(e.number);
  return (t.length >= 5 ? index[t] : null) ?? e.label;
}

/// „14:05“, „Gestern 14:05“ oder „03.12. 14:05“.
String callTimeLabel(DateTime d, DateTime now) {
  String two(int n) => n.toString().padLeft(2, '0');
  final time = '${two(d.hour)}:${two(d.minute)}';
  final today = DateTime(now.year, now.month, now.day);
  final day = DateTime(d.year, d.month, d.day);
  final diff = today.difference(day).inDays;
  if (diff == 0) return time;
  if (diff == 1) return 'Gestern $time';
  return '${two(d.day)}.${two(d.month)}. $time';
}

/// „–“ für nicht angenommene Anrufe, sonst „2:05 Min“ oder „45 s“.
String callDurationLabel(int seconds) {
  if (seconds <= 0) return '–';
  if (seconds < 60) return '$seconds s';
  final m = seconds ~/ 60;
  final s = (seconds % 60).toString().padLeft(2, '0');
  return m >= 60 ? '${m ~/ 60}:${(m % 60).toString().padLeft(2, '0')}:$s Std' : '$m:$s Min';
}

/// Nur verpasste, abgelehnte und gesperrte Anrufe, wenn [missedOnly].
List<CallEntry> filterCalls(List<CallEntry> all, {required bool missedOnly}) =>
    missedOnly ? [for (final e in all) if (e.missed || e.blocked) e] : all;
