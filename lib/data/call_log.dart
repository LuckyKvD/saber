import 'package:flutter/services.dart';

/// Ein Eintrag der Anrufliste.
class CallEntry {
  const CallEntry({required this.number, this.name, required this.type, required this.date, required this.duration});

  final String number;
  final String? name;

  /// Android `CallLog.Calls.TYPE`: 1 angenommen, 2 ausgehend, 3 verpasst,
  /// 5 abgelehnt, 6 gesperrt.
  final int type;
  final DateTime date;
  final int duration;

  bool get missed => type == 3 || type == 5;
  bool get outgoing => type == 2;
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
    return [
      for (final r in raw)
        CallEntry(
          number: ((r as Map)['number'] as String?) ?? '',
          name: r['name'] as String?,
          type: (r['type'] as num).toInt(),
          date: DateTime.fromMillisecondsSinceEpoch((r['date'] as num).toInt()),
          duration: (r['duration'] as num).toInt(),
        ),
    ];
  }
}
