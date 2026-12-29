import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:printing/printing.dart';
import 'package:saber/data/ablage/ablage_feder.dart';
import 'package:saber/data/ablage/ablage_ref.dart';
import 'package:saber/data/ablage/ablage_store.dart';
import 'package:saber/data/ablage/ablage_use.dart';
import 'package:saber/data/doc_export.dart';
import 'package:saber/data/doc_images.dart';
import 'package:saber/data/doc_import.dart';
import 'package:saber/data/documents.dart';
import 'package:saber/data/odf/ods_io.dart';
import 'package:saber/data/odf/odt_io.dart';
import 'package:saber/data/pptx/pptx_export.dart';
import 'package:saber/data/pptx/pres_codec.dart';
import 'package:saber/data/sheet/sheet_image.dart';
import 'package:saber/data/sheet/sheet_model.dart';
import 'package:saber/data/sheet/xlsx_io.dart';
import 'package:saber/data/sheets.dart';
import 'package:saber/pages/ablage_feder_ui.dart';
import 'package:saber/pages/document/doc_image_picker.dart';
import 'package:saber/pages/import/attach_shared.dart';
import 'package:saber/pages/mail/share_or_mail.dart';

typedef UseFile = ({String name, Uint8List bytes});

const _maxPdfPages = 30;

String _ext(String name) => name.contains('.') ? name.substring(name.lastIndexOf('.') + 1).toLowerCase() : '';

/// Feder-eigene Formate kann der Empfänger nicht öffnen: Dokument, Tabelle und Präsentation
/// gehen als Word-, Excel- bzw. .pptx-Datei hinaus, alles andere unverändert.
UseFile readableForMail(UseFile f) {
  final base = f.name.contains('.') ? f.name.substring(0, f.name.lastIndexOf('.')) : f.name;
  return switch (FederKind.ofName(f.name)) {
    FederKind.doc => (name: '$base.docx', bytes: DocxExport.bytes(FederDoc.fromBytes(f.bytes))),
    FederKind.sheet => (name: '$base.xlsx', bytes: XlsxExport.build(Workbook.fromJsonString(utf8.decode(f.bytes)))),
    FederKind.pres => (name: '$base.pptx', bytes: PptxExport.build(PresCodec.decodeBytes(f.bytes))),
    null => f,
  };
}

/// „Verwenden in …“: fragt das Ziel. Gibt `'mail'`, `'doc'`, `'sheet'`, `'task'`, `'event'` oder null zurück.
Future<String?> askAblageUse(BuildContext context, List<String> names) {
  final doc = names.every((n) => AblageUse.intoDoc(_ext(n)));
  final sheet = names.every((n) => AblageUse.intoSheet(_ext(n)));
  return showModalBottomSheet<String>(
    useRootNavigator: false,
    context: context,
    builder: (x) => SafeArea(
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(title: Text(names.length == 1 ? names.first : '${names.length} Dateien', maxLines: 2, overflow: TextOverflow.ellipsis)),
            ListTile(key: const Key('use-mail'), leading: const Icon(Icons.mail_outline), title: const Text('E-Mail (als Anhang)'), onTap: () => Navigator.pop(x, 'mail')),
            ListTile(key: const Key('use-doc'), enabled: doc, leading: const Icon(Icons.description_outlined), title: const Text('Dokument'), subtitle: doc ? null : const Text('Dieser Dateityp lässt sich nicht einfügen.'), onTap: () => Navigator.pop(x, 'doc')),
            ListTile(key: const Key('use-sheet'), enabled: sheet, leading: const Icon(Icons.table_chart_outlined), title: const Text('Tabelle'), subtitle: sheet ? null : const Text('Dieser Dateityp lässt sich nicht einfügen.'), onTap: () => Navigator.pop(x, 'sheet')),
            ListTile(key: const Key('use-task'), leading: const Icon(Icons.task_alt), title: const Text('Aufgabe (anhängen)'), onTap: () => Navigator.pop(x, 'task')),
            ListTile(key: const Key('use-event'), leading: const Icon(Icons.event_outlined), title: const Text('Termin (anhängen)'), onTap: () => Navigator.pop(x, 'event')),
          ],
        ),
      ),
    ),
  );
}

/// Bringt die entschlüsselten [files] an das gewählte Ziel.
Future<void> useAblageFiles(BuildContext context, String target, List<UseFile> files) async {
  try {
    switch (target) {
      case 'mail':
        await _viaTemp(context, [for (final f in files) readableForMail(f)], (paths) => mailFiles(context, paths));
      case 'task' || 'event':
        await _viaTemp(context, files, (paths) => attachShared(context, paths, task: target == 'task'));
      case 'doc':
        await _into(context, files, FederKind.doc);
      case 'sheet':
        await _into(context, files, FederKind.sheet);
    }
  } on Object catch (e) {
    if (context.mounted) ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text('Das hat nicht geklappt: $e')));
  }
}

/// Mail und Anhänge brauchen Pfade: Klartext nur kurz im privaten Zwischenspeicher, danach gelöscht.
Future<void> _viaTemp(BuildContext context, List<UseFile> files, Future<void> Function(List<String> paths) run) async {
  final dir = await (await getTemporaryDirectory()).createTemp('ablage-use');
  try {
    final paths = <String>[];
    for (var i = 0; i < files.length; i++) {
      final sub = await Directory('${dir.path}/$i').create();
      final f = File('${sub.path}/${files[i].name.replaceAll('/', '_')}');
      await f.writeAsBytes(files[i].bytes);
      paths.add(f.path);
    }
    await run(paths);
  } finally {
    try {
      await dir.delete(recursive: true);
    } on FileSystemException {
      // der Zwischenspeicher wird auch von Android geleert
    }
  }
}

/// Fragt „neu“ oder ein vorhandenes Dokument bzw. eine Tabelle. `(null, true)` = neu.
Future<({AblageDoc? doc, bool fresh})?> _askTarget(BuildContext context, FederKind kind) async {
  final all = await AblageRef.list(kind);
  if (!context.mounted) return null;
  final title = kind == FederKind.doc ? 'In welches Dokument?' : 'In welche Tabelle?';
  return showModalBottomSheet<({AblageDoc? doc, bool fresh})>(
    useRootNavigator: false,
    context: context,
    isScrollControlled: true,
    builder: (x) => SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(x).height * 0.8),
        child: ListView(
          shrinkWrap: true,
          children: [
            ListTile(title: Text(title)),
            ListTile(key: const Key('use-new'), leading: const Icon(Icons.add), title: Text(kind == FederKind.doc ? 'Neues Dokument' : 'Neue Tabelle'), onTap: () => Navigator.pop(x, (doc: null, fresh: true))),
            for (final d in all) ListTile(title: Text(AblageRef.title(d.name)), subtitle: d.folder.isEmpty ? null : Text(d.folder), onTap: () => Navigator.pop(x, (doc: d, fresh: false))),
          ],
        ),
      ),
    ),
  );
}

Future<void> _into(BuildContext context, List<UseFile> files, FederKind kind) async {
  final target = await _askTarget(context, kind);
  if (target == null || !context.mounted) return;

  if (target.fresh) {
    final Uint8List bytes;
    if (kind == FederKind.doc) {
      final doc = FederDoc();
      await _fillDoc(doc, files);
      bytes = doc.toBytes();
    } else {
      final wb = Workbook();
      await _fillSheet(wb, files);
      bytes = Uint8List.fromList(utf8.encode(wb.toJsonString()));
    }
    if (!context.mounted) return;
    final first = files.first.name;
    final base = first.contains('.') ? first.substring(0, first.lastIndexOf('.')) : first;
    final saved = await saveIntoAblage(context, '$base${kind.extension}', bytes, start: kind == FederKind.doc ? 'Dokumente' : 'Tabellen');
    if (saved == null || !context.mounted) return;
    await openAblageFile(context, saved);
    return;
  }

  await editAblageDoc(
    context,
    target.doc!,
    openEditor: (path) async {
      if (kind == FederKind.doc) {
        final doc = await Documents.load(path);
        await _fillDoc(doc, files);
        await Documents.save(path, doc);
      } else {
        final wb = await Sheets.load(path);
        await _fillSheet(wb, files);
        await Sheets.save(path, wb);
      }
      if (context.mounted) await openFederEditor(context, target.doc!.name, path);
    },
  );
}

/// Bild oder PDF-Seiten als vorbereitete Bilder.
Future<List<PreparedImage>> _pictures(UseFile f) async {
  final out = <PreparedImage>[];
  if (_ext(f.name) == 'pdf') {
    await for (final page in Printing.raster(f.bytes, dpi: 120)) {
      final img = await prepareDocImage(await page.toPng());
      if (img != null) out.add(img);
      if (out.length >= _maxPdfPages) break;
    }
  } else {
    final img = await prepareDocImage(f.bytes);
    if (img != null) out.add(img);
  }
  if (out.isEmpty) throw FormatException('„${f.name}“ ließ sich nicht lesen.');
  return out;
}

Future<void> _fillDoc(FederDoc doc, List<UseFile> files) async {
  const maxW = 450.0;
  for (final f in files) {
    final ext = _ext(f.name);
    if (ext == 'pdf' || AblageUse.images.contains(ext)) {
      for (final img in await _pictures(f)) {
        final w = math.min(maxW, img.width * 0.75);
        AblageUse.appendImage(doc, newDocImageId(), DocImage(data: img.data, ext: img.ext, wPt: w, hPt: w * img.height / math.max(1, img.width)));
      }
    } else if (ext == 'docx') {
      AblageUse.appendDoc(doc, DocxImport.parse(f.bytes).doc);
    } else if (ext == 'odt') {
      AblageUse.appendDoc(doc, OdtImport.parse(f.bytes).doc);
    } else if (ext == 'fdoc') {
      AblageUse.appendDoc(doc, FederDoc.fromBytes(f.bytes));
    } else {
      AblageUse.appendText(doc, AblageUse.decodeText(f.bytes));
    }
  }
}

Future<void> _fillSheet(Workbook wb, List<UseFile> files) async {
  for (final f in files) {
    final ext = _ext(f.name);
    final sheet = wb.sheets.first;
    if (ext == 'pdf' || AblageUse.images.contains(ext)) {
      var y = (sheet.maxRow + 2) * 24.0 + sheet.images.fold<double>(0, (a, i) => math.max(a, i.y + i.h));
      for (final img in await _pictures(f)) {
        const w = 300.0;
        final h = w * img.height / math.max(1, img.width);
        sheet.images.add(SheetImage(bytes: img.data, ext: img.ext, x: 24, y: y, w: w, h: h));
        y += h + 16;
      }
    } else if (ext == 'xlsx') {
      AblageUse.appendSheets(wb, XlsxImport.parse(f.bytes).workbook);
    } else if (ext == 'ods') {
      AblageUse.appendSheets(wb, OdsImport.parse(f.bytes).workbook);
    } else if (ext == 'ftab') {
      AblageUse.appendSheets(wb, Workbook.fromJsonString(AblageUse.decodeText(f.bytes)));
    } else {
      AblageUse.appendRows(sheet, AblageUse.rowsOf(ext, AblageUse.decodeText(f.bytes)));
    }
  }
}
