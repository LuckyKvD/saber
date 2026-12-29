import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:saber/pages/mail/mail_send_file.dart';
import 'package:saber/pages/import/open_special.dart';
import 'package:saber/pages/ablage_feder_ui.dart';
import 'package:saber/data/ablage/ablage_feder.dart';
import 'package:saber/data/ablage/ablage_office.dart';
import 'package:saber/data/ablage/office_carry.dart';
import 'package:saber/data/crypto/local_crypto.dart';
import 'package:saber/data/doc_export.dart';
import 'package:saber/data/doc_import.dart';
import 'package:saber/data/documents.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/kino/kino_player_service.dart';
import 'package:saber/data/odf/odf_common.dart';
import 'package:saber/data/pdf_lab/pdf_lab_native.dart';
import 'package:saber/data/pptx/pptx_import.dart';
import 'package:saber/data/pptx/pptx_model.dart';
import 'package:saber/pages/pptx/pptx_viewer_page.dart';
import 'package:saber/data/pdf_library/pdf_library.dart';
import 'package:saber/data/odf/ods_io.dart';
import 'package:saber/data/odf/odt_io.dart';
import 'package:saber/data/routes.dart';
import 'package:saber/data/sheet/sheet_model.dart';
import 'package:saber/data/sheet/xlsx_io.dart';
import 'package:saber/data/sheets.dart';
import 'package:saber/main.dart';
import 'package:saber/pages/attachment_viewer.dart';
import 'package:saber/pages/move/file_finding.dart';

/// Eine von außen geöffnete Originaldatei (Dateimanager, andere App).
class ExternalFileInfo {
  const ExternalFileInfo({required this.uri, required this.name, required this.canWrite, this.mime = ''});
  final String mime;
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
  bool get isPptx => ext == 'pptx';
  bool get supported => isDoc || isSheet || isPdf || isPptx;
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
        mime: m['mime'] as String? ?? '',
      );
      await open(info);
    } catch (e, st) {
      _log.warning('Externe Datei konnte nicht übernommen werden', e, st);
      _snack('Datei konnte nicht geöffnet werden.');
    }
  }

  // ---------------------------------------------------------------- Öffnen

  Future<void> open(ExternalFileInfo info) async {
    if (SpecialFiles.handles(info.name, info.mime)) {
      final ctx = await _waitContext();
      if (ctx == null) return;
      try {
        final raw = await _channel.invokeMethod<Uint8List>('read', {'uri': info.uri});
        if (raw == null || raw.isEmpty || !ctx.mounted) throw StateError('leer');
        await SpecialFiles.open(ctx, info.name, raw, mime: info.mime);
      } catch (e) {
        _snack('„${info.name}“ konnte nicht gelesen werden.');
      }
      return;
    }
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

    if (info.isPptx) {
      try {
        final deck = await Isolate.run(() => PptxImport.parse(bytes));
        final viewCtx = kinoNavigatorKey.currentContext;
        if (viewCtx == null || !viewCtx.mounted) return;
        await PptxViewerPage.open(viewCtx, deck, info.baseName);
      } on PptxException catch (e) {
        _snack(e.message);
      } catch (e, st) {
        _log.warning('Präsentation (.pptx) konnte nicht gelesen werden', e, st);
        _snack('„${info.name}“ konnte nicht eingelesen werden.');
      }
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

    // Immer fragen, wohin gespeichert werden soll.
    final dialogCtx = kinoNavigatorKey.currentContext;
    if (dialogCtx == null) return;
    final choice = await _askChoice(dialogCtx, info, notes) ?? ExternalChoice.cancel;
    if (choice == ExternalChoice.cancel) return;

    final direct = choice == ExternalChoice.overwrite;
    if (direct) await _backup(info, bytes);

    if (!direct) {
      // Die Datei kommt unverändert in die Ablage (Ordner nach Wahl) und wird dort bearbeitet.
      try {
        final ctx = kinoNavigatorKey.currentContext;
        if (ctx == null || !ctx.mounted) return;
        final saved = await saveIntoAblage(ctx, info.name, bytes, start: info.isDoc ? FederKind.doc.root : FederKind.sheet.root);
        if (saved == null) return;
        _snack('Gespeichert in Ablage → ${saved.folder.replaceAll('/', ' → ')}.');
        final next = kinoNavigatorKey.currentContext;
        if (next != null && next.mounted) await openAblageFile(next, saved);
      } on Object catch (e) {
        _snack('Nicht in der Ablage gespeichert: $e');
      }
      return;
    }
    final path = '$workDir/${DateTime.now().millisecondsSinceEpoch}/${info.baseName}';
    // Sitzung zuerst anlegen, aber den Start-Zustand nicht zurückschreiben.
    sessions[path] = ExternalSession(info: info, path: path, skipFirst: true, original: bytes);
    if (doc != null) {
      await Documents.save(path, doc);
    } else if (wb != null) {
      await Sheets.save(path, wb);
    }
    sessions[path]?.skipFirst = false;
    App.pushLocation(info.isDoc ? RoutePaths.docPath(path) : RoutePaths.sheetPath(path));
    _snack('„${info.name}“ geöffnet – Änderungen werden direkt in die Datei gespeichert.');
  }

  /// PDFs werden nicht umgewandelt: Die Lesestube liest die Datei am Originalort, Anmerkungen speichert der
  /// bestehende sichere Anhängeweg (Sicherung, Prüfung, Rückkürzen bei Fehlern).
  Future<void> _openPdf(ExternalFileInfo info) async {
    try {
      // Von außen geöffnete PDFs (z. B. WhatsApp) stehen sonst in keinem Lesestube-Ordner: erst fragen.
      final dctx = kinoNavigatorKey.currentContext;
      if (dctx != null) {
        final what = await showDialog<String>(useRootNavigator: false, 
          context: dctx,
          builder: (d) => SimpleDialog(
            title: Text(info.name, maxLines: 2, overflow: TextOverflow.ellipsis),
            children: [
              ListTile(key: const Key('extern-pdf-mail'), leading: const Icon(Icons.mail_outline), title: const Text('Per E-Mail senden'), onTap: () => Navigator.pop(d, 'mail')),
              ListTile(key: const Key('extern-pdf-library'), leading: const Icon(Icons.local_library_outlined), title: const Text('In Lesestube ablegen'), subtitle: const Text('Ordner wählen, dann dort öffnen'), onTap: () => Navigator.pop(d, 'library')),
              ListTile(key: const Key('extern-pdf-view'), leading: const Icon(Icons.visibility_outlined), title: const Text('Nur ansehen'), subtitle: const Text('Bleibt am Originalort, nicht in der Lesestube'), onTap: () => Navigator.pop(d, 'view')),
              ...findingTiles(d, 'extern-pdf'),
              saveToTile(d, 'extern-pdf'),
            ],
          ),
        );
        if (what == null) return;
        if (what == 'mail') {
          final bytes = await PdfLabNative.read(info.uri);
          final c5 = kinoNavigatorKey.currentContext;
          if (c5 != null && c5.mounted) await sendFileByMail(c5, info.name, bytes);
          return;
        }
        if (findingChoice(what) case final kind?) {
          final bytes = await PdfLabNative.read(info.uri);
          final c3 = kinoNavigatorKey.currentContext;
          if (c3 != null && c3.mounted) await fileAsFinding(c3, kind, bytes);
          return;
        }
        if (what == 'save') {
          final bytes = await PdfLabNative.read(info.uri);
          final c4 = kinoNavigatorKey.currentContext;
          if (c4 != null && c4.mounted) await saveToChosen(c4, info.name, bytes);
          return;
        }
        if (what == 'library') {
          final bytes = await PdfLabNative.read(info.uri);
          final c2 = kinoNavigatorKey.currentContext;
          if (c2 != null && c2.mounted) await pdfToLibrary(c2, info.name, bytes);
          return;
        }
      }
      final lib = PdfLibrary.instance;
      await lib.load();
      final st = await PdfLabNative.stat(info.uri);
      final book = lib.addExternal(name: info.name, uri: info.uri, size: st.size, modified: st.modified);
      App.pushLocation('${RoutePaths.pdfRead}?key=${Uri.encodeQueryComponent(book.key)}');
      if (!info.canWrite) {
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
    return showDialog<ExternalChoice>(useRootNavigator: false, 
      context: ctx,
      barrierDismissible: false,
      builder: (c) => AlertDialog(
        title: Text('„${info.name}“ – wohin speichern?'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (notes.isNotEmpty) ...[
                const Text('Beim Öffnen fiel Feder auf:'),
                const SizedBox(height: 8),
                for (final n in shown) Text('• $n'),
                if (more > 0) Text('… und $more weitere'),
                const SizedBox(height: 12),
              ],
              Text(info.canWrite
                  ? 'In die Ablage: Du wählst den Ordner, die Datei behält ihr Format.\nOriginaldatei: Änderungen gehen direkt dorthin zurück.'
                  : 'Feder darf diese Datei nicht überschreiben. Du kannst sie in die Ablage legen und dort bearbeiten.'),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, ExternalChoice.cancel), child: const Text('Abbrechen')),
          if (info.canWrite)
            TextButton(
              onPressed: () => Navigator.pop(c, ExternalChoice.overwrite),
              child: const Text('Originaldatei bearbeiten'),
            ),
          FilledButton(
            onPressed: () => Navigator.pop(c, ExternalChoice.copy),
            child: const Text('In die Ablage'),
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
      var bytes = job();
      if (bytes.isEmpty) throw StateError('leere Datei');
      final original = s.original;
      if (original != null) bytes = OfficeCarry.apply(s.info.name, original, bytes);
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
  ExternalSession({required this.info, required this.path, this.skipFirst = false, this.original});

  /// Die Datei, wie sie geöffnet wurde: daraus kommen Eigenschaften und Design.
  final Uint8List? original;
  final ExternalFileInfo info;
  final String path;
  bool skipFirst;
  bool failed = false;
  Timer? timer;
  Uint8List Function()? pending;
}

/// Leiste über dem Editor, solange eine Originaldatei bearbeitet wird: sagt, wohin gespeichert wird,
/// und legt die Datei auf Wunsch (im selben Format) in die Ablage.
class ExternalOriginalBar extends StatefulWidget {
  const ExternalOriginalBar({super.key, required this.path, required this.content});

  /// Pfad der Arbeitskopie, wie ihn der Editor führt.
  final String path;

  /// Der aktuelle Stand des Editors im Feder-Format.
  final String Function() content;

  @override
  State<ExternalOriginalBar> createState() => _ExternalOriginalBarState();
}

class _ExternalOriginalBarState extends State<ExternalOriginalBar> {
  var _busy = false;

  Future<void> _convert(ExternalFileInfo info) async {
    setState(() => _busy = true);
    // Die Editoren bringen nicht alle denselben Scaffold mit: Meldungen über den Haupt-Navigator.
    void say(String text) => ExternalFiles.instance._snack(text);
    final kind = info.isDoc ? FederKind.doc : FederKind.sheet;
    try {
      final bytes = AblageOffice.write(info.name, Uint8List.fromList(utf8.encode(widget.content())));
      final saved = await saveIntoAblage(context, info.name, bytes, start: kind.root);
      if (saved == null || !mounted) {
        if (mounted) setState(() => _busy = false);
        return;
      }
      say('Gespeichert in Ablage → ${saved.folder.replaceAll('/', ' → ')}. „${info.name}“ behält den Stand bis eben.');
      // Die Originaldatei schließen, damit dort niemand versehentlich weiterschreibt.
      Navigator.of(context).pop();
      final root = kinoNavigatorKey.currentContext;
      if (root != null && root.mounted) await openAblageFile(root, saved);
    } on Object catch (e) {
      say('Kopie nicht angelegt: $e');
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = ExternalFiles.instance.sessions[widget.path];
    if (session == null) return const SizedBox.shrink();
    final cs = Theme.of(context).colorScheme;
    return Material(
      color: cs.secondaryContainer,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 8, 4),
        child: Row(
          children: [
            Expanded(
              child: Text(
                'Du bearbeitest die Originaldatei „${session.info.name}“.',
                maxLines: 2,
                style: TextStyle(color: cs.onSecondaryContainer),
              ),
            ),
            const SizedBox(width: 8),
            FilledButton.tonal(
              key: const Key('extern-to-feder'),
              onPressed: _busy ? null : () => _convert(session.info),
              child: const Text('In die Ablage'),
            ),
          ],
        ),
      ),
    );
  }
}
