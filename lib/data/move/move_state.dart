import 'dart:convert';

/// Ein Eintrag im Bewegungs-Stand. [value] == null heißt: gelöscht (bleibt als Vermerk erhalten).
class MoveRecord {
  const MoveRecord(this.value, this.stamp, this.device);

  final Object? value;

  /// Änderungszeit in Millisekunden, immer größer als alles, was das Gerät vorher gesehen hat.
  final int stamp;

  /// Gerät der letzten Änderung.
  final String device;

  /// Der jüngere Stand gewinnt; bei gleichem Stempel entscheidet die Gerätekennung (auf allen Geräten gleich).
  bool newerThan(MoveRecord other) => stamp != other.stamp ? stamp > other.stamp : device.compareTo(other.device) > 0;

  List<Object?> toJson() => [value, stamp, device];
}

/// Die Datei stammt aus einer neueren Feder-Version: nicht übernehmen und nicht überschreiben.
class MoveNewerFormat implements Exception {
  const MoveNewerFormat();
}

/// Alle Bewegungsdaten als Liste von Einträgen „Schlüssel → Wert“. Zusammenführen ist beliebig oft wiederholbar:
/// Je Schlüssel gewinnt der jüngste Stand, „Alles löschen“ verwirft alles Ältere. Ohne Netz- und Flutter-Abhängigkeit.
class MoveState {
  MoveState({Map<String, MoveRecord>? records, this.reset = 0}) : records = records ?? {};

  static const format = 1;

  /// Tageswerte: `day/<Datum>/<Art>/<Gerät>/<App>`. Jedes Gerät gibt nur seine eigenen weiter.
  static const dayPrefix = 'day/';

  final Map<String, MoveRecord> records;

  /// Zeitpunkt von „Alle Bewegungsdaten löschen“.
  int reset;

  bool get isEmpty => records.isEmpty && reset == 0;

  int get highest => records.values.fold(reset, (m, r) => r.stamp > m ? r.stamp : m);

  /// Falsch gehende Uhren: Eine neue Änderung liegt immer über allem bisher Gesehenen.
  int _nextStamp(int now) {
    final h = highest;
    return now > h ? now : h + 1;
  }

  Object? value(String key) => records[key]?.value;

  Map<String, Object?> withPrefix(String prefix) => {
    for (final e in records.entries)
      if (e.key.startsWith(prefix) && e.value.value != null) e.key.substring(prefix.length): e.value.value,
  };

  /// Gibt `false` zurück, wenn sich nichts ändert (dann wird auch nichts übertragen).
  bool set(String key, Object? value, {required int now, required String device}) {
    final old = records[key];
    if (old == null && value == null) return false;
    if (old != null && jsonEncode(old.value) == jsonEncode(value)) return false;
    records[key] = MoveRecord(value, _nextStamp(now), device);
    return true;
  }

  void wipe({required int now}) {
    reset = _nextStamp(now);
    records.clear();
  }

  bool merge(MoveState other) {
    var changed = false;
    if (other.reset > reset) {
      reset = other.reset;
      records.removeWhere((_, r) => r.stamp <= reset);
      changed = true;
    }
    other.records.forEach((key, theirs) {
      if (theirs.stamp <= reset) return;
      final mine = records[key];
      if (mine == null || theirs.newerThan(mine)) {
        records[key] = theirs;
        changed = true;
      }
    });
    return changed;
  }

  /// Gerät, das einen Tageswert gelesen hat.
  static String? dayDevice(String key) {
    if (!key.startsWith(dayPrefix)) return null;
    final p = key.split('/');
    return p.length >= 4 ? p[3] : null;
  }

  /// Dateiinhalt. Mit [device] ohne die Tageswerte anderer Geräte; [at] ist der Zeitpunkt des Veröffentlichens.
  String encode({String? device, int? at}) {
    final keys = records.keys.toList()..sort();
    return jsonEncode({
      'v': format,
      'at': ?at,
      'reset': reset,
      'r': {
        for (final k in keys)
          if (device == null || dayDevice(k) == null || dayDevice(k) == device) k: records[k]!.toJson(),
      },
    });
  }

  /// Wirft [MoveNewerFormat] bzw. [FormatException] bei einer beschädigten Datei.
  static ({MoveState state, int at}) decode(String text) {
    final Object? j;
    try {
      j = jsonDecode(text);
    } on Object {
      throw const FormatException('Datei beschädigt');
    }
    if (j is! Map || j['v'] is! int || j['r'] is! Map || j['reset'] is! int) throw const FormatException('Datei beschädigt');
    if ((j['v'] as int) > format) throw const MoveNewerFormat();
    final records = <String, MoveRecord>{};
    for (final e in (j['r'] as Map).entries) {
      final v = e.value;
      if (e.key is! String || v is! List || v.length != 3 || v[1] is! int || v[2] is! String) continue;
      records[e.key as String] = MoveRecord(v[0], v[1] as int, v[2] as String);
    }
    return (state: MoveState(records: records, reset: j['reset'] as int), at: j['at'] is int ? j['at'] as int : 0);
  }
}
