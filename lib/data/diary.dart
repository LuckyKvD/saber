import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart' show FileImage, MemoryImage;
import 'package:flutter/services.dart';
import 'package:logging/logging.dart';
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:saber/components/canvas/image/editor_image.dart';
import 'package:saber/data/editor/editor_core_info.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/diary_media.dart';
import 'package:saber/data/voice_notes.dart';
import 'package:saber/pages/editor/editor.dart';

/// Wetter eines Tagebuchtags, fest beim Eintrag gespeichert: Wettercode (WMO), Tiefst- und
/// Höchsttemperatur in °C, höchste Regenwahrscheinlichkeit in % (bei zurückliegenden Tagen unbekannt).
class DiaryWeather {
  const DiaryWeather({required this.code, required this.tmin, required this.tmax, this.rain});

  final int code;
  final double tmin, tmax;
  final int? rain;

  Map<String, dynamic> toJson() => {'c': code, 'min': tmin, 'max': tmax, if (rain != null) 'r': rain};

  static DiaryWeather? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final c = raw['c'], lo = raw['min'], hi = raw['max'];
    if (c is! num || lo is! num || hi is! num) return null;
    final r = raw['r'];
    return DiaryWeather(code: c.toInt(), tmin: lo.toDouble(), tmax: hi.toDouble(), rain: r is num ? r.toInt() : null);
  }
}

/// Ort, an dem ein Tagebuchtag begonnen wurde, mit Ortsname (GPS-Name oder von Hand eingegeben)
/// und dem Wetter des Tages.
class DiaryLocation {
  const DiaryLocation({required this.lat, required this.lon, this.accuracy, this.place, this.weather, this.ageMinutes});

  final double lat;
  final double lon;
  final double? accuracy;
  final String? place;
  final DiaryWeather? weather;

  /// Alter der Position in Minuten (nur direkt nach der Ortung bekannt, wird nicht gespeichert).
  final int? ageMinutes;

  DiaryLocation copyWith({String? place, DiaryWeather? weather}) =>
      DiaryLocation(lat: lat, lon: lon, accuracy: accuracy, place: place ?? this.place, weather: weather ?? this.weather);

  Map<String, dynamic> toJson() => {
    'lat': lat,
    'lon': lon,
    'acc': accuracy,
    if (place != null && place!.isNotEmpty) 'place': place,
    if (weather != null) 'wx': weather!.toJson(),
  };

  static DiaryLocation? fromJson(Map<String, dynamic> json) {
    final lat = (json['lat'] as num?)?.toDouble();
    final lon = (json['lon'] as num?)?.toDouble();
    if (lat == null || lon == null) return null;
    final place = json['place'];
    return DiaryLocation(
      lat: lat,
      lon: lon,
      accuracy: (json['acc'] as num?)?.toDouble(),
      place: place is String && place.isNotEmpty ? place : null,
      weather: DiaryWeather.fromJson(json['wx']),
      ageMinutes: (json['age'] as num?)?.toInt(),
    );
  }

  String get label =>
      '${lat.toStringAsFixed(4)}, ${lon.toStringAsFixed(4)}';

  /// Ortsname, sonst die Koordinaten.
  String get shownLabel => place ?? label;

  Uri get mapUri => Uri.parse('geo:$lat,$lon?q=$lat,$lon');
}

/// Feder-Tagebuch: Ein Notizbuch pro Kalendertag unter
/// `/Tagebuch/JJJJ/MM/JJJJ-MM-TT`. Mehrere Einträge eines Tages sind weitere
/// Seiten desselben Notizbuchs. Der Ort liegt in `….ort` daneben.
abstract class Diary {
  static final _log = Logger('Diary');

  static const rootName = 'Tagebuch';
  static const root = '/$rootName';

  static const _channel = MethodChannel('de.luckykvd.feder/location');

  static String _two(int n) => n.toString().padLeft(2, '0');

  static String monthDir(int year, int month) =>
      '$root/$year/${_two(month)}';

  static String pathFor(DateTime day) =>
      '${monthDir(day.year, day.month)}/'
      '${day.year}-${_two(day.month)}-${_two(day.day)}';

  static bool exists(DateTime day) =>
      FileManager.doesFileExist('${pathFor(day)}${Editor.extension}');

  static bool isToday(DateTime day) {
    final now = DateTime.now();
    return day.year == now.year && day.month == now.month && day.day == now.day;
  }

  static bool isDiaryPath(String filePath) => filePath.startsWith('$root/');

  /// Liest `2026-11-28`, `2026-11-28 Text` oder `28.11.2026 Text` aus einem
  /// Dateinamen. [rest] ist der Text nach dem Datum (mit führendem Leerzeichen
  /// oder leer).
  static ({DateTime day, String rest})? parseName(String name) {
    name = name.trim();
    var m = RegExp(r'^(\d{4})-(\d{1,2})-(\d{1,2})(\s.*)?$').firstMatch(name);
    int y, mo, d;
    String? rest;
    if (m != null) {
      y = int.parse(m.group(1)!);
      mo = int.parse(m.group(2)!);
      d = int.parse(m.group(3)!);
      rest = m.group(4);
    } else {
      m = RegExp(r'^(\d{1,2})\.(\d{1,2})\.(\d{4})(\s.*)?$').firstMatch(name);
      if (m == null) return null;
      d = int.parse(m.group(1)!);
      mo = int.parse(m.group(2)!);
      y = int.parse(m.group(3)!);
      rest = m.group(4);
    }
    final date = DateTime(y, mo, d);
    if (date.year != y || date.month != mo || date.day != d) return null;
    final text = (rest ?? '').trim();
    return (day: date, rest: text.isEmpty ? '' : ' $text');
  }

  static DateTime? dayFromName(String name) => parseName(name)?.day;

  /// Dateiname (ohne Endung) für Tag und Beschriftung.
  static String pathForNamed(DateTime day, String rest) =>
      '${pathFor(day)}$rest';

  static String baseName(String path) =>
      path.substring(path.lastIndexOf('/') + 1);

  /// Einträge unter `/Tagebuch`, deren Name kein Datum ist (z. B. nach dem
  /// Umbenennen). Sie lassen sich im Editor per Titel wieder auf ein Datum
  /// setzen.
  static Future<List<String>> strayEntries() async {
    // Nur den Tagebuchordner durchgehen: der ganze Bestand dauert bei vielen Dateien zu lange.
    final result = <String>[];
    final dirs = <String>[root];
    while (dirs.isNotEmpty) {
      final dir = dirs.removeLast();
      final children = await FileManager.getChildrenOfDirectory(dir);
      if (children == null) continue;
      for (final f in children.files) {
        if (dayFromName(baseName(f)) == null) result.add('$dir/$f');
      }
      for (final d in children.directories) {
        dirs.add('$dir/$d');
      }
    }
    return result..sort();
  }

  /// Alle Einträge (Pfad ohne Endung) des Monats, sortiert nach Name.
  static Future<List<String>> entriesInMonth(int year, int month) async {
    final dir = monthDir(year, month);
    final children = await FileManager.getChildrenOfDirectory(dir);
    final result = <String>[];
    for (final file in children?.files ?? const <String>[]) {
      final name = file.substring(file.lastIndexOf('/') + 1);
      final day = dayFromName(name);
      if (day == null || day.year != year || day.month != month) continue;
      result.add(file.startsWith('/') ? file : '$dir/$file');
    }
    result.sort();
    return result;
  }

  /// Fragt (falls nötig) die Berechtigung und liefert den aktuellen Ort,
  /// oder `null`. Der Ort kommt vom Betriebssystem, es werden keine
  /// Online-Dienste befragt.
  /// Warum die letzte Ortung nichts geliefert hat (für die Anzeige im Wetter).
  static String locationStatus = '';

  /// Berechtigung für den Standort dauerhaft verweigert (nur noch über die System-Einstellungen).
  static bool locationBlocked = false;

  static Future<DiaryLocation?> captureLocation({int? maxAgeMinutes, bool gps = false}) async {
    locationStatus = '';
    locationBlocked = false;
    try {
      final status = await Permission.locationWhenInUse.request();
      if (!status.isGranted) {
        locationBlocked = status.isPermanentlyDenied || status.isDenied;
        locationStatus = 'Feder hat keine Standort-Berechtigung';
        return null;
      }
      final raw = await _channel
          .invokeMethod<Map<Object?, Object?>>('get', {'maxAgeMin': ?maxAgeMinutes, 'gps': gps})
          // Mit GPS dauert der dritte Versuch länger.
          .timeout(Duration(seconds: gps ? 40 : 15));
      if (raw == null) {
        locationStatus = 'Android lieferte keine aktuelle Position';
        return null;
      }
      return DiaryLocation.fromJson(raw.cast<String, dynamic>());
    } catch (e) {
      _log.warning('Ort nicht ermittelbar: $e');
      locationStatus = 'Fehler bei der Ortung';
      return null;
    }
  }

  /// Alle gespeicherten Orte mit ihrem Tag.
  static Future<List<(DateTime, DiaryLocation)>> allLocations() async => [
    for (final p in await allPlaces()) (p.day, p.location),
  ];

  /// Alle Einträge mit Ort (Pfad ohne Endung, Tag, Ort), nach Tag sortiert.
  static Future<List<({String path, DateTime day, DiaryLocation location})>> allPlaces() async {
    final dir = Directory('${FileManager.documentsDirectory}$root');
    if (!dir.existsSync()) return [];
    final found = <(String, DateTime)>[];
    await for (final entity in dir.list(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.ort')) continue;
      final path = entity.path.substring(FileManager.documentsDirectory.length, entity.path.length - 4);
      final day = dayFromName(baseName(path));
      if (day != null) found.add((path, day));
    }
    final result = <({String path, DateTime day, DiaryLocation location})>[];
    // In Päckchen lesen: Bei tausenden Einträgen sonst spürbar langsam.
    for (final group in chunks(found, 48)) {
      final locations = await Future.wait([for (final f in group) readLocation(f.$1)]);
      for (var i = 0; i < group.length; i++) {
        final loc = locations[i];
        if (loc != null) result.add((path: group[i].$1, day: group[i].$2, location: loc));
      }
    }
    result.sort((a, b) {
      final c = a.day.compareTo(b.day);
      return c != 0 ? c : a.path.compareTo(b.path);
    });
    return result;
  }


  // ---------------------------------------------------------------- Videos

  /// Videos liegen als `<Eintrag>.video1.mp4`, `.video2.mp4` … neben dem Eintrag.
  static String videoPath(String basePath, int n) => '$basePath.video$n.mp4';

  /// Nummer aus `…video3.mp4`, sonst null.
  static int? videoIndex(String fileName) {
    final m = RegExp(r'\.video(\d+)\.mp4$').firstMatch(fileName);
    return m == null ? null : int.tryParse(m.group(1)!);
  }

  static Directory _entryDir(String basePath) => Directory(
    '${FileManager.documentsDirectory}${basePath.substring(0, basePath.lastIndexOf('/'))}',
  );

  /// Videos eines Eintrags, nach Nummer sortiert.
  static List<File> videosOf(String basePath) {
    final dir = _entryDir(basePath);
    if (!dir.existsSync()) return const [];
    final name = baseName(basePath);
    final found = <(int, File)>[];
    for (final e in dir.listSync()) {
      if (e is! File) continue;
      final fn = e.path.substring(e.path.lastIndexOf('/') + 1);
      if (!fn.startsWith('$name.video')) continue;
      final n = videoIndex(fn);
      if (n != null && fn == '$name.video$n.mp4') found.add((n, e));
    }
    found.sort((a, b) => a.$1.compareTo(b.$1));
    return [for (final f in found) f.$2];
  }

  /// Übernimmt eine aufgenommene Datei als nächstes Video des Eintrags: Sie wird
  /// lokal verschlüsselt abgelegt, mit der Nextcloud abgeglichen und die Quelle gelöscht.
  static Future<File> addVideo(String basePath, File source) async {
    final used = [
      for (final f in videosOf(basePath)) ?videoIndex(f.path.substring(f.path.lastIndexOf('/') + 1)),
    ];
    final next = used.isEmpty ? 1 : used.reduce((a, b) => a > b ? a : b) + 1;
    final rel = videoPath(basePath, next);
    final bytes = await source.readAsBytes();
    if (bytes.isEmpty) throw const FileSystemException('Video ist leer');
    await FileManager.writeFile(rel, bytes, awaitWrite: true);
    try {
      await source.delete();
    } on FileSystemException catch (e) {
      _log.warning('Aufnahme-Zwischendatei nicht löschbar: $e');
    }
    return File('${FileManager.documentsDirectory}$rel');
  }

  /// Die Bytes eines Videos im Klartext (für die Wiedergabe) in eine Zwischendatei.
  /// Der Aufrufer löscht sie nach dem Abspielen wieder.
  static Future<File> decryptedCopy(File video) async {
    final bytes = await FileManager.readBytes(video);
    final dir = await getTemporaryDirectory();
    final out = File('${dir.path}/feder-video-${DateTime.now().microsecondsSinceEpoch}.mp4');
    await out.writeAsBytes(bytes, flush: true);
    return out;
  }

  /// Entfernt übrig gebliebene Klartext-Zwischendateien (z. B. nach einem Absturz).
  static Future<void> cleanTempVideos() async {
    try {
      final dir = await getTemporaryDirectory();
      for (final e in dir.listSync()) {
        if (e is File && e.path.contains('/feder-video-')) await e.delete();
      }
    } on Object catch (e) {
      _log.fine('Zwischendateien nicht aufgeräumt: $e');
    }
  }

  static Future<void> _moveVideos(String oldPath, String newPath) async {
    for (final f in videosOf(oldPath)) {
      final n = videoIndex(f.path.substring(f.path.lastIndexOf('/') + 1))!;
      await FileManager.moveFile(
        videoPath(oldPath, n),
        videoPath(newPath, n),
        alsoMoveAssets: false,
      );
    }
  }

  /// Videos und Sprachnotizen je Eintrag, zeitlich sortiert. Sprachnotizen gehören nur
  /// dazu, wenn sie zu diesem Eintrag aufgenommen wurden; Schnellaufnahmen (ohne Notiz)
  /// bleiben außen vor, sie liegen im Reiter „Sprachnotizen“ der Notizen.
  static Map<String, List<DiaryMedia>> mediaFor(List<String> entries, List<VoiceNote> voices) {
    final result = <String, List<DiaryMedia>>{for (final e in entries) e: <DiaryMedia>[]};
    final byName = <String, String>{for (final e in entries) baseName(e): e};
    for (final e in entries) {
      for (final f in videosOf(e)) {
        result[e]!.add(DiaryMedia.video(f, f.lastModifiedSync()));
      }
    }
    for (final v in voices) {
      final target = v.note.isEmpty ? null : byName[v.note];
      if (target != null) result[target]!.add(DiaryMedia.voice(v));
    }
    for (final l in result.values) {
      l.sort((a, b) => a.time.compareTo(b.time));
    }
    return result;
  }

  /// Videos und Sprachnotizen eines einzelnen Eintrags (für die Leiste im Editor).
  static Future<List<DiaryMedia>> mediaOfEntry(String path) async {
    final day = dayFromName(baseName(path));
    if (day == null) return const [];
    final entries = await entriesInMonth(day.year, day.month);
    if (!entries.contains(path)) entries.add(path);
    return mediaFor(entries, VoiceNotes.listAll())[path] ?? const [];
  }

  /// Alle Tagebuch-Einträge (Pfade ohne Endung) mit Datum, nach Datum und Name sortiert.
  static Future<List<String>> allEntries() async {
    final all = await FileManager.getAllFiles();
    final list = [
      for (final p in all)
        if (isDiaryPath(p) && dayFromName(baseName(p)) != null) p,
    ];
    list.sort((a, b) {
      final c = dayFromName(baseName(a))!.compareTo(dayFromName(baseName(b))!);
      return c != 0 ? c : a.compareTo(b);
    });
    return list;
  }

  /// Einträge vom selben Kalendertag wie [today] aus früheren Jahren, neueste zuerst.
  static List<String> onThisDay(List<String> entries, DateTime today) {
    final found = <(String, DateTime)>[
      for (final e in entries)
        if (dayFromName(baseName(e)) case final d? when d.month == today.month && d.day == today.day && d.year < today.year) (e, d),
    ]..sort((a, b) => b.$2.compareTo(a.$2));
    return [for (final f in found) f.$1];
  }

  /// Teilt [items] in Stücke zu höchstens [size] Elementen (für speichersparenden PDF-Export).
  static List<List<T>> chunks<T>(List<T> items, int size) => [
    for (var i = 0; i < items.length; i += size) items.sublist(i, i + size > items.length ? items.length : i + size),
  ];

  static String _locPath(String basePath) => '$basePath.ort';

  static Future<void> saveLocation(String basePath, DiaryLocation loc) async {
    if (FileManager.doesFileExist(_locPath(basePath))) return;
    await FileManager.writeFile(
      _locPath(basePath),
      utf8.encode(jsonEncode(loc.toJson())),
      awaitWrite: true,
    );
  }

  /// Überschreibt den Ort eines Eintrags (Ort nachtragen, Wetter ergänzen).
  static Future<void> updateLocation(String basePath, DiaryLocation loc) async {
    await FileManager.writeFile(
      _locPath(basePath),
      utf8.encode(jsonEncode(loc.toJson())),
      awaitWrite: true,
    );
  }

  static Future<DiaryLocation?> readLocation(String basePath) async {
    final path = _locPath(basePath);
    if (!FileManager.doesFileExist(path)) return null;
    try {
      final bytes = await FileManager.readBytes(FileManager.getFile(path));
      return DiaryLocation.fromJson(
        jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>,
      );
    } catch (e) {
      _log.warning('Ort nicht lesbar: $e');
      return null;
    }
  }

  /// Verschiebt einen Eintrag (samt Ort) auf [day] mit Beschriftung [rest].
  /// Gibt den neuen Pfad (ohne Endung) zurück.
  static Future<String> moveEntry(
    String oldPath,
    DateTime day,
    String rest,
  ) async {
    final target = pathForNamed(day, rest);
    if (target == oldPath) return oldPath;
    final moved = await FileManager.moveFile(
      oldPath + Editor.extension,
      target + Editor.extension,
    );
    final newPath = moved.substring(0, moved.lastIndexOf(Editor.extension));
    if (FileManager.doesFileExist(_locPath(oldPath))) {
      await FileManager.moveFile(_locPath(oldPath), _locPath(newPath));
    }
    await _moveVideos(oldPath, newPath);
    return newPath;
  }

  /// Löscht einen Eintrag samt Ort, Vorschau und Bildern.
  static Future<void> deleteEntry(String path) async {
    await FileManager.deleteFile(path + Editor.extension);
    if (FileManager.doesFileExist(_locPath(path))) {
      await FileManager.deleteFile(_locPath(path));
    }
    for (final f in videosOf(path)) {
      await deleteVideo(f);
    }
  }

  /// Löscht ein Video lokal und (beim nächsten Abgleich) auf dem Server.
  static Future<void> deleteVideo(File f) async {
    try {
      await FileManager.deleteFile(
        f.path.substring(FileManager.documentsDirectory.length),
        alsoDeleteAssets: false,
      );
    } on FileSystemException catch (e) {
      _log.warning('Video nicht löschbar: $e');
    }
  }

  /// Breite des Vorschaubilds einer Textseite (siehe Speichern im Editor). Fotos werden auf höchstens 360 verkleinert.
  static const pagePreviewWidth = 720;

  /// Ist das Vorschaubild mit dieser Breite ein Foto (und nicht die Textseite)?
  static bool isPhotoPreviewWidth(int width) => width > 0 && width != pagePreviewWidth;

  /// Das Foto des Eintrags für die Kalenderkachel: das Vorschaubild, wenn es ein Foto ist, sonst `null`.
  /// Erkennung an der Breite des Vorschaubilds, deshalb ohne neue Dateien und auch für alte Einträge.
  static Future<Uint8List?> calendarPhoto(String entry) async {
    try {
      final bytes = await FileManager.readFile('$entry${Editor.extension}.p');
      if (bytes == null || bytes.isEmpty) return null;
      final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
      try {
        final desc = await ui.ImageDescriptor.encoded(buffer);
        try {
          return isPhotoPreviewWidth(desc.width) ? bytes : null;
        } finally {
          desc.dispose();
        }
      } finally {
        buffer.dispose();
      }
    } on Object catch (e) {
      _log.info('Kalenderfoto nicht lesbar: $e');
      return null;
    }
  }

  /// Vorschaubild für die Tagebuchliste: das erste eingefügte Foto (Stempel zählen
  /// nicht), auf 360 Pixel Breite verkleinert, als PNG. Ohne Foto null.
  static Future<Uint8List?> photoPreview(EditorCoreInfo core) async {
    try {
      // Das erste Foto der Leiste (kleinste id) ist das Vorschaubild.
      final strip = <PngEditorImage>[
        for (final page in core.pages)
          for (final img in page.images)
            if (!img.stamp && img.inStrip && img is PngEditorImage) img,
      ]..sort((a, b) => a.id.compareTo(b.id));
      {
        for (final img in strip) {
          final p = img.imageProvider;
          _log.info('Foto-Vorschau: ${p.runtimeType}');
          final Uint8List bytes;
          if (p is MemoryImage) {
            bytes = p.bytes;
          } else if (p is FileImage) {
            bytes = await FileManager.readBytes(p.file);
          } else {
            continue;
          }
          if (bytes.isEmpty) continue;
          final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
          try {
            final desc = await ui.ImageDescriptor.encoded(buffer);
            try {
              final codec = await desc.instantiateCodec(targetWidth: desc.width > 360 ? 360 : desc.width);
              try {
                final image = (await codec.getNextFrame()).image;
                try {
                  final data = await image.toByteData(format: ui.ImageByteFormat.png);
                  return data?.buffer.asUint8List();
                } finally {
                  image.dispose();
                }
              } finally {
                codec.dispose();
              }
            } finally {
              desc.dispose();
            }
          } finally {
            buffer.dispose();
          }
        }
      }
    } on Object catch (e, st) {
      _log.warning('Foto-Vorschau fürs Tagebuch fehlgeschlagen: $e', e, st);
    }
    return null;
  }
}


