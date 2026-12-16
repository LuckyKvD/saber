import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:logging/logging.dart';
import 'package:path_provider/path_provider.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/data/speech.dart';
import 'package:saber/data/whisper_models.dart';

/// Eine gespeicherte Sprachnotiz.
class VoiceNote {
  const VoiceNote({
    required this.path,
    required this.time,
    required this.title,
    required this.note,
    this.custom = '',
    this.folder = '',
  });

  /// Pfad der Datei (mit Endung), z. B. `/Sprachnotizen/2026-12-03 14.05.22 - Einkauf.m4a`.
  final String path;
  final DateTime time;

  /// Name der Notiz, zu der aufgenommen wurde (leer = Schnellaufnahme).
  final String note;

  /// Anzeigename: eigener Name (nach dem Umbenennen), sonst Notizname bzw. „Schnellaufnahme“.
  final String title;

  /// Eigener Name, den der Nutzer beim Umbenennen vergeben hat (leer = keiner).
  final String custom;

  /// Unterordner innerhalb von `/Sprachnotizen` (leer = oberste Ebene), z. B. `Archiv`.
  final String folder;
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

  static String _clean(String s) => s.replaceAll(RegExp(r'[\\/:*?"<>|~\n\r]'), '_').trim();

  static String _stamp(DateTime t) =>
      '${t.year}-${_two(t.month)}-${_two(t.day)} ${_two(t.hour)}.${_two(t.minute)}.${_two(t.second)}';

  /// `2026-12-03 14.05.22 - Notizname.m4a` (ohne Notiz: `… - Schnellaufnahme.m4a`).
  /// Mit [custom] (nach dem Umbenennen): `… - Notizname ~ Eigener Name.m4a`.
  static String fileName(DateTime t, {String? noteName, String? custom}) {
    final n = (noteName == null || _clean(noteName).isEmpty) ? quickLabel : _clean(noteName);
    final c = custom == null ? '' : _clean(custom);
    return '${_stamp(t)} - $n${c.isEmpty ? '' : ' ~ $c'}$extension';
  }

  static final _nameRe = RegExp(r'^(\d{4})-(\d{2})-(\d{2}) (\d{2})\.(\d{2})\.(\d{2}) - (.*?)(?: ~ (.+))?\.m4a$');

  /// Name des Ordners, in den „Archivieren“ verschiebt.
  static const archiveFolder = 'Archiv';

  static String _dir(String folder) => folder.isEmpty ? root : '$root/$folder';

  /// Liest Zeit, Notizname und eigenen Namen aus dem Dateinamen; `null` bei fremden Namen.
  static VoiceNote? parse(String fileNameOnly, {String folder = ''}) {
    final m = _nameRe.firstMatch(fileNameOnly);
    if (m == null) return null;
    final t = DateTime(int.parse(m[1]!), int.parse(m[2]!), int.parse(m[3]!), int.parse(m[4]!), int.parse(m[5]!), int.parse(m[6]!));
    final note = m[7]! == quickLabel ? '' : m[7]!;
    final custom = m[8] ?? '';
    return VoiceNote(
      path: '${_dir(folder)}/$fileNameOnly',
      time: t,
      title: custom.isNotEmpty ? custom : m[7]!,
      note: note,
      custom: custom,
      folder: folder,
    );
  }

  // --------------------------------------------------------------- Liste

  /// Sprachnotizen, neueste zuerst.
  /// Mit [noteName]: nur die zu dieser Notiz, aus allen Ordnern.
  /// Sonst: nur die aus [folder] (leer = oberste Ebene).
  static List<VoiceNote> list({String? noteName, String folder = ''}) {
    final base = Directory('${FileManager.documentsDirectory}$root');
    if (!base.existsSync()) return const [];
    final out = <VoiceNote>[];
    final wanted = noteName == null ? null : _clean(noteName);
    final dir = wanted == null ? Directory('${FileManager.documentsDirectory}${_dir(folder)}') : base;
    if (!dir.existsSync()) return const [];
    for (final e in dir.listSync(recursive: wanted != null, followLinks: false)) {
      if (e is! File) continue;
      final rel = e.path.substring(base.path.length + 1).replaceAll(Platform.pathSeparator, '/');
      final slash = rel.lastIndexOf('/');
      final v = parse(slash < 0 ? rel : rel.substring(slash + 1), folder: slash < 0 ? '' : rel.substring(0, slash));
      if (v == null) continue;
      if (wanted != null && v.note != wanted) continue;
      out.add(v);
    }
    out.sort((a, b) => b.time.compareTo(a.time));
    return out;
  }

  /// Alle Sprachnotizen aus allen Ordnern (auch Archiv), älteste zuerst.
  static List<VoiceNote> listAll() {
    final base = Directory('${FileManager.documentsDirectory}$root');
    if (!base.existsSync()) return const [];
    final out = <VoiceNote>[];
    for (final e in base.listSync(recursive: true, followLinks: false)) {
      if (e is! File) continue;
      final rel = e.path.substring(base.path.length + 1).replaceAll(Platform.pathSeparator, '/');
      final slash = rel.lastIndexOf('/');
      final v = parse(slash < 0 ? rel : rel.substring(slash + 1), folder: slash < 0 ? '' : rel.substring(0, slash));
      if (v != null) out.add(v);
    }
    out.sort((a, b) => a.time.compareTo(b.time));
    return out;
  }

  /// Unterordner von [folder] (leer = oberste Ebene), alphabetisch; nur der Name.
  static List<String> folders({String folder = ''}) {
    final dir = Directory('${FileManager.documentsDirectory}${_dir(folder)}');
    if (!dir.existsSync()) return const [];
    final out = <String>[
      for (final e in dir.listSync(followLinks: false))
        if (e is Directory) e.path.substring(e.path.lastIndexOf(Platform.pathSeparator) + 1),
    ];
    out.sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    return out;
  }

  /// Alle Ordner (auch verschachtelte) als relative Pfade, z. B. `Archiv`, `Projekt/2026`.
  static List<String> allFolders() {
    final base = Directory('${FileManager.documentsDirectory}$root');
    if (!base.existsSync()) return const [];
    final out = <String>[
      for (final e in base.listSync(recursive: true, followLinks: false))
        if (e is Directory) e.path.substring(base.path.length + 1).replaceAll(Platform.pathSeparator, '/'),
    ];
    out.sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    return out;
  }

  // ------------------------------------------------------------ Verwalten

  /// Gibt `null` zurück, wenn der Ordnername unbrauchbar ist, sonst den bereinigten Namen.
  static String? cleanFolderName(String raw) {
    final c = _clean(raw).replaceAll('.', '_');
    return c.isEmpty ? null : c;
  }

  /// Benennt [v] um (nur der angezeigte Name; Zeit und Notizzuordnung bleiben).
  /// Leerer [newTitle] entfernt den eigenen Namen. Gibt die neue Sprachnotiz zurück.
  static Future<VoiceNote?> rename(VoiceNote v, String newTitle) async {
    final name = fileName(v.time, noteName: v.note, custom: newTitle);
    final target = '${_dir(v.folder)}/$name';
    if (target == v.path) return v;
    final to = await FileManager.moveFile(v.path, target, alsoMoveAssets: false);
    await _moveText(v.path, to);
    final slash = to.lastIndexOf('/');
    return parse(to.substring(slash + 1), folder: v.folder);
  }

  /// Verschiebt [v] in den Ordner [folder] (leer = oberste Ebene).
  static Future<VoiceNote?> moveToFolder(VoiceNote v, String folder) async {
    if (folder == v.folder) return v;
    final name = v.path.substring(v.path.lastIndexOf('/') + 1);
    final to = await FileManager.moveFile(v.path, '${_dir(folder)}/$name', alsoMoveAssets: false);
    await _moveText(v.path, to);
    return parse(to.substring(to.lastIndexOf('/') + 1), folder: folder);
  }

  static Future<VoiceNote?> archive(VoiceNote v) => moveToFolder(v, archiveFolder);

  /// Legt [name] unter [parent] an. Gibt `false` zurück, wenn der Name unbrauchbar ist oder es ihn schon gibt.
  static Future<bool> createFolder(String parent, String name) async {
    final c = cleanFolderName(name);
    if (c == null) return false;
    if (Directory('${FileManager.documentsDirectory}${_dir(parent)}/$c').existsSync()) return false;
    await FileManager.createFolder('${_dir(parent)}/$c');
    return true;
  }

  static Future<bool> renameFolder(String parent, String oldName, String newName) async {
    final c = cleanFolderName(newName);
    if (c == null || c == oldName) return false;
    final ok = await FileManager.moveDirectory('${_dir(parent)}/$oldName', '${_dir(parent)}/$c');
    return ok;
  }

  /// Löscht den Ordner nur, wenn er leer ist. Gibt `false` zurück, wenn noch etwas darin liegt.
  static Future<bool> deleteFolder(String parent, String name) async {
    final dir = Directory('${FileManager.documentsDirectory}${_dir(parent)}/$name');
    if (!dir.existsSync()) return true;
    if (dir.listSync(followLinks: false).isNotEmpty) return false;
    await dir.delete();
    return true;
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

  static Future<void> delete(VoiceNote v) async {
    await FileManager.deleteFile(v.path, alsoDeleteAssets: false);
    if (hasTranscript(v)) await FileManager.deleteFile(transcriptPath(v.path), alsoDeleteAssets: false);
  }

  // -------------------------------------------------------------- Abschrift

  /// Die Abschrift liegt als verschlüsselte Textdatei (`.ftxt`) neben der Aufnahme und wandert mit ihr.
  static String transcriptPath(String audioPath) => '${audioPath.substring(0, audioPath.length - extension.length)}.ftxt';

  static bool hasTranscript(VoiceNote v) => FileManager.doesFileExist(transcriptPath(v.path));

  static Future<String?> transcriptOf(VoiceNote v) async {
    final b = await FileManager.readFile(transcriptPath(v.path));
    return b == null ? null : utf8.decode(b, allowMalformed: true);
  }

  static Future<void> saveTranscript(VoiceNote v, String text) =>
      FileManager.writeFile(transcriptPath(v.path), utf8.encode(text), awaitWrite: true);

  static Future<void> _moveText(String fromAudio, String toAudio) async {
    final from = transcriptPath(fromAudio);
    if (!FileManager.doesFileExist(from)) return;
    await FileManager.moveFile(from, transcriptPath(toAudio), alsoMoveAssets: false);
  }

  /// Schreibt die Aufnahme mit der Android-Spracherkennung ab und legt den Text neben der Aufnahme ab.
  /// Wirft [StateError] mit lesbarer Meldung. Android liest die Aufnahme aus einer entschlüsselten Zwischendatei,
  /// die danach gelöscht wird; je nach Gerät sendet der Systemdienst den Ton zur Erkennung an seinen Anbieter.
  static Map<String, dynamic> _durations() {
    try {
      return Map<String, dynamic>.from(jsonDecode(stows.voiceDurations.value) as Map);
    } on Object {
      return {};
    }
  }

  /// Gemerkte Länge in Sekunden (null, solange sie noch nicht bestimmt wurde).
  static int? cachedSeconds(VoiceNote v) => (_durations()[v.path] as num?)?.toInt();

  /// Bestimmt die Länge der Aufnahme (einmalig, danach gemerkt). Die Aufnahme wird dazu kurz entschlüsselt
  /// in den Zwischenspeicher gelegt und gleich wieder gelöscht.
  static Future<int?> durationSeconds(VoiceNote v) async {
    final known = cachedSeconds(v);
    if (known != null) return known;
    if (!supported) return null;
    final tmp = '${(await getTemporaryDirectory()).path}/feder-laenge-${DateTime.now().microsecondsSinceEpoch}$extension';
    try {
      final bytes = await FileManager.readBytes(FileManager.getFile(v.path));
      await File(tmp).writeAsBytes(bytes, flush: true);
      final ms = await Speech.durationMs(tmp);
      if (ms == null) return null;
      final secs = (ms / 1000).round();
      final m = _durations()..[v.path] = secs;
      stows.voiceDurations.value = jsonEncode(m);
      return secs;
    } on Object {
      return null;
    } finally {
      await _deleteQuietly(tmp);
    }
  }

  /// „0:42“ oder „12:05“; ab einer Stunde „1:02:05“.
  static String formatLength(int seconds) {
    final h = seconds ~/ 3600;
    final m = (seconds % 3600) ~/ 60;
    final s = seconds % 60;
    return h > 0 ? '$h:${_two(m)}:${_two(s)}' : '$m:${_two(s)}';
  }

  /// Schreibt eine Audiodatei (Pfad, unverschlüsselt) mit der eingestellten Erkennung ab.
  static Future<String> transcribePath(String tmp, {void Function(int done, int total)? onProgress}) async {
    final engine = stows.speechEngine.value;
    final size = WhisperModels.sizeOfEngine(engine);
    final String text;
    if (size != null) {
      final model = await WhisperModels.pathIfReady(size);
      if (model == null) throw StateError('Das Sprachmodell „${WhisperModels.label(size)}“ ist nicht geladen. Bitte in den Einstellungen unter Spracherkennung laden.');
      text = await Speech.transcribeWhisper(tmp, model, onProgress: onProgress);
    } else {
      text = await Speech.transcribe(tmp, onProgress: onProgress);
    }
    if (text.trim().isEmpty) throw StateError('Es wurde keine Sprache erkannt.');
    return text;
  }

  static Future<String> transcribe(VoiceNote v, {void Function(int done, int total)? onProgress}) async {
    if (!supported) throw StateError('Abschreiben gibt es nur auf Android.');
    final bytes = await FileManager.readBytes(FileManager.getFile(v.path));
    final tmp = '${(await getTemporaryDirectory()).path}/feder-abschrift$extension';
    await File(tmp).writeAsBytes(bytes, flush: true);
    try {
      final text = await transcribePath(tmp, onProgress: onProgress);
      await saveTranscript(v, text);
      return text;
    } finally {
      await _deleteQuietly(tmp);
    }
  }

  // ------------------------------------------------------------- Diktat

  static bool _dictating = false;

  /// Diktat: Aufnahme nur im Zwischenspeicher (wird nicht unter `/Sprachnotizen` abgelegt).
  /// Gibt `null` bei Erfolg zurück, sonst eine Meldung für den Nutzer.
  static Future<String?> startDictation() async {
    final err = await start();
    if (err == null) _dictating = true;
    return err;
  }

  /// Beendet das Diktat und schreibt es ab. Der Text kommt zurück; die Aufnahme wird gelöscht.
  static Future<String> finishDictation({void Function(int done, int total)? onProgress}) async {
    final tmp = _tmpRecording;
    if (!_dictating || tmp == null) throw StateError('Es läuft kein Diktat.');
    _dictating = false;
    _tmpRecording = null;
    _startedAt = null;
    _recordingFor = null;
    try {
      try {
        await _ch.invokeMethod<int>('stop');
      } on PlatformException {
        throw StateError('Die Aufnahme war zu kurz.');
      }
      if (!File(tmp).existsSync() || File(tmp).lengthSync() == 0) throw StateError('Die Aufnahme war leer.');
      return await transcribePath(tmp, onProgress: onProgress);
    } finally {
      await _deleteQuietly(tmp);
    }
  }

  /// Verwirft ein laufendes Diktat.
  static Future<void> cancelDictation() async {
    _dictating = false;
    await cancel();
  }

  static Future<void> _deleteQuietly(String path) async {
    try {
      final f = File(path);
      if (f.existsSync()) await f.delete();
    } on Object {
      // Cache wird von Android geleert
    }
  }
}
