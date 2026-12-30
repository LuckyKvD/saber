import 'dart:convert';

import 'package:saber/data/prefs.dart';

/// Ein Anlass mit Datum: davor wird rückwärts gezählt, danach vorwärts.
class Countdown {
  const Countdown({required this.id, required this.title, required this.date, this.icons = const []});

  final String id, title;
  final DateTime date;

  /// Zeichen (Emojis), mit denen sich das Widget füllt; beliebig viele.
  final List<String> icons;

  /// Kalendertage bis zum Anlass (negativ = vorbei); Zeitumstellungen zählen nicht mit.
  int daysFrom(DateTime now) => DateTime.utc(date.year, date.month, date.day).difference(DateTime.utc(now.year, now.month, now.day)).inDays;

  Map<String, Object?> toJson() => {
    'id': id,
    'title': title,
    'date': '${date.year}-${'${date.month}'.padLeft(2, '0')}-${'${date.day}'.padLeft(2, '0')}',
    'icons': icons,
  };

  static Countdown? fromJson(Object? j) {
    if (j is! Map) return null;
    final date = DateTime.tryParse('${j['date']}');
    final title = '${j['title'] ?? ''}'.trim();
    if (date == null || title.isEmpty) return null;
    final icons = j['icons'];
    return Countdown(id: '${j['id']}', title: title, date: date, icons: [if (icons is List) for (final i in icons) '$i']);
  }
}

/// Alle Anlässe; sie gelten für jedes Widget und jede Ausrichtung.
abstract final class Countdowns {
  /// Speicher; in Tests ersetzbar.
  static String Function() read = () => stows.countdowns.value;
  static void Function(String) write = (v) => stows.countdowns.value = v;

  /// Nächster Anlass zuerst, Vergangenes (jüngstes zuerst) dahinter.
  static List<Countdown> all(DateTime now) {
    List<Countdown> list;
    try {
      list = [for (final e in jsonDecode(read()) as List) ?Countdown.fromJson(e)];
    } on Object {
      return [];
    }
    int rank(Countdown c) {
      final d = c.daysFrom(now);
      return d >= 0 ? d : 1000000 - d;
    }

    return list..sort((a, b) => rank(a).compareTo(rank(b)));
  }

  static void save(Countdown c, DateTime now) => write(jsonEncode([for (final x in all(now)) if (x.id != c.id) x.toJson(), c.toJson()]));

  static void remove(String id, DateTime now) => write(jsonEncode([for (final x in all(now)) if (x.id != id) x.toJson()]));
}
