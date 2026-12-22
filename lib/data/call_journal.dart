import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:logging/logging.dart';
import 'package:saber/data/call_list.dart' show numberTail;
import 'package:saber/data/call_log.dart';
import 'package:saber/data/call_notes.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/pdf_library/pdf_state_sync.dart';
import 'package:saber/data/prefs.dart';

/// Feder: eigenes Anrufjournal (Version 1.57.1). Hält fest, wann welche Nummer angerufen hat oder
/// angerufen wurde (keine Tonaufnahme, keine Namen), ohne Obergrenze.
///
/// Je Gerät und Monat eine Datei `/_Anrufe/journal.<Gerät>.<JJJJ-MM>.json`. Jedes Gerät schreibt nur
/// seine eigenen Dateien (keine Schreibkonflikte); sie laufen durch den normalen, verschlüsselten Abgleich.
abstract class CallJournal {
  static final _log = Logger('CallJournal');

  static const dirName = '_Anrufe';
  static final _name = RegExp(r'^journal\.([A-Za-z0-9]+)\.(\d{4}-\d{2})\.json$');

  /// Derselbe Anruf, den zwei Geräte festhalten, erscheint nur einmal.
  static const duplicateWindowMs = 10000;

  /// Überlappung beim Nachlesen (lange Gespräche werden erst beim Auflegen eingetragen).
  static const overlap = Duration(days: 2);

  static Future<void>? _running;

  // ----------------------------------------------------------- Löschen je Kontakt
  //
  // Jedes Gerät schreibt nur eigene Dateien. Damit eine Löschung trotzdem überall gilt, legt es eine
  // Löschmarke ab (`loeschen.<Gerät>.json`: Nummern-Ende → Zeitpunkt). Alles bis dahin wird nirgends mehr
  // angezeigt, und jedes Gerät entfernt es beim nächsten Lauf aus seinen eigenen Dateien.

  static final _markName = RegExp(r'^loeschen\.[A-Za-z0-9]+\.json$');

  static bool isDeleted(String tail, int ms, Map<String, int> marks) => ms <= (marks[tail] ?? -1);

  static String encodeMarks(Map<String, int> marks) => jsonEncode({'v': 1, 'until': marks});

  static Map<String, int>? tryParseMarks(String text) {
    try {
      final j = jsonDecode(text);
      if (j is! Map || j['v'] != 1) return null;
      return {
        for (final e in (j['until'] as Map).entries)
          if (e.value is int) e.key as String: e.value as int,
      };
    } on Object {
      return null;
    }
  }

  /// Je Nummern-Ende gilt der späteste Zeitpunkt aller Geräte.
  static Map<String, int> mergeMarks(Iterable<Map<String, int>> all) {
    final out = <String, int>{};
    for (final m in all) {
      for (final e in m.entries) {
        if (e.value > (out[e.key] ?? -1)) out[e.key] = e.value;
      }
    }
    return out;
  }

  static List<CallEntry> _withoutDeleted(List<CallEntry> list, Map<String, int> marks) => [
    for (final e in list)
      if (!isDeleted(numberTail(e.number), e.date.millisecondsSinceEpoch, marks)) e,
  ];

  static Future<Map<String, int>?> _readMarks(String name) async {
    final bytes = await FileManager.readFile('/$dirName/$name');
    if (bytes == null || bytes.isEmpty) return null;
    return tryParseMarks(utf8.decode(bytes, allowMalformed: true));
  }

  /// Löschmarken aller Geräte.
  static Future<Map<String, int>> deletions() async {
    final all = <Map<String, int>>[];
    for (final n in await _files(_markName)) {
      try {
        all.add(await _readMarks(n) ?? const {});
      } on Object catch (e) {
        _log.warning('Löschmarke $n nicht lesbar: $e');
      }
    }
    return mergeMarks(all);
  }

  /// Alle bisherigen Telefonate mit diesen Nummern-Enden löschen: Journal und Verknüpfungen zu Notizen.
  /// Die Notizseiten selbst und die Android-Anrufliste bleiben. Spätere Anrufe werden wieder festgehalten.
  static Future<void> delete(List<String> tails, {DateTime? now}) async {
    while (_running != null) {
      await _running;
    }
    final done = _delete(tails, (now ?? DateTime.now()).millisecondsSinceEpoch);
    _running = done.then((_) {}, onError: (_) {}).whenComplete(() => _running = null);
    await done;
  }

  static Future<void> _delete(List<String> tails, int until) async {
    await stows.pdfDeviceId.waitUntilRead();
    final me = PdfStateSync.deviceId;
    final name = 'loeschen.$me.json';
    final path = '/$dirName/$name';
    final old = FileManager.getFile(path).existsSync() ? await _readMarks(name) : const <String, int>{};
    // Eine vorhandene, aber unlesbare Datei nie überschreiben.
    if (old == null) throw StateError('Löschmarke nicht lesbar');
    final mine = mergeMarks([old, {for (final t in tails) t: until}]);
    await FileManager.writeFile(path, utf8.encode(encodeMarks(mine)), awaitWrite: true);
    await _purge(me);
  }

  /// Gelöschtes aus den eigenen Dateien dieses Geräts entfernen.
  static Future<void> _purge(String me) async {
    final marks = await deletions();
    if (marks.isEmpty) return;
    for (final n in await _files(_name)) {
      if (_name.firstMatch(n)!.group(1) != me) continue;
      final entries = await _read(n);
      if (entries == null) continue;
      final kept = _withoutDeleted(entries, marks);
      if (kept.length != entries.length) await FileManager.writeFile('/$dirName/$n', utf8.encode(encode(kept)), awaitWrite: true);
    }
    await CallNotes.removeDeleted((tail, ms) => isDeleted(tail, ms, marks));
  }

  static String monthOf(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}';

  static Map<String, Object?> _toJson(CallEntry e) => {'n': e.number, 't': e.date.millisecondsSinceEpoch, 'y': e.type, 'd': e.duration};

  static String encode(List<CallEntry> entries) => jsonEncode({'v': 1, 'calls': [for (final e in entries) _toJson(e)]});

  static List<CallEntry>? tryParse(String text) {
    try {
      final j = jsonDecode(text);
      if (j is! Map || j['v'] != 1) return null;
      return [
        for (final c in j['calls'] as List)
          if (c is Map && c['t'] is int && c['n'] is String)
            CallEntry(
              number: c['n'] as String,
              type: (c['y'] as int?) ?? 0,
              date: DateTime.fromMillisecondsSinceEpoch(c['t'] as int),
              duration: (c['d'] as int?) ?? 0,
            ),
      ];
    } on Object {
      return null;
    }
  }

  /// Fügt [fresh] in [old] ein (gleiche Nummer und Zeit = derselbe Eintrag, der neue Stand gilt), nach Zeit sortiert.
  /// Anrufe ohne Nummer lassen sich keinem Kontakt zuordnen und werden nicht gespeichert.
  static List<CallEntry> mergeEntries(List<CallEntry> old, List<CallEntry> fresh) {
    final map = <String, CallEntry>{
      for (final e in [...old, ...fresh])
        if (numberTail(e.number).isNotEmpty) '${numberTail(e.number)}@${e.date.millisecondsSinceEpoch}': e,
    };
    return map.values.toList()..sort((a, b) => a.date.compareTo(b.date));
  }

  /// Aus den Dateien mehrerer Geräte: nur die Nummern-Enden [tails], Doppelte entfernt.
  static List<CallEntry> select(Iterable<CallEntry> all, Set<String> tails) {
    final hits = [
      for (final e in all)
        if (tails.contains(numberTail(e.number))) e,
    ]..sort((a, b) => a.date.compareTo(b.date));
    final out = <CallEntry>[];
    final last = <String, int>{};
    for (final e in hits) {
      final tail = numberTail(e.number);
      final t = e.date.millisecondsSinceEpoch;
      final before = last[tail];
      if (before != null && t - before <= duplicateWindowMs) continue;
      last[tail] = t;
      out.add(e);
    }
    return out;
  }

  static Future<List<String>> _files(RegExp pattern) async {
    final dir = Directory('${FileManager.documentsDirectory}/$dirName');
    if (!dir.existsSync()) return const [];
    return [
      await for (final f in dir.list())
        if (f is File && pattern.hasMatch(f.path.split(Platform.pathSeparator).last)) f.path.split(Platform.pathSeparator).last,
    ];
  }

  static Future<List<CallEntry>?> _read(String name) async {
    final bytes = await FileManager.readFile('/$dirName/$name');
    if (bytes == null || bytes.isEmpty) return null;
    return tryParse(utf8.decode(bytes, allowMalformed: true));
  }

  /// Neue Einträge der Android-Anrufliste übernehmen. Ohne Berechtigung (oder ohne Telefon) passiert nichts.
  /// Mehrfache Aufrufe laufen nicht nebeneinander.
  static Future<void> capture() => _running ??= _capture().whenComplete(() => _running = null);

  static Future<void> _capture() async {
    try {
      await stows.pdfDeviceId.waitUntilRead();
      final me = PdfStateSync.deviceId;
      // Löschungen anderer Geräte auch ohne Anrufliste (Tablet) nachvollziehen.
      await _purge(me);
      if (!await CallLogReader.hasPermission()) return;
      final own = [
        for (final n in await _files(_name))
          if (_name.firstMatch(n)!.group(1) == me) n,
      ]..sort();
      var since = 0; // Beim ersten Mal die ganze Anrufliste übernehmen.
      for (final n in own.reversed) {
        final entries = await _read(n);
        if (entries != null && entries.isNotEmpty) {
          since = entries.last.date.millisecondsSinceEpoch - overlap.inMilliseconds;
          break;
        }
      }
      // Gelöschtes nicht aus der Android-Anrufliste zurückholen.
      await store(_withoutDeleted(await CallLogReader.since(since), await deletions()), me);
    } on Object catch (e) {
      _log.warning('Anrufjournal nicht aktualisiert: $e');
    }
  }

  /// Einträge in die Monatsdateien dieses Geräts schreiben (nur geänderte Dateien).
  @visibleForTesting
  static Future<void> store(List<CallEntry> fresh, String device) async {
    final months = <String, List<CallEntry>>{};
    for (final e in fresh) {
      (months[monthOf(e.date)] ??= []).add(e);
    }
    for (final m in months.entries) {
      final name = 'journal.$device.${m.key}.json';
      final path = '/$dirName/$name';
      final exists = FileManager.getFile(path).existsSync();
      final old = exists ? await _read(name) : const <CallEntry>[];
      // Eine vorhandene, aber unlesbare Datei nie überschreiben.
      if (old == null) continue;
      final text = encode(mergeEntries(old, m.value));
      if (exists && text == encode(mergeEntries(old, const []))) continue;
      if (!exists && mergeEntries(const [], m.value).isEmpty) continue;
      await FileManager.writeFile(path, utf8.encode(text), awaitWrite: true);
    }
  }

  /// Alle festgehaltenen Anrufe aller Geräte zu den Nummern-Enden [tails].
  static Future<List<CallEntry>> forTails(List<String> tails) async {
    final all = <CallEntry>[];
    for (final n in await _files(_name)) {
      try {
        all.addAll(await _read(n) ?? const []);
      } on Object catch (e) {
        _log.warning('Anrufjournal $n nicht lesbar: $e');
      }
    }
    return select(_withoutDeleted(all, await deletions()), tails.toSet());
  }
}
