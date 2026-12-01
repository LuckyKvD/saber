import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:saber/data/pdf_lab/pdf_append.dart';
import 'package:saber/data/pdf_lab/pdf_fd_reader.dart';
import 'package:saber/data/pdf_lab/pdf_lab_native.dart';
import 'package:saber/data/pdf_lab/pdf_lab_ops.dart';

/// PDF-Labor (Phase 0 der PDF-Bibliothek): reines Testwerkzeug.
/// Prüft auf dem Gerät, ob Annotationen anlegen, inkrementell speichern und
/// per Storage Access Framework zurückschreiben zuverlässig funktioniert.
/// Standardmäßig wird nur an einer Arbeitskopie gearbeitet, nie am Original.
class PdfLabPage extends StatefulWidget {
  const PdfLabPage({super.key});

  @override
  State<PdfLabPage> createState() => _PdfLabPageState();
}

class _PdfLabPageState extends State<PdfLabPage> {
  static const _maxBytes = 200 * 1024 * 1024;

  PdfLabFile? _source;
  PdfLabFile? _target;
  bool _targetIsCopy = false;
  bool _allowOriginal = false;
  String _mode = 'wt';
  bool _busy = false;
  final _log = <String>[];
  String? _lastBackup;

  File? _logFile;
  bool _dryRun = false;
  bool _deep = false;
  bool _genContent = false;
  bool _runOpen = false;
  final _kinds = <String>{'ink', 'highlight', 'freetext', 'stamp'};

  @override
  void initState() {
    super.initState();
    _loadPrevLog();
  }

  /// Das Protokoll wird zeilenweise sofort in eine Datei geschrieben, damit
  /// es einen Absturz überlebt, und beim nächsten Öffnen wieder angezeigt.
  Future<void> _loadPrevLog() async {
    final dir = await _backupDir();
    final f = File(p.join(dir.path, 'lab-log.txt'));
    _logFile = f;
    if (await f.exists()) {
      final lines = await f.readAsLines();
      if (lines.isNotEmpty && mounted) {
        final began = lines.lastIndexWhere((l) => l.contains('LAUF BEGINN'));
        final ended = lines.lastIndexWhere((l) => l.contains('LAUF ENDE'));
        setState(() {
          _log.add('── Protokoll des vorherigen Laufs (${lines.length} Zeilen) ──');
          _log.addAll(lines.length > 400 ? lines.sublist(lines.length - 400) : lines);
          if (began > ended) {
            _log.add('!! Der vorherige Lauf hat kein ENDE geschrieben: die App wurde währenddessen beendet (Absturz oder Speichermangel). Die letzte Zeile oben zeigt den letzten erreichten Schritt.');
          }
          _log.add('── Ende vorheriges Protokoll ──');
        });
      }
    }
  }

  String _mb() => '${ProcessInfo.currentRss ~/ 1048576} MB (max ${ProcessInfo.maxRss ~/ 1048576} MB)';

  void _add(String line) {
    final t = DateTime.now().toIso8601String().substring(11, 19);
    final full = '$t  $line';
    try {
      _logFile?.writeAsStringSync('$full\n', mode: FileMode.append, flush: true);
    } catch (_) {}
    if (mounted) setState(() => _log.add(full));
  }

  Future<void> _guard(Future<void> Function() job) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await job();
    } catch (e, st) {
      _add('FEHLER: $e');
      _add(st.toString().split('\n').take(3).join(' | '));
    } finally {
      if (_runOpen) {
        _runOpen = false;
        _add('LAUF ENDE');
      }
      if (mounted) setState(() => _busy = false);
    }
  }

  String _sha(Uint8List b) => sha256.convert(b).toString().substring(0, 16);

  Future<void> _pick() => _guard(() async {
    final f = await PdfLabNative.pick();
    if (f == null) return;
    _source = f;
    _target = f;
    // Dateien, die du selbst kopiert und "...FEDER-TEST..." genannt hast, gelten als Arbeitskopie
    // (nötig für große Dateien, die das Labor nicht selbst kopieren kann).
    _targetIsCopy = f.name.contains('FEDER-TEST');
    _add('Quelle gewählt: $f${_targetIsCopy ? "  → als Arbeitskopie erkannt (Name enthält FEDER-TEST)" : ""}');
  });

  Future<void> _makeCopy() => _guard(() async {
    final s = _source;
    if (s == null) {
      _add('Zuerst eine PDF wählen.');
      return;
    }
    if (s.size > _maxBytes) {
      _add('Datei größer als 200 MB, Labor bricht ab.');
      return;
    }
    final base = s.name.replaceAll(RegExp(r'\.pdf$', caseSensitive: false), '');
    final c = await PdfLabNative.create('$base-FEDER-TEST.pdf');
    if (c == null) return;
    final sw = Stopwatch()..start();
    final bytes = await PdfLabNative.read(s.uri);
    final written = await PdfLabNative.write(c.uri, bytes);
    final back = await PdfLabNative.read(c.uri);
    sw.stop();
    final same = _sha(bytes) == _sha(back);
    _add(
      'Arbeitskopie angelegt: ${written.name}, ${bytes.length} Byte, '
      'Kopie ${same ? "identisch" : "ABWEICHEND"} (${sw.elapsedMilliseconds} ms)',
    );
    _target = written;
    _targetIsCopy = true;
  });

  Future<Directory> _backupDir() async {
    final base = await getApplicationSupportDirectory();
    final d = Directory(p.join(base.path, 'feder_pdf_lab'));
    await d.create(recursive: true);
    return d;
  }

  Future<void> _runTest() => _guard(() async {
    final t = _target;
    if (t == null) {
      _add('Zuerst eine PDF wählen (und besser eine Arbeitskopie anlegen).');
      return;
    }
    if (!_targetIsCopy) {
      if (!_allowOriginal) {
        _add('Abbruch: Ziel ist das Original. Lege eine Arbeitskopie an oder aktiviere bewusst "Original direkt ändern".');
        return;
      }
      final okOrig = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('Original wirklich ändern?'),
          content: Text(
            '${t.name} wird überschrieben. Eine Sicherung liegt nur '
            'app-intern auf diesem Gerät. Fortfahren?',
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Abbrechen')),
            TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('Ja, ändern')),
          ],
        ),
      );
      if (okOrig != true) {
        _add('Abgebrochen.');
        return;
      }
    }
    try {
      await _logFile?.writeAsString('', flush: true); // neues Protokoll je Lauf
    } catch (_) {}
    if (mounted) setState(_log.clear);
    _runOpen = true;
    _add('LAUF BEGINN: ${t.name}, Modus "$_mode", nur prüfen: $_dryRun, tief: $_deep, Inhalt neu: $_genContent, Arten: ${_kinds.join(",")}');
    _add('   Speicher der App: ${_mb()}');
    final before = await PdfLabNative.stat(t.uri);
    if (before.size > _maxBytes) {
      _add('Datei größer als 200 MB, Test bricht ab (Speicherschutz).');
      return;
    }
    final sw = Stopwatch()..start();
    final orig = await PdfLabNative.read(t.uri);
    _add('1 Gelesen: ${orig.length} Byte in ${sw.elapsedMilliseconds} ms, SHA ${_sha(orig)}, Speicher ${_mb()}');
    if (orig.length != before.size && before.size >= 0) {
      _add('   Warnung: gelesene Länge ≠ gemeldete Größe (${before.size})');
    }

    // 2 Sicherung app-intern
    final dir = await _backupDir();
    final bf = File(p.join(dir.path, 'backup-${DateTime.now().millisecondsSinceEpoch}.pdf'));
    await bf.writeAsBytes(orig, flush: true);
    _lastBackup = bf.path;
    final bl = await bf.length();
    _add('2 Sicherung app-intern: $bl Byte ${bl == orig.length ? "OK" : "FEHLER Länge"}');
    final olds = (await dir.list().toList()).whereType<File>().toList()
      ..sort((a, b) => b.path.compareTo(a.path));
    for (final f in olds.skip(3)) {
      await f.delete();
    }

    // 3 Öffnen und Analyse
    PdfDocument doc;
    try {
      _add('   öffne mit PDFium …');
      doc = await PdfDocument.openData(orig, sourceName: t.name);
    } catch (e) {
      _add('3 Öffnen FEHLGESCHLAGEN (Passwort/defekt?): $e');
      _add('   Original unverändert.');
      return;
    }
    List<String> beforeInfo;
    int sigs;
    try {
      _add('3 Geöffnet: ${doc.pages.length} Seiten');
      sigs = await PdfLabOps.signatureCount(doc);
      _add('   Signaturen: $sigs${sigs > 0 ? "  → ACHTUNG: Änderung bricht die Signatur" : ""}');
      beforeInfo = await PdfLabOps.inspectFirstPage(doc, deep: _deep, trace: _add);
      final c0 = PdfLabOps.countFrom(beforeInfo);
      _add('   Annotationen Seite 1 vorher: $c0');
      for (final l in beforeInfo.where((l) => !l.startsWith('COUNT:'))) {
        _add(l);
      }

      // 4 Annotieren
      final id = DateTime.now().millisecondsSinceEpoch.toRadixString(36);
      _add('4 Annotieren startet, Speicher ${_mb()}');
      final ann = await PdfLabOps.annotateFirstPage(doc, id, kinds: _kinds, generateContent: _genContent, trace: _add);
      _add('4 Annotieren:');
      for (final l in ann) {
        _add('   $l');
      }

      // 5 Inkrementell speichern
      sw
        ..reset()
        ..start();
      _add('5 Kodieren startet (inkrementell) …');
      final out = await doc.encodePdf(incremental: true);
      _add('5 Inkrementell kodiert: ${out.length} Byte (+${out.length - orig.length}) in ${sw.elapsedMilliseconds} ms, Speicher ${_mb()}');
      final append = PdfLabOps.startsWith(out, orig);
      _add('   Zuwachs: ${(100 * (out.length - orig.length) / orig.length).toStringAsFixed(1)} % der Originalgröße');
      _add('   Original-Bytes unverändert am Anfang (reines Anhängen): ${append ? "JA" : "NEIN"}');
      final header = out.length > 5 ? String.fromCharCodes(out.sublist(0, 5)) : '';
      _add('   Kopfzeile "$header" ${header == "%PDF-" ? "OK" : "FEHLER"}');
      if (header != '%PDF-' || out.length <= orig.length) {
        _add('   Abbruch: Ergebnis unbrauchbar, nichts geschrieben.');
        return;
      }

      // 6 Gegenprobe im Speicher
      _add('6 öffne das Ergebnis aus dem Speicher …');
      final doc2 = await PdfDocument.openData(out, sourceName: 'check');
      _add('   Ergebnis geöffnet: ${doc2.pages.length} Seiten');
      try {
        final after = await PdfLabOps.inspectFirstPage(doc2, deep: _deep, trace: _add);
        final c1 = PdfLabOps.countFrom(after);
        final want = PdfLabOps.countFrom(beforeInfo) + 4;
        _add('6 Gegenprobe im Speicher: $c1 Annotationen (erwartet $want) ${c1 == want ? "OK" : "ABWEICHUNG"}');
        for (final l in after.where((l) => !l.startsWith('COUNT:'))) {
          _add(l);
        }
        if (c1 != want) {
          _add('   Abbruch: nichts geschrieben.');
          return;
        }
      } finally {
        await doc2.dispose();
      }

      if (_dryRun) {
        _add('── Nur-Prüfen-Modus: nichts geschrieben. Ergebnis im Speicher in Ordnung. ──');
        return;
      }

      // 7 Konfliktprüfung
      final now = await PdfLabNative.stat(t.uri);
      final changed = now.size != before.size || now.modified != before.modified;
      _add('7 Konfliktprüfung: Datei seit dem Lesen ${changed ? "VERÄNDERT" : "unverändert"}');
      if (changed) {
        _add('   Abbruch: nichts geschrieben.');
        return;
      }

      // 8 Schreiben
      sw
        ..reset()
        ..start();
      final w = await PdfLabNative.write(t.uri, out, mode: _mode);
      _add('8 Geschrieben (Modus $_mode): ${sw.elapsedMilliseconds} ms, gemeldete Größe ${w.size}');
      final back = await PdfLabNative.read(t.uri);
      final sameLen = back.length == out.length;
      final sameSha = _sha(back) == _sha(out);
      _add('   Rücklesen: ${back.length} Byte, Länge ${sameLen ? "OK" : "FEHLER"}, Inhalt ${sameSha ? "OK" : "FEHLER"}');
      if (!sameLen || !sameSha) {
        _add('   !! Schreibfehler: stelle aus Sicherung wieder her …');
        await PdfLabNative.write(t.uri, orig, mode: 'wt');
        final rb = await PdfLabNative.read(t.uri);
        _add('   Wiederherstellung: ${_sha(rb) == _sha(orig) ? "OK" : "FEHLER – Sicherung siehe unten"}');
        return;
      }

      // 9 Neu einlesen aus der Datei
      _add('9 öffne die geschriebene Datei …');
      final doc3 = await PdfDocument.openData(back, sourceName: 'final');
      try {
        final fin = await PdfLabOps.inspectFirstPage(doc3, deep: _deep, trace: _add);
        final c2 = PdfLabOps.countFrom(fin);
        _add('9 Neu eingelesen aus der Datei: $c2 Annotationen ${c2 == PdfLabOps.countFrom(beforeInfo) + 4 ? "OK" : "ABWEICHUNG"}');
      } finally {
        await doc3.dispose();
      }
      _add('── Test fertig. Öffne die Datei jetzt in Samsung Notes / Acrobat / Xodo und prüfe Seite 1 (rote Welle, gelber Marker, blauer Text, blauer Stempel). ──');
    } finally {
      await doc.dispose();
    }
  });

  static const _bigBytes = 20 * 1024 * 1024;

  /// Variante C für große Dateien: nur benötigte Bereiche lesen (pread), nur den
  /// Anhang schreiben (Modus wa), danach am Dateiende prüfen, sonst zurückkürzen.
  Future<void> _runAppendBig(PdfLabFile t, PdfLabFile before) async {
    _add('GROSSE DATEI (${before.size} Byte): Bereichslesen statt Ganzdatei, Schreiben nur als Anhang (wa).');
    if (before.size > 450 * 1024 * 1024) {
      _add('Über 450 MB: derzeit nicht unterstützt (Speicher), Abbruch ohne Änderung.');
      return;
    }
    final fd = await PdfLabNative.openFd(t.uri);
    PdfUpdate? upd;
    var annBefore = -1;
    final scratch = Uint8List(before.size + (16 << 20)); // ein Puffer für alle Schritte
    try {
      final rd = PdfFdReader(fd);
      final sw = Stopwatch()..start();
      double? pw, ph;
      try {
        upd = PdfAppender.buildSparse(before.size, rd.read, (w, h) {
          pw = w;
          ph = h;
          final top = h - 60;
          return [
            PdfAnnotSpec.ink(
              rect: [50, top - 70, 300, top],
              points: [for (var i = 0; i < 40; i++) (60 + i * 6, top - 35 + 25 * math.sin(i / 3))],
              rgb: const [0.78, 0, 0],
              width: 3,
            ),
            PdfAnnotSpec.highlight(rect: [50, top - 120, 300, top - 100], rgb: const [1, 0.92, 0], alpha: 0.43),
          ];
        }, scratch: scratch);
      } on PdfAppendError catch (e) {
        _add('2 Schreiber lehnt die Datei ab: ${e.message}. Datei unverändert.');
        return;
      }
      _add('2 Update gebaut: Seite 1 ${pw?.toStringAsFixed(0)} x ${ph?.toStringAsFixed(0)} pt, '
          '${upd.tail.length} Byte Anhang in ${sw.elapsedMilliseconds} ms, Speicher ${_mb()}');
      _add('   Zuwachs: ${(100 * upd.tail.length / before.size).toStringAsFixed(4)} %');
      annBefore = PdfAppender.countPage1Annots(before.size, PdfFdReader(fd).read, scratch: scratch);
      _add('   Annotationen Seite 1 vorher (eigener Parser): $annBefore');
    } finally {
      await PdfLabNative.closeFd(fd);
    }
    if (upd == null) return;
    if (_dryRun) {
      _add('── Nur-Prüfen-Modus: nichts geschrieben. ──');
      return;
    }
    if (upd.tail.length > 16 << 20) {
      _add('Anhang unerwartet groß, Abbruch ohne Änderung.');
      return;
    }
    final now = await PdfLabNative.stat(t.uri);
    if (now.size != before.size || now.modified != before.modified) {
      _add('3 Konfliktprüfung: Datei VERÄNDERT, nichts geschrieben.');
      return;
    }
    _add('3 Konfliktprüfung: unverändert');
    final w = await PdfLabNative.write(t.uri, upd.tail, mode: 'wa');
    final want = before.size + upd.tail.length;
    _add('4 Anhang geschrieben (${upd.tail.length} Byte), gemeldete Größe ${w.size}, erwartet $want');
    var ok = w.size == want;
    final fd2 = await PdfLabNative.openFd(t.uri);
    try {
      final rd = PdfFdReader(fd2);
      if (ok) {
        final back = Uint8List.sublistView(scratch, 0, want);
        rd.read(back, before.size, upd.tail.length);
        ok = _sha(Uint8List.sublistView(back, before.size)) == _sha(upd.tail);
        _add('5 Anhang rückgelesen: Inhalt ${ok ? "OK" : "FEHLER"}');
      }
      if (ok) {
        final n = PdfAppender.countPage1Annots(want, PdfFdReader(fd2).read, scratch: scratch);
        _add('6 Neu eingelesen (eigener Parser): $n Annotationen auf Seite 1 (erwartet ${annBefore + 2})');
        ok = n == annBefore + 2;
      }
    } on Object catch (e) {
      ok = false;
      _add('   Prüfung fehlgeschlagen: $e');
    } finally {
      await PdfLabNative.closeFd(fd2);
    }
    if (!ok) {
      _add('   !! Abweichung: kürze Datei auf die Originalgröße ${before.size} …');
      final r = await PdfLabNative.truncate(t.uri, before.size);
      _add('   Größe nach Kürzen: ${r.size} (${r.size == before.size ? "OK" : "FEHLER"})');
      return;
    }
    _add('── Fertig. Öffne die Datei in Foxit: Seite 1 oben soll eine rote Welle und ein gelber Marker zeigen. ──');
  }

  /// Variante C: eigener anhängender Schreiber (ohne PDFium-Speichern).
  Future<void> _runAppendTest() => _guard(() async {
    final t = _target;
    if (t == null) {
      _add('Zuerst eine PDF wählen (und besser eine Arbeitskopie anlegen).');
      return;
    }
    if (!_targetIsCopy) {
      _add('Abbruch: Variante C läuft im Labor nur auf einer Arbeitskopie.');
      return;
    }
    try {
      await _logFile?.writeAsString('', flush: true);
    } catch (_) {}
    if (mounted) setState(_log.clear); // Anzeige leeren: kein Altprotokoll mehr
    _runOpen = true;
    _add('LAUF BEGINN (Variante C anhängend): ${t.name}, Modus "$_mode"');
    final before = await PdfLabNative.stat(t.uri);
    if (before.size > _maxBytes) {
      _add('Datei größer als 200 MB, Test bricht ab (Speicherschutz).');
      return;
    }
    if (before.size > _bigBytes) {
      await _runAppendBig(t, before);
      return;
    }
    final sw = Stopwatch()..start();
    final orig = await PdfLabNative.read(t.uri);
    _add('1 Gelesen: ${orig.length} Byte in ${sw.elapsedMilliseconds} ms, SHA ${_sha(orig)}, Speicher ${_mb()}');
    final dir = await _backupDir();
    final bf = File(p.join(dir.path, 'backup-${DateTime.now().millisecondsSinceEpoch}.pdf'));
    await bf.writeAsBytes(orig, flush: true);
    _lastBackup = bf.path;
    _add('2 Sicherung app-intern: ${await bf.length()} Byte');

    final doc = await PdfDocument.openData(orig, sourceName: t.name);
    final PdfUpdate upd;
    try {
      final pg = doc.pages.first;
      final ph = pg.height;
      _add('3 Geöffnet: ${doc.pages.length} Seiten, Seite 1: ${pg.width.toStringAsFixed(0)} x ${ph.toStringAsFixed(0)} pt');
      final c0 = PdfLabOps.countFrom(await PdfLabOps.inspectFirstPage(doc));
      _add('   Annotationen Seite 1 vorher: $c0');
      final top = ph - 60;
      sw
        ..reset()
        ..start();
      try {
        upd = PdfAppender.build(orig, [
          PdfAnnotSpec.ink(
            rect: [50, top - 70, 300, top],
            points: [for (var i = 0; i < 40; i++) (60 + i * 6, top - 35 + 25 * math.sin(i / 3))],
            rgb: const [0.78, 0, 0],
            width: 3,
          ),
          PdfAnnotSpec.highlight(
            rect: [50, top - 120, 300, top - 100],
            rgb: const [1, 0.92, 0],
            alpha: 0.43,
          ),
        ]);
      } on PdfAppendError catch (e) {
        _add('4 Schreiber lehnt die Datei ab: ${e.message}');
        _add('   Original unverändert (Datei wird nicht angefasst).');
        return;
      }
      _add('4 Update gebaut: ${upd.tail.length} Byte angehängt in ${sw.elapsedMilliseconds} ms');
      _add('   Zuwachs: ${(100 * upd.tail.length / orig.length).toStringAsFixed(3)} % der Originalgröße');
    } finally {
      await doc.dispose();
    }

    final full = upd.apply(orig);
    _add('5 Gesamtdatei im Speicher: ${full.length} Byte, SHA ${_sha(full)}');
    _add('   Original-Bytes unverändert am Anfang: ${PdfLabOps.startsWith(full, orig) ? "JA" : "NEIN"}');
    _add('6a Öffne Gesamtdatei mit PDFium …');
    final doc2 = await PdfDocument.openData(full, sourceName: 'check');
    try {
      _add('6b Geöffnet: ${doc2.pages.length} Seiten');
      if (_deep) {
        final c1 = PdfLabOps.countFrom(await PdfLabOps.inspectFirstPage(doc2, trace: _add));
        _add('6c Annotationen gezählt: $c1');
      } else {
        _add('6c Annotationen zählen übersprungen (Chip "Tiefe Prüfung" einschalten, um es zu testen)');
      }
    } finally {
      await doc2.dispose();
    }
    if (_dryRun) {
      _add('── Nur-Prüfen-Modus: nichts geschrieben. ──');
      return;
    }
    final now = await PdfLabNative.stat(t.uri);
    if (now.size != before.size || now.modified != before.modified) {
      _add('7 Konfliktprüfung: Datei VERÄNDERT, nichts geschrieben.');
      return;
    }
    _add('7 Konfliktprüfung: unverändert');
    sw
      ..reset()
      ..start();
    final appendOnly = _mode == 'wa';
    final w = await PdfLabNative.write(t.uri, appendOnly ? upd.tail : full, mode: _mode);
    _add('8 Geschrieben (Modus $_mode, ${appendOnly ? "nur Anhang ${upd.tail.length} Byte" : "ganze Datei"}): ${sw.elapsedMilliseconds} ms, gemeldete Größe ${w.size}');
    final back = await PdfLabNative.read(t.uri);
    final ok = back.length == full.length && _sha(back) == _sha(full);
    _add('   Rücklesen: ${back.length} Byte, Inhalt ${ok ? "OK" : "FEHLER"}');
    if (!ok) {
      _add('   !! Abweichung: stelle aus Sicherung wieder her …');
      await PdfLabNative.write(t.uri, orig, mode: 'wt');
      final rb = await PdfLabNative.read(t.uri);
      _add('   Wiederherstellung: ${_sha(rb) == _sha(orig) ? "OK" : "FEHLER"}');
      return;
    }
    final doc3 = await PdfDocument.openData(back, sourceName: 'final');
    try {
      _add('9 Neu eingelesen aus der Datei: ${doc3.pages.length} Seiten');
      if (_deep) {
        final c2 = PdfLabOps.countFrom(await PdfLabOps.inspectFirstPage(doc3, trace: _add));
        _add('   Annotationen: $c2');
      }
    } finally {
      await doc3.dispose();
    }
    _add('── Fertig. Öffne die Datei in Moon+ Reader / Foxit Pro: Seite 1 oben soll eine rote Welle und ein gelber Marker zeigen. ──');
  });

  Future<void> _restore() => _guard(() async {
    final t = _target;
    final b = _lastBackup;
    if (t == null || b == null) {
      _add('Keine Sicherung vorhanden.');
      return;
    }
    final bytes = await File(b).readAsBytes();
    await PdfLabNative.write(t.uri, bytes, mode: 'wt');
    final back = await PdfLabNative.read(t.uri);
    _add('Sicherung zurückgespielt: ${_sha(back) == _sha(bytes) ? "OK" : "FEHLER"} (${bytes.length} Byte)');
  });

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('PDF-Labor (Test)'),
        actions: [
          IconButton(
            tooltip: 'Protokoll kopieren',
            icon: const Icon(Icons.copy),
            onPressed: () {
              Clipboard.setData(ClipboardData(text: _log.join('\n')));
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('Protokoll kopiert')),
              );
            },
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(12),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  FilledButton.icon(
                    onPressed: _busy ? null : _pick,
                    icon: const Icon(Icons.picture_as_pdf),
                    label: const Text('1 PDF wählen'),
                  ),
                  FilledButton.icon(
                    onPressed: _busy ? null : _makeCopy,
                    icon: const Icon(Icons.copy_all),
                    label: const Text('2 Arbeitskopie anlegen'),
                  ),
                  FilledButton.icon(
                    onPressed: _busy ? null : _runTest,
                    icon: const Icon(Icons.science),
                    label: const Text('3 Test starten'),
                  ),
                  FilledButton.icon(
                    onPressed: _busy ? null : _runAppendTest,
                    icon: const Icon(Icons.add_task),
                    label: const Text('3b Variante C (anhängend)'),
                  ),
                  OutlinedButton.icon(
                    onPressed: _busy ? null : _restore,
                    icon: const Icon(Icons.restore),
                    label: const Text('Sicherung zurückspielen'),
                  ),
                  DropdownButton<String>(
                    value: _mode,
                    items: const [
                      DropdownMenuItem(value: 'wt', child: Text('Modus wt')),
                      DropdownMenuItem(value: 'rwt', child: Text('Modus rwt')),
                      DropdownMenuItem(value: 'w', child: Text('Modus w')),
                      DropdownMenuItem(value: 'wa', child: Text('Modus wa (nur Anhang, Test 3b)')),
                    ],
                    onChanged: _busy ? null : (v) => setState(() => _mode = v ?? 'wt'),
                  ),
                  FilterChip(
                    label: const Text('Tiefe Prüfung (Namen, AP)'),
                    selected: _deep,
                    onSelected: _busy ? null : (v) => setState(() => _deep = v),
                  ),
                  FilterChip(
                    label: const Text('Seiteninhalt neu erzeugen'),
                    selected: _genContent,
                    onSelected: _busy ? null : (v) => setState(() => _genContent = v),
                  ),
                  FilterChip(
                    label: const Text('Nur im Speicher prüfen'),
                    selected: _dryRun,
                    onSelected: _busy ? null : (v) => setState(() => _dryRun = v),
                  ),
                  for (final k in const {
                    'ink': 'Ink',
                    'highlight': 'Marker',
                    'freetext': 'Text',
                    'stamp': 'Stempel',
                  }.entries)
                    FilterChip(
                      label: Text(k.value),
                      selected: _kinds.contains(k.key),
                      onSelected: _busy
                          ? null
                          : (v) => setState(() {
                              v ? _kinds.add(k.key) : _kinds.remove(k.key);
                            }),
                    ),
                  FilterChip(
                    label: const Text('Original direkt ändern'),
                    selected: _allowOriginal,
                    onSelected: _busy ? null : (v) => setState(() => _allowOriginal = v),
                  ),
                ],
              ),
            ),
            if (_busy) const LinearProgressIndicator(),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  'Ziel: ${_target?.name ?? "–"}${_targetIsCopy ? " (Arbeitskopie)" : (_target == null ? "" : " (ORIGINAL)")}',
                  style: tt.bodyMedium,
                ),
              ),
            ),
            const Divider(),
            Expanded(
              child: ListView.builder(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                itemCount: _log.length,
                itemBuilder: (c, i) => SelectableText(
                  _log[i],
                  style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
