import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:saber/data/crypto/local_crypto.dart';
import 'package:saber/data/doc_export.dart';
import 'package:saber/data/doc_import.dart';
import 'package:saber/data/documents.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/kino/kino_player_service.dart';
import 'package:saber/data/odf/odf_common.dart';
import 'package:saber/data/pdf_lab/pdf_fd_reader.dart';
import 'package:saber/data/pdf_lab/pdf_lab_native.dart';
import 'package:saber/data/pdf_library/pdf_library.dart';
import 'package:saber/data/odf/ods_io.dart';
import 'package:saber/data/odf/odt_io.dart';
import 'package:saber/data/routes.dart';
import 'package:saber/data/sheet/sheet_model.dart';
import 'package:saber/data/sheet/xlsx_io.dart';
import 'package:saber/data/sheets.dart';
import 'package:saber/main.dart';

/// Eine von außen geöffnete Originaldatei (Dateimanager, andere App).
class ExternalFileInfo {
  const ExternalFileInfo({required this.uri, required this.name, required this.canWrite});
  final String uri;
  final String name;
  final bool canWrite;

  String get ext {
    final i = name.lastIndexOf('.');
    return i < 0 ? '' : name.substring(i + 1).toLowerCase();
  }

  String get baseName {
    final i = name.lastIndexOf('.');
    final b = i <= 0 ? name : name.substring(0, i);
    final clean = b.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_').trim();
    return clean.isEmpty ? 'Datei' : clean;
  }

  bool get isDoc => ext == 'docx' || ext == 'odt';
  bool get isSheet => ext == 'xlsx' || ext == 'ods';
  bool get isPdf => ext == 'pdf';
  bool get supported => isDoc || isSheet || isPdf;
}

enum ExternalChoice { copy, overwrite, cancel }

/// Word-, Excel- und OpenDocument-Dateien direkt öffnen und ins Original zurückschreiben.
///
/// Arbeitsprinzip: Die Datei wird gelesen und in die interne Arbeitsform umgewandelt (Ordner `/_Extern`, nicht
/// synchronisiert, nicht in „Zuletzt“). Jedes Speichern im Editor schreibt – leicht verzögert – die Datei im
/// Originalformat zurück. Vor dem ersten Schreiben liegt eine verschlüsselte Sicherung des Originals auf dem Gerät.
/// Gibt es beim Einlesen Verluste (Hinweise) oder fehlt die Schreibberechtigung, wird nie stillschweigend
/// überschrieben, sondern gefragt.
class ExternalFiles with WidgetsBindingObserver {
  ExternalFiles._();

  static final _log = Logger('ExternalFiles');
  static const _channel = MethodChannel('de.luckykvd.feder/extfile');
  static const workDir = '/_Extern';
  static const _backupKeep = 3;
  static const _debounce = Duration(seconds: 2);

  static final instance = ExternalFiles._();
  static bool _started = false;

  /// Arbeitskopie (Pfad ohne Endung) → Original.
  @visibleForTesting
  final sessions = <String, ExternalSession>{};
  Future<void> _chain = Future.value();

  static Future<void> init() async {
    if (_started) return;
    _started = true;
    if (!Platform.isAndroid) return;
    await instance._purgeWorkDir();
    unawaited(instance._purgePdfTemp());
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'opened') unawaited(instance.check());
      return null;
    });
    hookSaves();
    WidgetsBinding.instance.addObserver(instance);
    // Kaltstart: Oberfläche braucht einen Moment, bevor Dialoge und Navigation möglich sind.
    unawaited(Future.delayed(const Duration(milliseconds: 800), instance.check));
  }

  /// Hängt das Zurückschreiben an das Speichern der Editoren.
  static void hookSaves() {
    Documents.onSaved = (path, doc) => instance._scheduleDoc(path, doc);
    Sheets.onSaved = (path, wb) => instance._scheduleSheet(path, wb);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused || state == AppLifecycleState.detached) {
      unawaited(flush());
    }
  }

  /// Schreibt wartende Änderungen sofort zurück.
  Future<void> flush() async {
    for (final s in sessions.values) {
      s.timer?.cancel();
      s.timer = null;
      final job = s.pending;
      if (job != null) _enqueue(s, job);
    }
    await _chain;
  }

  Future<void> check() async {
    try {
      final m = await _channel.invokeMapMethod<String, dynamic>('take');
      if (m == null) return;
      final info = ExternalFileInfo(
        uri: m['uri'] as String,
        name: m['name'] as String,
        canWrite: m['canWrite'] == true,
      );
      await open(info);
    } catch (e, st) {
      _log.warning('Externe Datei konnte nicht übernommen werden', e, st);
      _snack('Datei konnte nicht geöffnet werden.');
    }
  }

  // ---------------------------------------------------------------- Öffnen

  Future<void> open(ExternalFileInfo info) async {
    if (!info.supported) return;
    final ctx = await _waitContext();
    if (ctx == null) return;

    if (info.isPdf) {
      await _openPdf(info);
      return;
    }

    final Uint8List bytes;
    try {
      final raw = await _channel.invokeMethod<Uint8List>('read', {'uri': info.uri});
      if (raw == null || raw.isEmpty) throw StateError('leer');
      bytes = raw;
    } catch (e) {
      _snack('„${info.name}“ konnte nicht gelesen werden.');
      return;
    }

    FederDoc? doc;
    Workbook? wb;
    var notes = <String>[];
    try {
      switch (info.ext) {
        case 'docx':
          final r = DocxImport.parse(bytes);
          doc = r.doc;
          notes = r.notes;
        case 'odt':
          final r = OdtImport.parse(bytes);
          doc = r.doc;
          notes = r.notes;
        case 'xlsx':
          final r = XlsxImport.parse(bytes);
          wb = r.workbook;
          notes = r.notes;
        case 'ods':
          final r = OdsImport.parse(bytes);
          wb = r.workbook;
          notes = r.notes;
      }
    } on DocxImportException catch (e) {
      _snack(e.message);
      return;
    } on XlsxException catch (e) {
      _snack(e.message);
      return;
    } on OdfException catch (e) {
      _snack(e.message);
      return;
    } catch (e, st) {
      _log.warning('Import fehlgeschlagen', e, st);
      _snack('„${info.name}“ konnte nicht eingelesen werden.');
      return;
    }

    // Verluste oder fehlende Schreibrechte: nie stillschweigend ins Original schreiben.
    var choice = ExternalChoice.overwrite;
    if (notes.isNotEmpty || !info.canWrite) {
      final dialogCtx = kinoNavigatorKey.currentContext;
      if (dialogCtx == null) return;
      choice = await _askChoice(dialogCtx, info, notes) ?? ExternalChoice.cancel;
    }
    if (choice == ExternalChoice.cancel) return;

    final direct = choice == ExternalChoice.overwrite;
    if (direct) await _backup(info, bytes);

    final String path;
    if (direct) {
      path = '$workDir/${DateTime.now().millisecondsSinceEpoch}/${info.baseName}';
    } else {
      path = info.isDoc
          ? Documents.uniquePath(Documents.root, info.baseName)
          : Sheets.uniquePath(Sheets.root, info.baseName);
    }
    if (direct) {
      // Sitzung zuerst anlegen, aber den Start-Zustand nicht zurückschreiben.
      sessions[path] = ExternalSession(info: info, path: path, skipFirst: true);
    }
    if (doc != null) {
      await Documents.save(path, doc);
    } else if (wb != null) {
      await Sheets.save(path, wb);
    }
    sessions[path]?.skipFirst = false;
    App.pushLocation(info.isDoc ? RoutePaths.docPath(path) : RoutePaths.sheetPath(path));
    if (direct) {
      _snack('„${info.name}“ geöffnet – Änderungen werden direkt in die Datei gespeichert.');
    } else {
      _snack('Kopie in Feder angelegt – das Original bleibt unverändert.');
    }
  }

  /// PDFs werden nicht umgewandelt: Die Lesestube liest die Datei am Originalort, Anmerkungen speichert der
  /// bestehende sichere Anhängeweg (Sicherung, Prüfung, Rückkürzen bei Fehlern).
  Future<void> _openPdf(ExternalFileInfo info) async {
    try {
      final lib = PdfLibrary.instance;
      await lib.load();
      final st = await PdfLabNative.stat(info.uri);
      var uri = info.uri;
      var size = st.size;
      var modified = st.modified;
      var readOnlyCopy = false;
      // Prüfen, ob die Datei wirklich wahlfrei lesbar ist und mit %PDF beginnt (Datenströme wie bei WhatsApp scheitern hier).
      if (size <= 0 || !await _randomAccessOk(info.uri, size)) {
        // Anbieter ohne Größe oder ohne wahlfreien Zugriff (Pipe): Kopie im Zwischenspeicher lesen.
        final raw = await _channel.invokeMethod<Uint8List>('read', {'uri': info.uri});
        if (raw == null || raw.isEmpty) throw StateError('leer');
        if (!_looksLikePdf(raw)) {
          _snack('„${info.name}“ ist keine gültige PDF-Datei.');
          return;
        }
        final dir = Directory(p.join((await getTemporaryDirectory()).path, 'extern-pdf'));
        await dir.create(recursive: true);
        final f = File(p.join(dir.path, '${DateTime.now().millisecondsSinceEpoch}-${info.baseName}.pdf'));
        await f.writeAsBytes(raw, flush: true);
        uri = Uri.file(f.path).toString();
        size = raw.length;
        modified = DateTime.now().millisecondsSinceEpoch;
        readOnlyCopy = true;
      }
      final book = lib.addExternal(name: info.name, uri: uri, size: size, modified: modified);
      App.pushLocation('${RoutePaths.pdfRead}?key=${Uri.encodeQueryComponent(book.key)}');
      if (readOnlyCopy) {
        _snack('Nur Lesen: Die Datei wurde als Kopie geöffnet, Anmerkungen gehen nicht ins Original.');
      } else if (!info.canWrite) {
        _snack('Nur Lesen: Anmerkungen können in dieser Datei nicht gespeichert werden.');
      }
    } catch (e, st) {
      _log.warning('PDF konnte nicht geöffnet werden', e, st);
      _snack('„${info.name}“ konnte nicht geöffnet werden.');
    }
  }

  Future<ExternalChoice?> _askChoice(BuildContext ctx, ExternalFileInfo info, List<String> notes) {
    final shown = notes.take(8).toList();
    final more = notes.length - shown.length;
    return showDialog<ExternalChoice>(
      context: ctx,
      barrierDismissible: false,
      builder: (c) => AlertDialog(
        title: Text('„${info.name}“ öffnen'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (notes.isNotEmpty) ...[
                const Text('Diese Teile kann Feder nicht übernehmen und würden beim Zurückschreiben fehlen:'),
                const SizedBox(height: 8),
                for (final n in shown) Text('• $n'),
                if (more > 0) Text('… und $more weitere'),
                const SizedBox(height: 12),
              ],
              if (!info.canWrite)
                const Text('Feder darf diese Datei nicht überschreiben (keine Schreibberechtigung).'),
              if (info.canWrite && notes.isNotEmpty)
                const Text('Empfehlung: als Kopie bearbeiten. Das Original bleibt dann unverändert.'),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, ExternalChoice.cancel), child: const Text('Abbrechen')),
          if (info.canWrite)
            TextButton(
              onPressed: () => Navigator.pop(c, ExternalChoice.overwrite),
              child: const Text('Original überschreiben'),
            ),
          FilledButton(
            onPressed: () => Navigator.pop(c, ExternalChoice.copy),
            child: const Text('Als Kopie bearbeiten'),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------- Zurückschreiben

  void _scheduleDoc(String path, FederDoc doc) {
    final s = sessions[path];
    if (s == null || s.skipFirst) return;
    _schedule(s, () => s.info.ext == 'odt' ? OdtExport.build(doc) : DocxExport.bytes(doc));
  }

  void _scheduleSheet(String path, Workbook wb) {
    final s = sessions[path];
    if (s == null || s.skipFirst) return;
    _schedule(s, () => s.info.ext == 'ods' ? OdsExport.build(wb) : XlsxExport.build(wb));
  }

  void _schedule(ExternalSession s, Uint8List Function() build) {
    s.pending = build;
    s.timer?.cancel();
    s.timer = Timer(_debounce, () {
      s.timer = null;
      final job = s.pending;
      if (job != null) _enqueue(s, job);
    });
  }

  void _enqueue(ExternalSession s, Uint8List Function() job) {
    s.pending = null;
    _chain = _chain.then((_) => _writeBack(s, job)).catchError((Object e, StackTrace st) {
      _log.warning('Zurückschreiben fehlgeschlagen', e, st);
    });
  }

  Future<void> _writeBack(ExternalSession s, Uint8List Function() job) async {
    try {
      final bytes = job();
      if (bytes.isEmpty) throw StateError('leere Datei');
      final ok = await _channel.invokeMethod<bool>('write', {'uri': s.info.uri, 'bytes': bytes}) ?? false;
      if (!ok) throw StateError('Schreiben abgelehnt');
      s.failed = false;
    } catch (e) {
      if (!s.failed) {
        _snack('„${s.info.name}“ konnte nicht gespeichert werden. Deine Änderungen bleiben in Feder erhalten.');
      }
      s.failed = true;
      rethrow;
    }
  }

  // ------------------------------------------------------------ Aufräumen

  Future<void> _backup(ExternalFileInfo info, Uint8List bytes) async {
    try {
      final base = await getApplicationSupportDirectory();
      final dir = Directory(p.join(base.path, 'extern-backup'));
      await dir.create(recursive: true);
      await LocalCrypto.ensureReady();
      final data = LocalCrypto.isActive ? await LocalCrypto.encrypt(bytes) : bytes;
      final safe = info.name.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
      final stamp = DateTime.now().millisecondsSinceEpoch;
      await File(p.join(dir.path, '$safe.$stamp.bak')).writeAsBytes(data, flush: true);
      final mine = dir
          .listSync()
          .whereType<File>()
          .where((f) => p.basename(f.path).startsWith('$safe.'))
          .toList()
        ..sort((a, b) => b.path.compareTo(a.path));
      for (final old in mine.skip(_backupKeep)) {
        try {
          old.deleteSync();
        } catch (_) {}
      }
    } catch (e, st) {
      _log.warning('Sicherung des Originals fehlgeschlagen', e, st);
    }
  }

  /// PDF-Kopf (`%PDF-`) irgendwo in den ersten 1024 Byte, wie es auch PDF-Leser tolerieren.
  @visibleForTesting
  static bool looksLikePdf(Uint8List b) => _looksLikePdf(b);

  static bool _looksLikePdf(Uint8List b) {
    final n = b.length < 1024 ? b.length : 1024;
    for (var i = 0; i + 5 <= n; i++) {
      if (b[i] == 0x25 && b[i + 1] == 0x50 && b[i + 2] == 0x44 && b[i + 3] == 0x46 && b[i + 4] == 0x2D) return true;
    }
    return false;
  }

  /// Liest Anfang und letztes Byte über den Dateideskriptor. Schlägt das fehl, ist die Datei nicht wahlfrei lesbar.
  Future<bool> _randomAccessOk(String uri, int size) async {
    try {
      final fd = await PdfLabNative.openFd(uri);
      try {
        final rd = PdfFdReader(fd);
        final head = rd.bytesAt(0, size < 1024 ? size : 1024);
        rd.bytesAt(size - 1, 1);
        return _looksLikePdf(head);
      } finally {
        await PdfLabNative.closeFd(fd);
      }
    } catch (_) {
      return false;
    }
  }

  Future<void> _purgePdfTemp() async {
    try {
      final d = Directory(p.join((await getTemporaryDirectory()).path, 'extern-pdf'));
      if (d.existsSync()) await d.delete(recursive: true);
    } catch (_) {}
  }

  Future<void> _purgeWorkDir() async {
    try {
      final d = Directory('${FileManager.documentsDirectory}$workDir');
      if (d.existsSync()) await d.delete(recursive: true);
    } catch (e) {
      _log.warning('Arbeitsordner nicht aufgeräumt: $e');
    }
  }

  // --------------------------------------------------------------- Hilfen

  Future<BuildContext?> _waitContext() async {
    for (var i = 0; i < 40; i++) {
      final c = kinoNavigatorKey.currentContext;
      if (c != null) return c;
      await Future.delayed(const Duration(milliseconds: 250));
    }
    return null;
  }

  void _snack(String text) {
    final c = kinoNavigatorKey.currentContext;
    if (c == null) return;
    ScaffoldMessenger.maybeOf(c)?.showSnackBar(SnackBar(content: Text(text)));
  }
}

class ExternalSession {
  ExternalSession({required this.info, required this.path, this.skipFirst = false});
  final ExternalFileInfo info;
  final String path;
  bool skipFirst;
  bool failed = false;
  Timer? timer;
  Uint8List Function()? pending;
}
