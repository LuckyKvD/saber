import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:archive/archive_io.dart';
import 'package:bson/bson.dart';
import 'package:flutter/painting.dart' show BoxFit, Rect, Size;
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;
import 'package:logging/logging.dart';
import 'package:path_provider/path_provider.dart';
import 'package:saber/components/canvas/image/editor_image.dart';
import 'package:saber/data/diary.dart';
import 'package:saber/data/editor/editor_core_info.dart';
import 'package:saber/data/editor/page.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/data/voice_notes.dart';
import 'package:saber/pages/editor/editor.dart';
import 'package:sbn/canvas_background_pattern.dart';

/// Ein Eintrag aus einem Diarium-Export (JSON).
class DiariumEntry {
  const DiariumEntry({
    required this.key,
    required this.date,
    this.heading = '',
    this.html = '',
    this.lat,
    this.lon,
    this.tmin,
    this.tmax,
    this.sun = '',
    this.lunar = '',
    this.attachments = const [],
  });

  /// Zeitstempel aus dem Export; erkennt den Eintrag beim Fortsetzen wieder.
  final String key;
  final DateTime date;
  final String heading, html, sun, lunar;
  final double? lat, lon, tmin, tmax;
  final List<String> attachments;

  static DiariumEntry? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final key = raw['date'];
    if (key is! String || key.length < 10) return null;
    // Dart kennt höchstens sechs Nachkommastellen, der Export hat sieben.
    final date = DateTime.tryParse(key.replaceFirstMapped(RegExp(r'(\.\d{6})\d+'), (m) => m[1]!));
    if (date == null) return null;
    double? lat, lon;
    final loc = raw['location'];
    if (loc is List && loc.length >= 2 && loc[0] is num && loc[1] is num) {
      final a = (loc[0] as num).toDouble(), o = (loc[1] as num).toDouble();
      if (a.abs() <= 90 && o.abs() <= 180 && !(a == 0 && o == 0)) {
        lat = a;
        lon = o;
      }
    }
    double? tmin, tmax;
    final w = raw['weather'];
    if (w is String) {
      final temps = [for (final m in RegExp(r'-?\d+(?:[.,]\d+)?').allMatches(w)) double.parse(m[0]!.replaceAll(',', '.'))];
      if (temps.isNotEmpty) {
        tmin = temps.reduce(min);
        tmax = temps.reduce(max);
      }
    }
    String text(Object? v) => v is String ? v.trim() : '';
    return DiariumEntry(
      key: key,
      date: date,
      heading: text(raw['heading']),
      html: text(raw['html']),
      lat: lat,
      lon: lon,
      tmin: tmin,
      tmax: tmax,
      sun: text(raw['sun']),
      lunar: text(raw['lunar']),
      attachments: [
        for (final a in (raw['attachments'] is List ? raw['attachments'] as List : const [])) if (a is String) a.replaceAll('\\', '/'),
      ],
    );
  }
}

enum DiariumMedia { photo, video, audio, other }

DiariumMedia diariumMediaOf(String name) {
  final dot = name.lastIndexOf('.');
  final ext = dot < 0 ? '' : name.substring(dot + 1).toLowerCase();
  if (const {'jpg', 'jpeg', 'png', 'gif', 'webp', 'bmp', 'heic', 'heif'}.contains(ext)) return .photo;
  if (const {'mp4', 'mov', 'm4v', '3gp'}.contains(ext)) return .video;
  if (const {'m4a', 'aac', 'mp3', 'wav', 'ogg', 'opus', 'amr'}.contains(ext)) return .audio;
  return .other;
}

/// Wandelt Überschrift, HTML-Text und Fußzeilen in Seiten mit Quill-Deltas.
abstract final class DiariumText {
  static const charsPerLine = 52;
  static const linesPerPage = 26;

  static List<List<Map<String, dynamic>>> pages(String heading, String html, List<String> footer) {
    final blocks = <_Block>[
      if (heading.isNotEmpty) _Block([(heading, const {})], const {'header': 2}),
      ..._parse(html),
    ];
    while (blocks.isNotEmpty && blocks.last.isBlank) {
      blocks.removeLast();
    }
    if (footer.isNotEmpty) {
      if (blocks.isNotEmpty) blocks.add(_Block(const [], const {}));
      for (final line in footer) {
        blocks.add(_Block([(line, const {'italic': true})], const {}));
      }
    }
    final pages = <List<Map<String, dynamic>>>[];
    var ops = <Map<String, dynamic>>[];
    var used = 0;
    void flush() {
      if (ops.isNotEmpty) pages.add(ops);
      ops = [];
      used = 0;
    }

    for (final block in blocks.expand((b) => b.split(charsPerLine * linesPerPage ~/ 2))) {
      final need = block.lines(charsPerLine);
      if (used + need > linesPerPage) flush();
      used += need;
      for (final (text, attrs) in block.spans) {
        ops.add({'insert': text, if (attrs.isNotEmpty) 'attributes': attrs});
      }
      ops.add({'insert': '\n', if (block.attrs.isNotEmpty) 'attributes': block.attrs});
    }
    flush();
    return pages;
  }

  static List<_Block> _parse(String html) {
    if (html.isEmpty) return [];
    final out = <_Block>[];
    var spans = <(String, Map<String, dynamic>)>[];

    void close(Map<String, dynamic> attrs, {bool keepEmpty = false}) {
      if (spans.isNotEmpty || keepEmpty) out.add(_Block(spans, attrs));
      spans = [];
    }

    void walk(dom.Node node, Map<String, dynamic> inline, Map<String, dynamic> block) {
      if (node is dom.Text) {
        final t = node.text.replaceAll(RegExp(r'[ \t\r\n]+'), ' ');
        if (t.isEmpty || (t == ' ' && spans.isEmpty)) return;
        spans.add((t, inline));
        return;
      }
      if (node is! dom.Element) return;
      final tag = node.localName;
      if (tag == 'br') {
        close(block, keepEmpty: true);
        return;
      }
      if (tag == 'script' || tag == 'style') return;
      final href = node.attributes['href'];
      final next = <String, dynamic>{
        ...inline,
        if (tag == 'b' || tag == 'strong') 'bold': true,
        if (tag == 'i' || tag == 'em') 'italic': true,
        if (tag == 'u') 'underline': true,
        if (tag == 's' || tag == 'strike' || tag == 'del') 'strike': true,
        if (tag == 'a' && href != null && href.isNotEmpty) 'link': href,
      };
      final blockAttrs = switch (tag) {
        'h1' => <String, dynamic>{'header': 1},
        'h2' => <String, dynamic>{'header': 2},
        'h3' || 'h4' || 'h5' || 'h6' => <String, dynamic>{'header': 3},
        'li' => <String, dynamic>{'list': node.parent?.localName == 'ol' ? 'ordered' : 'bullet'},
        'blockquote' => <String, dynamic>{'blockquote': true},
        'p' || 'div' || 'ul' || 'ol' || 'tr' => block,
        _ => null,
      };
      if (blockAttrs == null) {
        for (final c in node.nodes) {
          walk(c, next, block);
        }
        return;
      }
      close(block);
      final before = out.length;
      for (final c in node.nodes) {
        walk(c, next, blockAttrs);
      }
      // Ein leerer Absatz ist eine Leerzeile.
      close(blockAttrs, keepEmpty: tag == 'p' && out.length == before);
    }

    final body = html_parser.parse(html).body;
    for (final n in body?.nodes ?? const <dom.Node>[]) {
      walk(n, const {}, const {});
    }
    close(const {});
    return out;
  }
}

class _Block {
  _Block(this.spans, this.attrs);

  final List<(String, Map<String, dynamic>)> spans;
  final Map<String, dynamic> attrs;

  int get length => spans.fold(0, (n, s) => n + s.$1.length);
  bool get isBlank => spans.every((s) => s.$1.trim().isEmpty);
  int lines(int perLine) => max(1, (length / perLine).ceil()) * (attrs.containsKey('header') ? 2 : 1);

  /// Sehr lange Absätze an Wortgrenzen teilen, damit sie auf mehrere Seiten passen.
  Iterable<_Block> split(int maxChars) sync* {
    if (length <= maxChars) {
      yield this;
      return;
    }
    var part = <(String, Map<String, dynamic>)>[];
    var count = 0;
    for (var (text, a) in spans) {
      while (count + text.length > maxChars) {
        final room = maxChars - count;
        var cut = text.lastIndexOf(' ', room);
        if (cut <= 0) cut = count == 0 ? room : 0;
        if (cut > 0) part.add((text.substring(0, cut), a));
        text = text.substring(cut).trimLeft();
        yield _Block(part, attrs);
        part = [];
        count = 0;
      }
      if (text.isNotEmpty) part.add((text, a));
      count += text.length;
    }
    if (part.isNotEmpty) yield _Block(part, attrs);
  }
}

/// Ein geöffneter Export: ZIP mit einer JSON-Datei und dem Ordner `media`.
/// Gelesen wird stückweise, nie die ganze Datei auf einmal.
class DiariumArchive {
  DiariumArchive._(this._input, this.entries, this._files, this.unreadable);

  final InputFileStream _input;

  /// Einträge, älteste zuerst.
  final List<DiariumEntry> entries;
  final Map<String, ArchiveFile> _files;

  /// Datensätze im JSON ohne lesbares Datum.
  final int unreadable;

  static Future<DiariumArchive> open(String zipPath) async {
    final input = InputFileStream(zipPath);
    try {
      final archive = ZipDecoder().decodeStream(input);
      final files = <String, ArchiveFile>{
        for (final f in archive.files)
          if (f.isFile) f.name.replaceAll('\\', '/'): f,
      };
      final jsons = files.keys.where((n) => n.toLowerCase().endsWith('.json') && !n.contains('media/')).toList()..sort();
      if (jsons.isEmpty) throw const FormatException('Keine JSON-Datei in der ZIP-Datei gefunden.');
      final entries = <DiariumEntry>[];
      var unreadable = 0;
      for (final name in jsons) {
        var text = utf8.decode(files[name]!.content as List<int>);
        files[name]!.clear();
        if (text.startsWith('\uFEFF')) text = text.substring(1);
        final raw = jsonDecode(text);
        if (raw is! List) throw const FormatException('Die JSON-Datei ist keine Liste von Einträgen.');
        for (final r in raw) {
          final e = DiariumEntry.fromJson(r);
          e == null ? unreadable++ : entries.add(e);
        }
      }
      entries.sort((a, b) => a.date.compareTo(b.date));
      return DiariumArchive._(input, entries, files, unreadable);
    } on Object {
      await input.close();
      rethrow;
    }
  }

  int sizeOf(String name) => _files[name]?.size ?? 0;
  bool has(String name) => _files.containsKey(name);

  Uint8List read(String name) {
    final f = _files[name]!;
    final bytes = Uint8List.fromList(f.content as List<int>);
    f.clear();
    return bytes;
  }

  Future<void> close() => _input.close();
}

/// Überblick vor dem Import.
class DiariumSummary {
  int entries = 0, photos = 0, videos = 0, audios = 0, places = 0, skipped = 0, missing = 0, tooBig = 0, bytes = 0;
  DateTime? first, last;

  static DiariumSummary of(DiariumArchive archive, Iterable<DiariumEntry> entries) {
    final s = DiariumSummary();
    for (final e in entries) {
      s.entries++;
      s.first ??= e.date;
      s.last = e.date;
      if (e.lat != null) s.places++;
      for (final a in e.attachments) {
        final kind = diariumMediaOf(a);
        if (kind == .other) {
          s.skipped++;
        } else if (!archive.has(a)) {
          s.missing++;
        } else if (archive.sizeOf(a) > DiaryImport.maxFileBytes) {
          s.tooBig++;
        } else {
          s.bytes += archive.sizeOf(a);
          switch (kind) {
            case .photo:
              s.photos++;
            case .video:
              s.videos++;
            case .audio:
              s.audios++;
            case .other:
          }
        }
      }
    }
    return s;
  }
}

class DiaryImportResult {
  int imported = 0, already = 0, failed = 0;
  bool cancelled = false;

  /// Meldungen ohne Inhalte, nur Datum und Fehlerart.
  final problems = <String>[];
}

/// Merkt sich, welcher Eintrag wohin importiert wurde. `B` = begonnen, `F` = fertig.
/// So lässt sich ein abgebrochener Import ohne Doppelte fortsetzen.
class DiaryImportLog {
  DiaryImportLog(this.file);

  final File file;
  final done = <String, String>{};
  final begun = <String, String>{};

  static Future<DiaryImportLog> standard() async {
    final dir = await getApplicationSupportDirectory();
    return DiaryImportLog(File('${dir.path}/feder-diarium-import.log'));
  }

  Future<void> load() async {
    if (!file.existsSync()) return;
    for (final line in await file.readAsLines()) {
      final parts = line.split('\t');
      if (parts.length != 3) continue;
      (parts[0] == 'F' ? done : begun)[parts[1]] = parts[2];
    }
  }

  Future<void> add(String state, String key, String path) async {
    (state == 'F' ? done : begun)[key] = path;
    await file.writeAsString('$state\t$key\t$path\n', mode: FileMode.append, flush: true);
  }
}

abstract final class DiaryImport {
  static final _log = Logger('DiaryImport');

  /// Größere Anhänge werden nicht geladen (sie müssten ganz in den Speicher).
  static const maxFileBytes = 400 * 1024 * 1024;

  /// Wettercode „unbekannt“: Der Export liefert nur Temperaturen.
  static const noWeatherCode = -1;

  static String _two(int n) => n.toString().padLeft(2, '0');

  static List<String> _footer(DiariumEntry e) {
    final temps = e.tmin == null ? '' : ' · ${e.tmin!.round()}° bis ${e.tmax!.round()}°';
    return [
      '${_two(e.date.hour)}:${_two(e.date.minute)} Uhr$temps',
      if (e.sun.isNotEmpty) e.sun.replaceAll(RegExp(r'\s+'), ' '),
      if (e.lunar.isNotEmpty) e.lunar,
    ];
  }

  static bool _taken(String path) => FileManager.doesFileExist('$path${Editor.extension}');

  /// Freier Pfad für den Tag: Vorhandene Einträge werden nie überschrieben.
  static String _freePath(DateTime day, Set<String> reserved) {
    var path = Diary.pathFor(day);
    for (var n = 2; _taken(path) || reserved.contains(path); n++) {
      path = Diary.pathForNamed(day, ' $n');
    }
    return path;
  }

  static Future<void> _write(String path, List<int> bytes, DateTime when) => FileManager.writeFile(
    path,
    bytes,
    awaitWrite: true,
    // Der nächste Abgleich findet die Dateien selbst; tausende Einzelaufträge wären zu viel.
    alsoUpload: false,
    recent: false,
    lastModified: when,
  );

  static Future<DiaryImportResult> run(
    DiariumArchive archive,
    DiaryImportLog log, {
    int? year,
    bool Function()? cancelled,
    void Function(int done, int total)? onProgress,
  }) async {
    final result = DiaryImportResult();
    await log.load();
    final list = [for (final e in archive.entries) if (year == null || e.date.year == year) e];
    final seen = <String, int>{};
    final reserved = <String>{...log.begun.values};
    for (var i = 0; i < list.length; i++) {
      if (cancelled?.call() ?? false) {
        result.cancelled = true;
        break;
      }
      final entry = list[i];
      // Zwei Einträge mit demselben Zeitstempel bekommen eigene Schlüssel.
      final n = seen.update(entry.key, (v) => v + 1, ifAbsent: () => 0);
      final key = n == 0 ? entry.key : '${entry.key}#$n';
      final finished = log.done[key];
      if (finished != null && _taken(finished)) {
        result.already++;
      } else {
        try {
          // Angefangenen Eintrag an derselben Stelle vervollständigen, aber nie eine
          // inzwischen belegte Stelle überschreiben.
          final started = finished == null ? log.begun[key] : null;
          final path = started != null && !_taken(started) ? started : _freePath(entry.date, reserved);
          reserved.add(path);
          await log.add('B', key, path);
          await _importEntry(archive, entry, path, result.problems);
          await log.add('F', key, path);
          result.imported++;
        } on Object catch (e, st) {
          _log.warning('Eintrag nicht importiert (${e.runtimeType})', e, st);
          result.failed++;
          result.problems.add('${_two(entry.date.day)}.${_two(entry.date.month)}.${entry.date.year}: ${e.runtimeType}');
        }
      }
      onProgress?.call(i + 1, list.length);
      // Der Oberfläche Luft lassen.
      await Future<void>.delayed(Duration.zero);
    }
    return result;
  }

  static Future<Size> _imageSize(Uint8List bytes) async {
    try {
      final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
      try {
        final d = await ui.ImageDescriptor.encoded(buffer);
        try {
          if (d.width <= 0 || d.height <= 0) return const Size(1000, 1000);
          return Size(d.width.toDouble(), d.height.toDouble());
        } finally {
          d.dispose();
        }
      } finally {
        buffer.dispose();
      }
    } on Object {
      return const Size(1000, 1000);
    }
  }

  /// Kleines Vorschaubild für den Kalender (höchstens 360 Punkte breit).
  static Future<Uint8List?> _preview(Uint8List bytes) async {
    try {
      final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
      try {
        final d = await ui.ImageDescriptor.encoded(buffer);
        try {
          final codec = await d.instantiateCodec(targetWidth: min(d.width, 360));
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
          d.dispose();
        }
      } finally {
        buffer.dispose();
      }
    } on Object {
      return null;
    }
  }

  static Future<void> _importEntry(
    DiariumArchive archive,
    DiariumEntry entry,
    String path,
    List<String> problems,
  ) async {
    final file = '$path${Editor.extension}';
    final usable = [
      for (final a in entry.attachments)
        if (archive.has(a) && archive.sizeOf(a) <= maxFileBytes) a,
    ];
    final textPages = DiariumText.pages(entry.heading, entry.html, _footer(entry));
    const size = EditorPage.defaultSize;

    // Fotos: unverändert als Anhänge der Notiz, angezeigt in der Fotoleiste der ersten Seite.
    final images = <Map<String, dynamic>>[];
    Uint8List? preview;
    for (final a in usable.where((a) => diariumMediaOf(a) == .photo)) {
      final bytes = archive.read(a);
      if (bytes.isEmpty) continue;
      final slot = images.length;
      final natural = await _imageSize(bytes);
      final Rect rect = EditorImage.stripRect(slot, size, natural);
      final ext = a.substring(a.lastIndexOf('.')).toLowerCase();
      await _write('$file.$slot', bytes, entry.date);
      preview ??= await _preview(bytes);
      images.add({
        'id': slot + 1,
        'e': ext,
        'i': 0,
        'sr': 1,
        'v': false,
        'f': BoxFit.contain.index,
        'x': rect.left,
        'y': rect.top,
        'w': rect.width,
        'h': rect.height,
        'sw': natural.width,
        'sh': natural.height,
        'nw': natural.width,
        'nh': natural.height,
        'a': slot,
      });
    }

    final pageCount = max(1, textPages.length);
    final json = <String, dynamic>{
      'v': EditorCoreInfo.sbnVersion,
      'ni': images.length + 1,
      'b': null,
      'p': CanvasBackgroundPattern.none.name,
      'l': stows.lastLineHeight.value,
      'lt': stows.lastLineThickness.value,
      'z': [
        for (var p = 0; p < pageCount; p++)
          <String, dynamic>{
            'w': size.width,
            'h': size.height,
            if (p < textPages.length) 'q': textPages[p],
            if (p == 0 && images.isNotEmpty) 'i': images,
          },
      ],
      'c': 0,
    };

    if (entry.lat != null) {
      final wx = entry.tmin == null ? null : DiaryWeather(code: noWeatherCode, tmin: entry.tmin!, tmax: entry.tmax!);
      final loc = DiaryLocation(lat: entry.lat!, lon: entry.lon!, weather: wx);
      await _write('$path.ort', utf8.encode(jsonEncode(loc.toJson())), entry.date);
    }

    var video = 0, audio = 0;
    for (final a in usable) {
      switch (diariumMediaOf(a)) {
        case .video:
          final bytes = archive.read(a);
          if (bytes.isNotEmpty) await _write(Diary.videoPath(path, ++video), bytes, entry.date);
        case .audio:
          final bytes = archive.read(a);
          if (bytes.isEmpty) continue;
          final stamp = entry.date.add(Duration(seconds: audio++));
          final name = VoiceNotes.fileName(stamp, noteName: Diary.baseName(path));
          await _write('${VoiceNotes.root}/$name', bytes, stamp);
        case .photo:
        case .other:
      }
    }

    if (preview != null) await _write('$file.p', preview, entry.date);
    // Die Notiz zuletzt: Erst dann erscheint der Eintrag im Kalender.
    await _write(file, BsonCodec.serialize(json).byteList, entry.date);
  }
}
