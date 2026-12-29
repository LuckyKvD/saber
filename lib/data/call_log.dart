import 'package:flutter/services.dart';

/// Ein Eintrag der Anrufliste.
class CallEntry {
  const CallEntry({required this.number, this.name, required this.type, required this.date, required this.duration, this.sim});

  final String number;
  final String? name;

  /// Android `CallLog.Calls.TYPE`: 1 angenommen, 2 ausgehend, 3 verpasst,
  /// 5 abgelehnt, 6 gesperrt.
  final int type;
  final DateTime date;
  final int duration;

  /// Name der SIM-Karte, über die der Anruf lief (null, wenn unbekannt).
  final String? sim;

  static CallEntry fromMap(Map<Object?, Object?> r) => CallEntry(
    number: (r['number'] as String?) ?? '',
    name: r['name'] as String?,
    type: (r['type'] as num?)?.toInt() ?? 0,
    date: DateTime.fromMillisecondsSinceEpoch((r['date'] as num?)?.toInt() ?? 0),
    duration: (r['duration'] as num?)?.toInt() ?? 0,
    sim: _clean(r['sim']),
  );

  static String? _clean(Object? v) {
    if (v is! String) return null;
    final t = v.trim();
    return t.isEmpty ? null : t;
  }

  bool get missed => type == 3 || type == 5;
  bool get outgoing => type == 2;

  /// Von Android gesperrt, bevor es geklingelt hat.
  bool get blocked => type == 6;
  String get label => (name != null && name!.trim().isNotEmpty) ? name!.trim() : (number.isEmpty ? 'Unbekannt' : number);
}

/// Feder-Startseite: letzte Anrufe. Nur lesen; die Daten bleiben auf dem Gerät.
abstract class CallLogReader {
  static const _channel = MethodChannel('de.luckykvd.feder/calllog');

  static Future<bool> hasPermission() async {
    try {
      return await _channel.invokeMethod<bool>('status') ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  static Future<bool> request() async {
    try {
      return await _channel.invokeMethod<bool>('request') ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  static Future<List<CallEntry>> recent({int limit = 20}) async {
    final raw = await _channel.invokeMethod<List<Object?>>('recent', {'limit': limit}) ?? const [];
    return [for (final r in raw) if (r is Map) CallEntry.fromMap(r)];
  }

  /// Löscht den Eintrag [only] oder ohne ihn alle Einträge der Nummer [number] aus der
  /// Anrufliste von Android. Gibt die Zahl der gelöschten Einträge zurück, -1 bei Fehler.
  static Future<int> delete(String number, {CallEntry? only}) async {
    try {
      if (!(await _channel.invokeMethod<bool>('requestWrite') ?? false)) return -1;
      return await _channel.invokeMethod<int>('delete', {'number': number, 'date': only?.date.millisecondsSinceEpoch}) ?? -1;
    } on PlatformException {
      return -1;
    } on MissingPluginException {
      return -1;
    }
  }

  /// Alle Anrufe seit [millis] (für das Anrufjournal).
  static Future<List<CallEntry>> since(int millis) async {
    final raw = await _channel.invokeMethod<List<Object?>>('recent', {'limit': 1000000, 'since': millis}) ?? const [];
    return [for (final r in raw) if (r is Map) CallEntry.fromMap(r)];
  }
}
