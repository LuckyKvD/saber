import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';
import 'package:saber/data/calendar/cal_model.dart';
import 'package:saber/data/calendar/overlays.dart';
import 'package:saber/data/crypto/local_crypto.dart';

/// Alles, was lokal zwischengespeichert wird.
class CalState {
  CalState({
    List<CalCalendar>? calendars,
    Map<String, CalObject>? objects,
    List<CalOp>? ops,
    Set<String>? hidden,
    Map<String, List<CalObject>>? overlays,
    Map<String, int>? overlayTimes,
    List<OverlaySub>? subs,
    this.lastSync,
    this.nextOpId = 1,
  }) : calendars = calendars ?? [],
       objects = objects ?? {},
       ops = ops ?? [],
       hidden = hidden ?? {},
       overlays = overlays ?? {},
       overlayTimes = overlayTimes ?? {},
       subs = subs ?? [];

  final List<CalCalendar> calendars;

  /// Schlüssel: Adresse der Datei auf dem Server.
  final Map<String, CalObject> objects;
  final List<CalOp> ops;

  /// Ausgeblendete Kalender (Adressen).
  final Set<String> hidden;

  /// Zusätzliche Ebenen (Feiertage, Spielplan, Abos): Ebenen-Kennung → Dateien.
  final Map<String, List<CalObject>> overlays;
  final Map<String, int> overlayTimes;
  final List<OverlaySub> subs;
  int? lastSync;
  int nextOpId;

  Map<String, Object?> toJson() => {
    'v': 1,
    'cal': [for (final c in calendars) c.toJson()],
    'obj': [for (final o in objects.values) o.toJson()],
    'ops': [for (final o in ops) o.toJson()],
    'hid': hidden.toList(),
    'ov': {for (final e in overlays.entries) e.key: [for (final o in e.value) o.toJson()]},
    'ot': overlayTimes,
    'sb': [for (final x in subs) x.toJson()],
    if (lastSync != null) 'ls': lastSync,
    'no': nextOpId,
  };

  static CalState fromJson(Map<String, dynamic> j) {
    final s = CalState(
      calendars: [for (final c in (j['cal'] as List? ?? [])) CalCalendar.fromJson(c as Map<String, dynamic>)],
      ops: [for (final o in (j['ops'] as List? ?? [])) CalOp.fromJson(o as Map<String, dynamic>)],
      hidden: {for (final h in (j['hid'] as List? ?? [])) h as String},
      overlays: {
        for (final e in ((j['ov'] as Map?) ?? const {}).entries)
          e.key as String: [for (final o in (e.value as List)) CalObject.fromJson(o as Map<String, dynamic>)],
      },
      overlayTimes: {for (final e in ((j['ot'] as Map?) ?? const {}).entries) e.key as String: (e.value as num).toInt()},
      subs: [for (final x in (j['sb'] as List? ?? [])) OverlaySub.fromJson(x as Map<String, dynamic>)],
      lastSync: (j['ls'] as num?)?.toInt(),
      nextOpId: (j['no'] as num?)?.toInt() ?? 1,
    );
    for (final o in (j['obj'] as List? ?? [])) {
      final obj = CalObject.fromJson(o as Map<String, dynamic>);
      s.objects[obj.href] = obj;
    }
    return s;
  }
}

abstract class CalStore {
  Future<CalState> load();
  Future<void> save(CalState state);

  /// Löscht alles Zwischengespeicherte (z. B. beim Abmelden).
  Future<void> clear();
}

class MemoryCalStore implements CalStore {
  String? data;

  @override
  Future<CalState> load() async => data == null ? CalState() : CalState.fromJson(jsonDecode(data!) as Map<String, dynamic>);

  @override
  Future<void> save(CalState state) async => data = jsonEncode(state.toJson());

  @override
  Future<void> clear() async => data = null;
}

/// Zwischenspeicher im App-Ordner (wird nicht mit Nextcloud synchronisiert).
/// Ist die Feder-Verschlüsselung aktiv, wird die Datei verschlüsselt (FDL1).
class FileCalStore implements CalStore {
  FileCalStore({this.directory});

  final Directory? directory;

  Future<File> _file() async {
    final dir = directory ?? await getApplicationSupportDirectory();
    return File('${dir.path}/calendar_cache.fdl');
  }

  @override
  Future<CalState> load() async {
    try {
      final f = await _file();
      if (!await f.exists()) return CalState();
      var bytes = await f.readAsBytes();
      if (LocalCrypto.isEncrypted(bytes)) {
        await LocalCrypto.ensureReady();
        if (!LocalCrypto.isActive) return CalState();
        bytes = await LocalCrypto.decrypt(bytes);
      }
      return CalState.fromJson(jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>);
    } on Object {
      // Beschädigter oder nicht lesbarer Zwischenspeicher: einfach neu vom Server laden.
      return CalState();
    }
  }

  @override
  Future<void> save(CalState state) async {
    final f = await _file();
    await f.parent.create(recursive: true);
    Uint8List bytes = Uint8List.fromList(utf8.encode(jsonEncode(state.toJson())));
    await LocalCrypto.ensureReady();
    if (LocalCrypto.isActive) bytes = await LocalCrypto.encrypt(bytes);
    final tmp = File('${f.path}.tmp');
    await tmp.writeAsBytes(bytes, flush: true);
    await tmp.rename(f.path);
  }

  @override
  Future<void> clear() async {
    final f = await _file();
    if (await f.exists()) await f.delete();
  }
}
