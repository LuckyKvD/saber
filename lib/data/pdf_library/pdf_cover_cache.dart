import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:saber/data/pdf_lab/pdf_lab_native.dart';
import 'package:saber/data/pdf_library/epub_cover.dart';
import 'package:saber/data/pdf_library/pdf_library.dart';
import 'package:saber/data/pdf_library/pdf_perf_log.dart';
import 'package:saber/pages/pdf_library/pdf_cover.dart';

/// Vorschaubilder der Bücher: einmal rendern, als PNG im App-Ordner behalten.
///
/// Schlüssel = Wurzel + Pfad + Größe + Änderungszeit; ändert sich die Datei
/// (z. B. nach dem Speichern von Anmerkungen), entsteht automatisch ein neues Bild.
/// Liegt nur lokal im App-Ordner, nie im Sync (A2).
class PdfCoverCache extends ChangeNotifier {
  PdfCoverCache._();
  static final instance = PdfCoverCache._();

  static const width = 300;

  Directory? _dir;
  final _failed = <String>{};
  final _queue = <PdfBook>[];
  final _wanted = <String, int>{};
  var _running = 0;
  static const _parallel = 2;

  Future<void> init() async {
    if (_dir != null) return;
    final d = Directory(p.join((await getApplicationSupportDirectory()).path, 'pdf_library', 'covers'));
    await d.create(recursive: true);
    _dir = d;
  }

  String _name(PdfBook b) => sha256.convert('v2|${b.key}|${b.size}|${b.modified}'.codeUnits).toString().substring(0, 24);

  File? _fileFor(PdfBook b) {
    final d = _dir;
    return d == null ? null : File(p.join(d.path, '${_name(b)}.png'));
  }

  /// Vorhandenes Vorschaubild oder null.
  File? cached(PdfBook b) {
    final f = _fileFor(b);
    return f != null && f.existsSync() ? f : null;
  }

  final _aspects = <String, double>{};

  /// Breite/Höhe des Vorschaubilds (aus dem PNG-Kopf, ohne Dekodieren).
  double aspectOf(PdfBook b) {
    final n = _name(b);
    final known = _aspects[n];
    if (known != null) return known;
    final f = _fileFor(b);
    double a = 0.75;
    try {
      if (f != null && f.existsSync()) {
        final raf = f.openSync();
        try {
          final h = raf.readSync(24);
          if (h.length == 24) {
            final w = (h[16] << 24) | (h[17] << 16) | (h[18] << 8) | h[19];
            final ht = (h[20] << 24) | (h[21] << 16) | (h[22] << 8) | h[23];
            if (w > 0 && ht > 0) a = w / ht;
          }
        } finally {
          raf.closeSync();
        }
        _aspects[n] = a;
      }
    } on Object {
      // Standard 3:4
    }
    return a;
  }

  bool hasFailed(PdfBook b) => _failed.contains(_name(b));

  /// Wird beim Anzeigen aufgerufen; erzeugt das Bild im Hintergrund.
  void request(PdfBook b) {
    if (_dir == null || cached(b) != null || hasFailed(b)) return;
    final n = _name(b);
    _wanted[n] = (_wanted[n] ?? 0) + 1;
    if (!_queue.any((q) => _name(q) == n)) _queue.add(b);
    _pump();
  }

  /// Wird beim Entfernen der Kachel aufgerufen; noch nicht begonnene Aufträge entfallen.
  void release(PdfBook b) {
    final n = _name(b);
    final c = (_wanted[n] ?? 1) - 1;
    if (c <= 0) {
      _wanted.remove(n);
    } else {
      _wanted[n] = c;
    }
  }

  // Stapelauftrag: alle Bücher ohne Vorschaubild nacheinander erzeugen.
  final _batchNames = <String>{};
  var batchTotal = 0;
  var batchDone = 0;
  bool get batchRunning => _batchNames.isNotEmpty;

  /// Startet die Erzeugung für alle übergebenen Bücher ohne Bild (nur im Vordergrund).
  int startBatch(Iterable<PdfBook> books) {
    batchDone = 0;
    for (final b in books) {
      if (_dir == null || cached(b) != null || hasFailed(b)) continue;
      final n = _name(b);
      if (_batchNames.add(n) && !_queue.any((q) => _name(q) == n)) _queue.add(b);
    }
    batchTotal = _batchNames.length;
    PdfPerfLog.add('Stapel gestartet: $batchTotal Vorschaubilder');
    notifyListeners();
    _pump();
    return batchTotal;
  }

  void cancelBatch() {
    if (_batchNames.isEmpty) return;
    PdfPerfLog.add('Stapel abgebrochen nach $batchDone von $batchTotal');
    _batchNames.clear();
    notifyListeners();
  }

  void _batchStep(String n) {
    if (_batchNames.remove(n)) {
      batchDone++;
      if (_batchNames.isEmpty) PdfPerfLog.add('Stapel fertig: $batchDone von $batchTotal');
      notifyListeners();
    }
  }

  var _paused = 0;

  /// Solange ein Buch gelesen wird, laufen keine neuen Vorschau-Aufträge
  /// (sie bremsen sonst das Öffnen und Blättern).
  void pause() => _paused++;

  void resume() {
    if (_paused > 0) _paused--;
    if (_paused == 0) _pump();
  }

  void _pump() {
    if (_paused > 0) return;
    while (_running < _parallel && _queue.isNotEmpty) {
      final b = _queue.removeLast(); // zuletzt angefragt = sichtbar, zuerst
      if (!_wanted.containsKey(_name(b)) && !_batchNames.contains(_name(b))) continue;
      _running++;
      _make(b).whenComplete(() {
        _running--;
        _pump();
      });
    }
  }

  Future<void> _make(PdfBook b) async {
    final sw = Stopwatch()..start();
    final f = _fileFor(b);
    if (f == null) return;
    PdfOpened? o;
    try {
      if (b.isEpub) {
        await _makeEpub(b, f);
        notifyListeners();
        return;
      }
      o = await PdfOpened.open(b);
      final tOpen = sw.elapsedMilliseconds;
      final page = o.document.pages.first;
      final h = (width * page.height / page.width).round().clamp(60, 900);
      final img = await page.render(width: width, height: h, fullWidth: width.toDouble(), fullHeight: h.toDouble());
      if (img == null) throw StateError('Seite lieferte kein Bild');
      final tRender = sw.elapsedMilliseconds;
      final completer = Completer<ui.Image>();
      ui.decodeImageFromPixels(img.pixels, img.width, img.height, ui.PixelFormat.bgra8888, completer.complete);
      final ui.Image ui1 = await completer.future;
      img.dispose();
      final bytes = await ui1.toByteData(format: ui.ImageByteFormat.png);
      ui1.dispose();
      if (bytes == null) throw StateError('PNG-Erzeugung fehlgeschlagen');
      final tmp = File('${f.path}.tmp');
      await tmp.writeAsBytes(bytes.buffer.asUint8List(), flush: true);
      await tmp.rename(f.path);
      PdfPerfLog.add(
        'Vorschau ${b.title}: Öffnen ${tOpen} ms (${o.how}), Rendern ${tRender - tOpen} ms, '
        'PNG ${sw.elapsedMilliseconds - tRender} ms, ${(b.size / 1048576).toStringAsFixed(1)} MB',
      );
      notifyListeners();
    } on Object catch (e) {
      _failed.add(_name(b));
      PdfPerfLog.add('Vorschau ${b.title} FEHLER nach ${sw.elapsedMilliseconds} ms: $e');
      notifyListeners();
    } finally {
      _batchStep(_name(b));
      await o?.dispose();
    }
  }

  /// EPUB: Titelbild aus der Datei holen, auf Breite [width] verkleinern und als PNG ablegen.
  Future<void> _makeEpub(PdfBook b, File f) async {
    final raw = await PdfLabNative.read(b.uri);
    final cover = EpubCover.extract(raw);
    if (cover == null) throw StateError('kein Titelbild im EPUB');
    final codec = await ui.instantiateImageCodec(cover, targetWidth: width);
    final frame = await codec.getNextFrame();
    final bytes = await frame.image.toByteData(format: ui.ImageByteFormat.png);
    frame.image.dispose();
    codec.dispose();
    if (bytes == null) throw StateError('PNG-Erzeugung fehlgeschlagen');
    final tmp = File('${f.path}.tmp');
    await tmp.writeAsBytes(bytes.buffer.asUint8List(), flush: true);
    await tmp.rename(f.path);
  }
}
