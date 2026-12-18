import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// Schalter für die stündliche Erinnerung an verpasste Anrufe. Der Anrufteil von Feder läuft in einem eigenen
/// Prozess; deshalb liegt der Schalter als Marker-Datei in den Dateien der App (Datei da = Erinnerungen aus),
/// die Kotlin-Seite prüft sie bei jeder Erinnerung.
abstract class MissedReminder {
  static const fileName = 'missed_reminder_off';

  static Future<File> _file() async => File('${(await getApplicationSupportDirectory()).path}/$fileName');

  static Future<bool> enabled() async {
    try {
      return !(await _file()).existsSync();
    } on Object {
      return true;
    }
  }

  static Future<void> set({required bool on}) async {
    final f = await _file();
    if (on) {
      if (f.existsSync()) await f.delete();
    } else {
      await f.writeAsString('aus', flush: true);
    }
  }
}
