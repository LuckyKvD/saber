import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:logging/logging.dart';
import 'package:path_provider/path_provider.dart';
import 'package:saber/data/file_manager/file_manager.dart';

/// Eine gespeicherte Sprachnotiz.
class VoiceNote {
  const VoiceNote({required this.path, required this.time, required this.title, required this.note});

  /// Pfad der Datei (mit Endung), z. B. `/Sprachnotizen/2026-12-03 14.05.22 - Einkauf.m4a`.
  final String path;
  final DateTime time;

  /// Name der Notiz, zu der aufgenommen wurde (leer = Schnellaufnahme).
  final String note;
  final String title;
}

/// Feder-Sprachnotizen: Aufnahmen als eigene Dateien `/Sprachnotizen/<Zeit> - <Notiz>.m4a`.
/// Sie laufen wie alle Dateien durch lokale Verschlüsselung, Nextcloud-Sync und Sicherung.
/// Die Aufnahme selbst übernimmt Android (MediaRecorder, AAC), siehe `VoiceChannel.kt`.
abstract class VoiceNotes {
  static final _log = Logger('VoiceNotes');
  static const _ch = MethodChannel('de.luckykvd.feder/voice');

  static const rootName = 'Sprachnotizen';
  static const root = '/$rootName';
  static const extension = '.m4a';

  /// Ohne Notiz: Schnellaufnahme.
  static const quickLabel = 'Schnellaufnahme';

  static bool get supported => !kIsWeb && Platform.isAndroid;

  // ---------------------------------------------------------------- Namen

  static String _two(int n) => n.toString().padLeft(2, '0');

  static String _clean(String s) => s.replaceAll(RegExp(r'[\\/:*?"<>|\n\r]'), '_').trim();

  /// `2026-12-03 14.05.22 - Notizname.m4a` (ohne Notiz: `… - Schnellaufnahme.m4a`).
  static String fileName(DateTime t, {String? noteName}) {
    final stamp = '${t.year}-${_two(t.month)}-${_two(t.day)} ${_two(t.hour)}.${_two(t.minute)}.${_two(t.second)}';
    final n = (noteName == null || _clean(noteName).isEmpty) ? quickLabel : _clean(noteName);
    return '$stamp - $n$extension';
  }

  static final _nameRe = RegExp(r'^(\d{4})-(\d{2})-(\d{2}) (\d{2})\.(\d{2})\.(\d{2}) - (.*)\.m4a$');

  /// Liest Zeit und Notizname aus dem Dateinamen; `null` bei fremden Namen.
  static VoiceNote? parse(String fileNameOnly) {
    final m = _nameRe.firstMatch(fileNameOnly);
    if (m == null) return null;
    final t = DateTime(int.parse(m[1]!), int.parse(m[2]!), int.parse(m[3]!), int.parse(m[4]!), int.parse(m[5]!), int.parse(m[6]!));
    return VoiceNote(path: '$root/$fileNameOnly', time: t, title: m[7]!, note: m[7]! == quickLabel ? '' : m[7]!);
  }

  // --------------------------------------------------------------- Liste

  /// Alle Sprachnotizen, neueste zuerst; mit [noteName] nur die zu dieser Notiz.
  static List<VoiceNote> list({String? noteName}) {
    final dir = Directory('${FileManager.documentsDirectory}$root');
    if (!dir.existsSync()) return const [];
    final out = <VoiceNote>[];
    final wanted = noteName == null ? null : _clean(noteName);
    for (final e in dir.listSync(followLinks: false)) {
      if (e is! File) continue;
      final v = parse(e.path.substring(e.path.lastIndexOf(Platform.pathSeparator) + 1));
      if (v == null) continue;
      if (wanted != null && v.note != wanted) continue;
      out.add(v);
    }
    out.sort((a, b) => b.time.compareTo(a.time));
    return out;
  }

  // ------------------------------------------------------------- Aufnahme

  static String? _tmpRecording;
  static DateTime? _startedAt;
  static String? _recordingFor;

  static bool get isRecording => _tmpRecording != null;

  static Future<bool> ensurePermission() async {
    if (!supported) return false;
    try {
      return (await _ch.invokeMethod<bool>('permission')) ?? false;
    } on PlatformException catch (e) {
      _log.warning('Mikrofon-Berechtigung: $e');
      return false;
    }
  }

  /// Startet die Aufnahme. Gibt `null` bei Erfolg zurück, sonst eine Meldung für den Nutzer.
  static Future<String?> start({String? noteName}) async {
    if (!supported) return 'Aufnahmen gibt es nur auf Android.';
    if (isRecording) return 'Es läuft bereits eine Aufnahme.';
    if (!await ensurePermission()) return 'Ohne Erlaubnis für das Mikrofon geht es nicht (Android-Einstellungen → Apps → Feder → Berechtigungen).';
    final tmp = '${(await getTemporaryDirectory()).path}/feder-aufnahme-${DateTime.now().millisecondsSinceEpoch}$extension';
    try {
      await _ch.invokeMethod<bool>('start', {'path': tmp});
    } on PlatformException catch (e) {
      _log.warning('Aufnahme nicht gestartet: $e');
      return 'Aufnahme nicht möglich: ${e.message ?? e.code}';
    }
    _tmpRecording = tmp;
    _startedAt = DateTime.now();
    _recordingFor = noteName;
    return null;
  }

  /// Beendet die Aufnahme und legt sie unter `/Sprachnotizen` ab.
  /// Gibt die neue Sprachnotiz zurück; `null`, wenn die Aufnahme zu kurz oder leer war.
  static Future<VoiceNote?> stop() async {
    final tmp = _tmpRecording;
    final started = _startedAt;
    final noteName = _recordingFor;
    _tmpRecording = null;
    _startedAt = null;
    _recordingFor = null;
    if (tmp == null || started == null) return null;
    try {
      await _ch.invokeMethod<int>('stop');
    } on PlatformException catch (e) {
      _log.info('Aufnahme verworfen: ${e.code}');
      await _deleteQuietly(tmp);
      return null;
    }
    try {
      final bytes = await File(tmp).readAsBytes();
      if (bytes.isEmpty) return null;
      final name = fileName(started, noteName: noteName);
      await FileManager.writeFile('$root/$name', bytes, awaitWrite: true);
      return parse(name);
    } finally {
      await _deleteQuietly(tmp);
    }
  }

  /// Verwirft eine laufende Aufnahme.
  static Future<void> cancel() async {
    final tmp = _tmpRecording;
    _tmpRecording = null;
    _startedAt = null;
    _recordingFor = null;
    if (tmp == null) return;
    try {
      await _ch.invokeMethod<int>('stop');
    } on PlatformException {
      // zu kurz: egal
    }
    await _deleteQuietly(tmp);
  }

  // ----------------------------------------------------------- Wiedergabe

  static String? _tmpPlay;

  /// Spielt [v] ab. Gibt die Länge in ms zurück, bei Fehler `null`.
  static Future<int?> play(VoiceNote v) async {
    if (!supported) return null;
    try {
      await stopPlay();
      final bytes = await FileManager.readBytes(FileManager.getFile(v.path));
      final tmp = '${(await getTemporaryDirectory()).path}/feder-wiedergabe$extension';
      await File(tmp).writeAsBytes(bytes, flush: true);
      _tmpPlay = tmp;
      return await _ch.invokeMethod<int>('play', {'path': tmp});
    } on Object catch (e, st) {
      _log.warning('Wiedergabe fehlgeschlagen: $e', e, st);
      return null;
    }
  }

  static Future<({bool playing, int pos, int dur})> state() async {
    try {
      final m = await _ch.invokeMapMethod<String, Object?>('state');
      return (playing: (m?['playing'] as bool?) ?? false, pos: (m?['pos'] as int?) ?? 0, dur: (m?['dur'] as int?) ?? 0);
    } on Object {
      return (playing: false, pos: 0, dur: 0);
    }
  }

  static Future<void> pause() => _ch.invokeMethod<void>('pause');
  static Future<void> resume() => _ch.invokeMethod<void>('resume');
  static Future<void> seek(int ms) => _ch.invokeMethod<void>('seek', {'ms': ms});

  static Future<void> stopPlay() async {
    try {
      await _ch.invokeMethod<void>('stopPlay');
    } on Object {
      // nichts zu stoppen
    }
    final t = _tmpPlay;
    _tmpPlay = null;
    if (t != null) await _deleteQuietly(t);
  }

  // --------------------------------------------------------------- Löschen

  static Future<void> delete(VoiceNote v) => FileManager.deleteFile(v.path, alsoDeleteAssets: false);

  static Future<void> _deleteQuietly(String path) async {
    try {
      final f = File(path);
      if (f.existsSync()) await f.delete();
    } on Object {
      // Cache wird von Android geleert
    }
  }
}
