import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:logging/logging.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/data/tasks/nextcloud_dav.dart';

/// Feder: Spiegelt die Termine der Startseite in einen eigenen lokalen Android-Kalender „Feder“,
/// damit Programme, die den Android-Kalender lesen (Android Auto, Google Maps, Samsung Kalender),
/// sie anzeigen. Nur in diese Richtung; es verlässt nichts das Gerät.
abstract class AndroidCalendarMirror {
  static final _log = Logger('AndroidCalendarMirror');
  static const _channel = MethodChannel('de.luckykvd.feder/calmirror');

  static bool get supported => !kIsWeb && Platform.isAndroid;

  /// Fragt die Kalender-Erlaubnis ab; true, wenn erteilt.
  static Future<bool> requestPermission() async => (await Permission.calendarFullAccess.request()).isGranted;

  static DateTime _utcDay(DateTime d) => DateTime.utc(d.year, d.month, d.day);

  /// Eingabe für Android: `s`/`e` in ms, `a` ganztägig (dann UTC-Tage, Ende exklusiv), `l` Ort, `c` Farbe.
  @visibleForTesting
  static List<Map<String, Object>> build(List<DavEvent> events) => [
    for (final e in events)
      if (e.allDay)
        () {
          final s = _utcDay(e.start);
          var end = _utcDay(e.end);
          if (!end.isAfter(s)) end = s.add(const Duration(days: 1));
          return <String, Object>{
            't': e.title.isEmpty ? '(ohne Titel)' : e.title,
            's': s.millisecondsSinceEpoch,
            'e': end.millisecondsSinceEpoch,
            'a': true,
            if (e.location != null && e.location!.isNotEmpty) 'l': e.location!,
            'c': e.shownColor ?? 0,
          };
        }()
      else
        <String, Object>{
          't': e.title.isEmpty ? '(ohne Titel)' : e.title,
          's': e.start.millisecondsSinceEpoch,
          'e': (e.end.isAfter(e.start) ? e.end : e.start.add(const Duration(minutes: 30))).millisecondsSinceEpoch,
          'a': false,
          if (e.location != null && e.location!.isNotEmpty) 'l': e.location!,
          'c': e.shownColor ?? 0,
        },
  ];

  /// Ersetzt den Inhalt des Android-Kalenders „Feder“. Gibt die Zahl der Termine zurück, -1 bei Fehler.
  static Future<int> push(List<DavEvent> events) async {
    if (!supported || !stows.mirrorCalendar.value) return 0;
    try {
      final n = await _channel.invokeMethod<int>('mirror', {'json': jsonEncode(build(events))});
      return n ?? 0;
    } on Object catch (e) {
      _log.warning('Android-Kalender nicht aktualisiert: $e');
      return -1;
    }
  }

  static Future<void> remove() async {
    if (!supported) return;
    try {
      await _channel.invokeMethod<void>('remove');
    } on Object catch (e) {
      _log.warning('Android-Kalender nicht entfernt: $e');
    }
  }
}
