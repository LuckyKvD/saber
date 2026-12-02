import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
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

  static Future<Directory> _backupDir() async {
    final d = Directory(p.join((await getApplicationSupportDirectory()).path, 'pdf_library', 'backup'));
    await d.create(recursive: true);
    return d;
  }

  /// Streamt die Datei [uri] ([size] Byte) in eine Sicherungskopie; gibt deren Pfad zurück.
  static Future<String> _backupOriginal(PdfBook book, int size) async {
    final dir = await _backupDir();
    // Alte Sicherungen (über 14 Tage) aufräumen.
    final cutoff = DateTime.now().subtract(const Duration(days: 14));
    for (final f in dir.listSync().whereType<File>()) {
      if (f.statSync().modified.isBefore(cutoff)) {
        try {
          f.deleteSync();
        } on Object {
          // egal
        }
      }
    }
    final path = p.join(dir.path, '${DateTime.now().millisecondsSinceEpoch}-${book.fileName}');
    final fd = await PdfLabNative.openFd(book.uri);
    final raf = await File(path).open(mode: FileMode.write);
    try {
      final rd = PdfFdReader(fd);
      const chunk = 4 << 20;
      for (var off = 0; off < size; off += chunk) {
        await raf.writeFrom(rd.bytesAt(off, size - off < chunk ? size - off : chunk));
      }
      await raf.flush();
    } finally {
      await raf.close();
      await PdfLabNative.closeFd(fd);
    }
    if (File(path).lengthSync() != size) throw PdfSaveException('Sicherungskopie unvollständig.');
    return path;
  }

  static Future<int> _hashFile(String uri, int size) async {
    final fd = await PdfLabNative.openFd(uri);
    try {
      final rd = PdfFdReader(fd);
      var h = 0x811c9dc5;
      const chunk = 4 << 20;
      for (var off = 0; off < size; off += chunk) {
        for (final x in rd.bytesAt(off, size - off < chunk ? size - off : chunk)) {
          h = ((h ^ x) * 0x01000193) & 0xffffffff;
        }
      }
      return h;
    } finally {
      await PdfLabNative.closeFd(fd);
    }
  }

  /// Ersetzt die ganze Datei durch [bytes] (nach Löschen/Einfügen/Umsortieren von Seiten).
  /// Vorher wird eine Sicherungskopie angelegt; bei jedem Fehler wird das Original wiederhergestellt.
  static Future<PdfSaveResult> rewrite(PdfBook book, int expectedSize, int expectedModified, Uint8List bytes) async {
    final sw = Stopwatch()..start();
    final st = await PdfLabNative.stat(book.uri);
    if (!st.canWrite) throw PdfSaveException('Die Datei ist schreibgeschützt.');
    if (st.size != expectedSize || st.modified != expectedModified) {
      throw PdfSaveException('Die Datei wurde seit dem Öffnen von außen verändert. Nichts wurde gespeichert.');
    }
    if (bytes.length < 200) throw PdfSaveException('Das neue PDF ist unplausibel klein.');
    final backup = await _backupOriginal(book, st.size);
    final hash = _hash(bytes);
    final jf = await _journal();
    await jf.writeAsString(
      jsonEncode({'kind': 'rewrite', 'uri': book.uri, 'name': book.fileName, 'orig': st.size, 'newSize': bytes.length, 'hash': hash, 'backup': backup}),
      flush: true,
    );
    try {
      final after = await PdfLabNative.write(book.uri, bytes, mode: 'wt');
      if (after.size != bytes.length) throw PdfSaveException('Größe nach dem Schreiben stimmt nicht (${after.size} statt ${bytes.length}).');
      if (await _hashFile(book.uri, bytes.length) != hash) throw PdfSaveException('Die geschriebene Datei stimmt nicht mit der geplanten überein.');
      await jf.delete();
      PdfPerfLog.add('Neu geschrieben: ${st.size} -> ${bytes.length} Byte, ${sw.elapsedMilliseconds} ms, Sicherung $backup');
      return PdfSaveResult(after.size, after.modified, 0);
    } on Object catch (e) {
      PdfPerfLog.add('Neu schreiben fehlgeschlagen: $e; stelle Original wieder her');
      try {
        await PdfLabNative.write(book.uri, await File(backup).readAsBytes(), mode: 'wt');
        await jf.delete();
      } on Object catch (e2) {
        PdfPerfLog.add('Wiederherstellung fehlgeschlagen: $e2 (Journal bleibt; Sicherung: $backup)');
      }
      if (e is PdfSaveException) rethrow;
      throw PdfSaveException('Neu schreiben fehlgeschlagen: $e. Das Original wurde wiederhergestellt.');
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
      if (j['kind'] == 'rewrite') {
        final newSize = (j['newSize']! as num).toInt();
        final hash = (j['hash']! as num).toInt();
        final backup = j['backup']! as String;
        final st = await PdfLabNative.stat(uri);
        String? msg;
        if (st.size == newSize && await _hashFile(uri, newSize) == hash) {
          msg = null;
        } else if (File(backup).existsSync()) {
          await PdfLabNative.write(uri, await File(backup).readAsBytes(), mode: 'wt');
          msg = 'Unterbrochenes Neuschreiben von ${j['name']} zurückgerollt (Original aus Sicherung).';
        } else {
          msg = 'Neuschreiben von ${j['name']} war unterbrochen, die Sicherung fehlt. Bitte Datei prüfen.';
        }
        await jf.delete();
        if (msg != null) PdfPerfLog.add('Speichern: $msg');
        return msg;
      }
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

  /// Liest alle ausfüllbaren Formularfelder (leer, wenn das PDF kein AcroForm hat).
  static Future<List<PdfFormField>> loadForm(PdfBook book) async {
    final st = await PdfLabNative.stat(book.uri);
    final fd = await PdfLabNative.openFd(book.uri);
    final size = st.size;
    try {
      return await Isolate.run(() => PdfFormReader.readAll(size, PdfFdReader(fd).read));
    } on PdfAppendError catch (e) {
      throw PdfSaveException(e.message);
    } finally {
      await PdfLabNative.closeFd(fd);
    }
  }

  /// Liest die Gliederung (Lesezeichen) des PDFs.
  static Future<List<PdfBookmark>> loadBookmarks(PdfBook book) async {
    final st = await PdfLabNative.stat(book.uri);
    final fd = await PdfLabNative.openFd(book.uri);
    final size = st.size;
    try {
      return await Isolate.run(() => PdfBookmarkReader.readAll(size, PdfFdReader(fd).read));
    } on PdfAppendError catch (e) {
      throw PdfSaveException(e.message);
    } finally {
      await PdfLabNative.closeFd(fd);
    }
  }

  /// Fügt Lesezeichen hinzu, benennt sie um oder entfernt sie (anhängendes Update).
  static Future<PdfSaveResult> saveBookmarks(PdfBook book, int expectedSize, int expectedModified, List<PdfBookmarkOp> ops) {
    if (ops.isEmpty) throw PdfSaveException('Nichts zu speichern.');
    return _appendUpdate(
      book,
      expectedSize,
      expectedModified,
      (size, read) => PdfBookmarkWriter.buildSparse(size, read, ops),
      '${ops.length} Lesezeichen',
    );
  }

  /// Schreibt Formularwerte als anhängendes Update (gleiche Sicherungskette wie [save]).
  static Future<PdfSaveResult> saveForm(PdfBook book, int expectedSize, int expectedModified, List<PdfFormChange> changes) {
    if (changes.isEmpty) throw PdfSaveException('Nichts zu speichern.');
    return _appendUpdate(
      book,
      expectedSize,
      expectedModified,
      (size, read) => PdfFormWriter.buildSparse(size, read, changes),
      '${changes.length} Feld(er)',
    );
  }

  static Future<PdfSaveResult> save(
    PdfBook book,
    int expectedSize,
    int expectedModified,
    List<PdfAnnotSpec> specs, {
    Map<int, Set<int>>? remove,
    Map<int, int>? rotate,
  }) {
    if (specs.isEmpty && (remove == null || remove.values.every((e) => e.isEmpty)) && (rotate == null || rotate.isEmpty)) {
      throw PdfSaveException('Nichts zu speichern.');
    }
    return _appendUpdate(
      book,
      expectedSize,
      expectedModified,
      (size, read) => PdfAppender.buildSparse(size, read, (_, _) => specs, remove: remove, rotate: rotate),
      '${specs.length} neu, ${remove?.values.fold<int>(0, (a, b) => a + b.length) ?? 0} entfernt, ${rotate?.length ?? 0} gedreht',
    );
  }

  static Future<PdfSaveResult> _appendUpdate(
    PdfBook book,
    int expectedSize,
    int expectedModified,
    PdfUpdate Function(int size, void Function(Uint8List, int, int) read) build,
    String what,
  ) async {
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
      upd = build(st.size, PdfFdReader(fd).read);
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
      PdfPerfLog.add('Speichern: $what, +${tail.length} Byte, ${sw.elapsedMilliseconds} ms');
      return PdfSaveResult(after.size, after.modified, 1);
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
