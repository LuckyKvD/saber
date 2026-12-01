import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:logging/logging.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:saber/data/pdf_lab/pdf_append.dart';
import 'package:saber/data/pdf_lab/pdf_fd_reader.dart';
import 'package:saber/data/pdf_lab/pdf_lab_native.dart';
import 'package:saber/data/pdf_library/pdf_library.dart';
import 'package:saber/data/pdf_library/pdf_perf_log.dart';

class PdfSaveException implements Exception {
  PdfSaveException(this.message);
  final String message;
  @override
  String toString() => message;
}

class PdfSaveResult {
  const PdfSaveResult(this.size, this.modified, this.count);
  final int size;
  final int modified;
  final int count;
}

/// Sicheres Speichern von Anmerkungen ins Original-PDF (Phase 2).
///
/// Kette: (1) Konfliktprüfung: Größe und Änderungszeit müssen dem Stand beim
/// Öffnen entsprechen. (2) Update-Revision im Speicher bauen (Original bleibt
/// unberührt, verschlüsselte oder ungewöhnliche Dateien werden abgelehnt).
/// (3) Journal schreiben. (4) Nur anhängen (`wa`). (5) Prüfen: Größe und
/// angehängte Bytes. (6) Bei jedem Fehler auf die alte Größe zurückkürzen;
/// weil nur angehängt wird, ist das Original danach wieder bitgleich.
/// (7) Journal löschen. Ein beim Start gefundenes Journal wird nachgeholt.
abstract class PdfAnnotSaver {
  static final _log = Logger('PdfAnnotSaver');

  static Future<File> _journal() async {
    final dir = Directory(p.join((await getApplicationSupportDirectory()).path, 'pdf_library'));
    await dir.create(recursive: true);
    return File(p.join(dir.path, 'save-journal.json'));
  }

  static int _hash(Uint8List b) {
    var h = 0x811c9dc5;
    for (final x in b) {
      h = ((h ^ x) * 0x01000193) & 0xffffffff;
    }
    return h;
  }

  static Future<bool> _tailMatches(String uri, int orig, int len, int hash) async {
    final fd = await PdfLabNative.openFd(uri);
    try {
      return _hash(PdfFdReader(fd).bytesAt(orig, len)) == hash;
    } finally {
      await PdfLabNative.closeFd(fd);
    }
  }

  /// Beim App-Start: unterbrochene Speicherung abschließen oder zurückrollen.
  /// Gibt eine Meldung zurück, wenn etwas repariert wurde.
  static Future<String?> recover() async {
    final jf = await _journal();
    if (!jf.existsSync()) return null;
    try {
      final j = jsonDecode(await jf.readAsString()) as Map<String, Object?>;
      final uri = j['uri']! as String;
      final orig = (j['orig']! as num).toInt();
      final tail = (j['tail']! as num).toInt();
      final hash = (j['hash']! as num).toInt();
      final st = await PdfLabNative.stat(uri);
      String? msg;
      if (st.size == orig) {
        msg = null;
      } else if (st.size == orig + tail && await _tailMatches(uri, orig, tail, hash)) {
        msg = null; // vollständig geschrieben
      } else if (st.size > orig && st.size <= orig + tail) {
        await PdfLabNative.truncate(uri, orig);
        msg = 'Unterbrochene Speicherung in ${j['name']} zurückgerollt.';
      } else {
        msg = 'Journal zu ${j['name']} passt nicht zur Datei; nichts verändert.';
      }
      await jf.delete();
      if (msg != null) PdfPerfLog.add('Speichern: $msg');
      return msg;
    } on Object catch (e) {
      _log.warning('Journal nicht auswertbar: $e');
      PdfPerfLog.add('Speichern: Journal nicht auswertbar ($e)');
      return null;
    }
  }

  /// Hängt [specs] an [book] an. [expectedSize]/[expectedModified]: Stand beim Öffnen.
  /// Liest die von Feder gespeicherten Striche der Seite [page] (ab 0) und deren Seitendrehung.
  static Future<(List<PdfStoredStroke>, int)> loadStrokes(PdfBook book, int page) async {
    final st = await PdfLabNative.stat(book.uri);
    final fd = await PdfLabNative.openFd(book.uri);
    try {
      return PdfAppender.readStrokes(st.size, PdfFdReader(fd).read, page);
    } on PdfAppendError catch (e) {
      throw PdfSaveException(e.message);
    } finally {
      await PdfLabNative.closeFd(fd);
    }
  }

  static Future<PdfSaveResult> save(
    PdfBook book,
    int expectedSize,
    int expectedModified,
    List<PdfAnnotSpec> specs, {
    Map<int, Set<int>>? remove,
    Map<int, int>? rotate,
  }) async {
    if (specs.isEmpty && (remove == null || remove.values.every((e) => e.isEmpty)) && (rotate == null || rotate.isEmpty)) {
      throw PdfSaveException('Nichts zu speichern.');
    }
    final sw = Stopwatch()..start();
    final st = await PdfLabNative.stat(book.uri);
    if (!st.canWrite) throw PdfSaveException('Die Datei ist schreibgeschützt.');
    if (st.size != expectedSize || st.modified != expectedModified) {
      throw PdfSaveException(
        'Die Datei wurde seit dem Öffnen von außen verändert (z. B. durch die Synchronisation). '
        'Nichts wurde gespeichert. Schließe das PDF und öffne es neu.',
      );
    }
    final PdfUpdate upd;
    final fd = await PdfLabNative.openFd(book.uri);
    try {
      upd = PdfAppender.buildSparse(st.size, PdfFdReader(fd).read, (_, _) => specs, remove: remove, rotate: rotate);
    } on PdfAppendError catch (e) {
      throw PdfSaveException('Dieses PDF lässt sich nicht sicher ergänzen (${e.message}). Es bleibt unverändert.');
    } finally {
      await PdfLabNative.closeFd(fd);
    }
    final tail = upd.tail;
    final hash = _hash(tail);
    final jf = await _journal();
    await jf.writeAsString(
      jsonEncode({'uri': book.uri, 'name': book.fileName, 'orig': st.size, 'tail': tail.length, 'hash': hash}),
      flush: true,
    );
    try {
      final after = await PdfLabNative.write(book.uri, tail, mode: 'wa');
      if (after.size != st.size + tail.length) {
        throw PdfSaveException('Größe nach dem Schreiben stimmt nicht (${after.size} statt ${st.size + tail.length}).');
      }
      if (!await _tailMatches(book.uri, st.size, tail.length, hash)) {
        throw PdfSaveException('Die geschriebenen Bytes stimmen nicht mit den geplanten überein.');
      }
      await jf.delete();
      PdfPerfLog.add('Speichern: ${specs.length} neu, ${remove?.values.fold<int>(0, (a, b) => a + b.length) ?? 0} entfernt, ${rotate?.length ?? 0} gedreht, +${tail.length} Byte, ${sw.elapsedMilliseconds} ms');
      return PdfSaveResult(after.size, after.modified, specs.length);
    } on Object catch (e) {
      PdfPerfLog.add('Speichern fehlgeschlagen: $e; rolle zurück');
      try {
        await PdfLabNative.truncate(book.uri, st.size);
        await jf.delete();
      } on Object catch (e2) {
        PdfPerfLog.add('Rollback fehlgeschlagen: $e2 (Journal bleibt für den nächsten Start)');
      }
      if (e is PdfSaveException) rethrow;
      throw PdfSaveException('Speichern fehlgeschlagen: $e. Die Datei wurde zurückgesetzt.');
    }
  }
}
