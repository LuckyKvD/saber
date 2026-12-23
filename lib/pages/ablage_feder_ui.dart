import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show listEquals;
import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';
import 'package:saber/data/routes.dart';
import 'package:saber/data/ablage/ablage_drop.dart';
import 'package:saber/data/ablage/ablage_feder.dart';
import 'package:saber/data/ablage/edit_sessions.dart';
import 'package:saber/data/ablage/ablage_feder_files.dart';
import 'package:saber/data/ablage/ablage_service.dart';
import 'package:saber/data/ablage/ablage_store.dart';
import 'package:saber/data/doc_export.dart';
import 'package:saber/data/documents.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/pdf_lab/pdf_lab_native.dart';
import 'package:saber/data/pdf_library/pdf_library.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/data/sheet/xlsx_io.dart';
import 'package:saber/data/sheets.dart';
import 'package:saber/pages/ablage_folder_picker.dart';

void _snack(BuildContext c, String m) {
  if (c.mounted) ScaffoldMessenger.of(c).showSnackBar(SnackBar(content: Text(m)));
}

/// Verschiebt ein Feder-Dokument oder eine -Tabelle in die Ablage.
/// Ablauf: Ziel wählen → in die Ablage schreiben und dort zurücklesen und prüfen → erst dann lokal löschen.
/// Gibt `true` zurück, wenn das Original in Feder gelöscht wurde.
/// Mittelfenster für Dinge, die man nicht übersehen darf (Fehler, Konflikte). Erfolg bleibt eine kurze Meldung unten.
Future<void> _problem(BuildContext c, String title, String text) async {
  if (!c.mounted) return;
  await showDialog<void>(
    useRootNavigator: false,
    context: c,
    builder: (x) => AlertDialog(title: Text(title), content: Text(text), actions: [TextButton(onPressed: () => Navigator.pop(x), child: const Text('OK'))]),
  );
}

Future<bool> moveFederFileToAblage(BuildContext context, {required FederKind kind, required String path}) async {
  // [path] ohne Endung, z. B. /Dokumente/Ordner/Name
  if (!AblageService.unlocked || !AblageService.hasLocation) {
    _snack(context, 'Die Ablage ist noch nicht eingerichtet (Einstellungen → Ablage).');
    return false;
  }
  final file = '$path${kind.extension}';
  final name = file.substring(file.lastIndexOf('/') + 1);
  AblageStore store;
  List<AblageDoc> docs;
  try {
    store = await AblageService.open();
    docs = (await store.scan(cloudOnlyOk: !stows.ablageKeepLocal.value)).docs;
  } on Object catch (e) {
    _snack(context, 'Ablage nicht lesbar: $e');
    return false;
  }
  if (!context.mounted) return false;
  final rel = path.substring(kind.root.length + 1);
  final sub = rel.contains('/') ? rel.substring(0, rel.lastIndexOf('/')) : '';
  final folder = await pickAblageFolder(context, docs, start: sub.isEmpty ? kind.root : '${kind.root}/$sub', confirm: 'Hierher ablegen');
  if (folder == null || !context.mounted) return false;
  final office = stows.ablageOfficeCopy.value;
  final ok = await showDialog<bool>(
    useRootNavigator: false,
    context: context,
    builder: (c) => AlertDialog(
      title: const Text('In die Ablage verschieben?'),
      content: Text(
        '„$name“ wird verschlüsselt in „${folder.isEmpty ? 'Ablage' : folder}“ abgelegt und geprüft. '
        'Erst danach wird es hier in ${kind.root} gelöscht.${office ? '\nZusätzlich kommt eine Kopie als ${kind == FederKind.doc ? 'Word' : 'Excel'} dazu.' : ''}',
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Abbrechen')),
        TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('Verschieben')),
      ],
    ),
  );
  if (ok != true || !context.mounted) return false;
  final msg = ValueNotifier<String>('Lege „$name“ ab …');
  unawaited(
    showDialog<void>(
      useRootNavigator: false,
      barrierDismissible: false,
      context: context,
      builder: (x) => AlertDialog(
        content: ValueListenableBuilder<String>(
          valueListenable: msg,
          builder: (_, v, _) => Row(children: [const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2)), const SizedBox(width: 16), Expanded(child: Text(v))]),
        ),
      ),
    ),
  );
  String? fail;
  var deleted = false;
  try {
    final bytes = await FileManager.readFile(file);
    if (bytes == null || bytes.isEmpty) throw const AblageException('Die Datei ist leer oder nicht lesbar. Nichts wurde verändert.');
    String? offName;
    Uint8List? offBytes;
    // Präsentationen kommen nie auf diesem Weg hierher (nur die alten Listen für Dokumente und Tabellen).
    if (office && kind != FederKind.pres) {
      try {
        final base = name.substring(0, name.length - kind.extension.length);
        if (kind == FederKind.doc) {
          offBytes = DocxExport.bytes(await Documents.load(path));
          offName = '$base.docx';
        } else {
          offBytes = XlsxExport.build(await Sheets.load(path));
          offName = '$base.xlsx';
        }
      } on Object {
        // Die Kopie ist nur Zugabe; ohne sie wird trotzdem sicher abgelegt
      }
    }
    final stat = FileManager.getFile(file);
    final modified = stat.existsSync() ? stat.lastModifiedSync().millisecondsSinceEpoch : DateTime.now().millisecondsSinceEpoch;
    await AblageFeder.put(store, name: name, bytes: bytes, folder: folder, existing: docs, modified: modified, officeName: offName, officeBytes: offBytes);
    // add() hat den Inhalt entschlüsselt zurückgelesen und gegen die Prüfsumme verglichen; erst jetzt wird lokal gelöscht.
    msg.value = 'Lösche lokale Datei …';
    await FileManager.deleteFile(file);
    deleted = true;
  } on Object catch (e) {
    fail = '$e';
  } finally {
    if (context.mounted) Navigator.of(context).pop();
    msg.dispose();
  }
  if (fail != null) {
    await _problem(
      context,
      deleted ? 'Abgelegt, aber nicht gelöscht' : 'Nicht verschoben',
      deleted ? 'Die Datei liegt sicher in der Ablage, die lokale Datei konnte aber nicht gelöscht werden: $fail' : 'Die Datei ist unverändert in Feder geblieben. Grund: $fail',
    );
    return deleted;
  }
  AblageAuto.requestSoon();
  _snack(context, '„$name“ liegt jetzt in der Ablage.');
  return true;
}

/// Öffnet ein Feder-Dokument oder eine -Tabelle aus der Ablage zum Bearbeiten.
/// [openEditor] zeigt den Editor der Arbeitskopie (Pfad ohne Endung) und kehrt zurück, wenn er geschlossen wird.
/// Danach wird eine Änderung als neue Fassung zurückgeschrieben; die alte Fassung bleibt erhalten.
Future<void> editAblageDoc(
  BuildContext context,
  AblageDoc d, {
  required Future<void> Function(String pathWithoutExt) openEditor,
}) async {
  const files = FileManagerFederFiles();
  final store = await AblageService.open();
  final edits = await AblageService.edits();
  AblageEdit edit;
  try {
    // Die Liste kann veraltet sein: immer mit dem aktuellen Stand beginnen.
    var doc = d;
    if (!d.conflictCopy) {
      final now = (await store.scan(cloudOnlyOk: !stows.ablageKeepLocal.value)).docs;
      doc = now.where((x) => x.id == d.id && !x.conflictCopy).firstOrNull ?? d;
    }
    edit = await AblageFeder.startEdit(store, doc, files, edits);
  } on Object catch (e) {
    await _problem(context, 'Nicht geöffnet', '$e');
    return;
  }
  final path = edit.workPath.substring(0, edit.workPath.length - edit.kind.extension.length);
  EditSessions.open(path);
  try {
    await openEditor(path);
  } finally {
    EditSessions.close(path);
  }
  // Erst wenn der Editor wirklich zu und fertig gespeichert ist.
  await EditSessions.closed(path);
  await finishAblageEdit(context, edit);
}

/// Schließt eine Bearbeitung ab und meldet das Ergebnis.
Future<void> finishAblageEdit(BuildContext context, AblageEdit edit, {bool quiet = false}) async {
  try {
    final store = await AblageService.open();
    final edits = await AblageService.edits();
    final docs = (await store.scan(cloudOnlyOk: !stows.ablageKeepLocal.value)).docs;
    final r = await AblageFeder.finishEdit(store, edit, const FileManagerFederFiles(), edits, docs);
    if (const {EditOutcome.saved, EditOutcome.savedAsCopy, EditOutcome.savedAsNew}.contains(r.outcome)) AblageAuto.requestSoon();
    if (!context.mounted || quiet && r.outcome == EditOutcome.unchanged) return;
    switch (r.outcome) {
      case EditOutcome.alreadyDone:
        break;
      case EditOutcome.unchanged:
        _snack(context, 'Keine Änderung, die Ablage bleibt wie sie war.');
      case EditOutcome.saved:
        _snack(context, '„${edit.name}“ ist als neue Fassung in der Ablage gespeichert (die alte bleibt erhalten).');
      case EditOutcome.savedAsCopy:
        await _problem(context, 'Zwei Fassungen', 'Auf einem anderen Gerät wurde dieses Dokument inzwischen auch geändert. Deine Fassung liegt als eigene Datei „${r.doc?.name}“ in der Ablage. Beide sind erhalten.');
      case EditOutcome.savedAsNew:
        await _problem(context, 'Dokument war nicht mehr da', 'Das Dokument gab es in der Ablage nicht mehr. Deine Fassung liegt als „${r.doc?.name}“ im Eingang.');
      case EditOutcome.workCopyMissing:
        await _problem(context, 'Arbeitskopie fehlt', 'Die Arbeitskopie war nicht mehr vorhanden. In der Ablage wurde nichts verändert.');
    }
  } on Object catch (e) {
    // Arbeitskopie und Merkzettel bleiben erhalten; beim nächsten Öffnen der Ablage wird es erneut versucht.
    if (context.mounted && !quiet) await _problem(context, 'Noch nicht zurückgeschrieben', 'Deine Arbeitskopie bleibt in Feder erhalten, nichts ist verloren. Beim nächsten Öffnen der Ablage wird es erneut versucht. Grund: $e');
  }
}

/// Offene Bearbeitungen (z. B. nach App-Neustart) zurückschreiben.
Future<void> resolveAblageEdits(BuildContext context) async {
  final edits = await AblageService.edits();
  for (final e in await edits.all()) {
    if (!context.mounted) return;
    // Was gerade in einem Editor offen ist, bleibt liegen.
    if (EditSessions.isOpen(e.workPath.substring(0, e.workPath.length - e.kind.extension.length))) continue;
    await finishAblageEdit(context, e, quiet: true);
  }
}

/// Legt eine Kopie eines Buchs aus der Lesestube (PDF oder EPUB) in die Ablage. Das Original in der Lesestube bleibt unverändert,
/// Lesestand und Favoriten bleiben dort erhalten. Mit [move] wird das Original erst gelöscht, nachdem die Kopie in der Ablage
/// wieder gelesen und Byte für Byte mit dem Original verglichen wurde; erlaubt der Ordner das Löschen nicht, bleibt es liegen.
Future<void> copyBookToAblage(BuildContext context, PdfBook b, {bool move = false}) async {
  const maxBytes = 200 * 1024 * 1024;
  if (!AblageService.unlocked || !AblageService.hasLocation) {
    _snack(context, 'Die Ablage ist noch nicht eingerichtet (Einstellungen → Ablage).');
    return;
  }
  if (b.size > maxBytes) {
    await _problem(context, 'Zu groß für die Kopie', '„${b.fileName}“ ist größer als 200 MB. Solche Dateien kopiere ich vorerst nicht in die Ablage, weil sie sonst im Speicher landen.');
    return;
  }
  AblageStore store;
  List<AblageDoc> docs;
  try {
    store = await AblageService.open();
    docs = (await store.scan(cloudOnlyOk: !stows.ablageKeepLocal.value)).docs;
  } on Object catch (e) {
    await _problem(context, 'Ablage nicht lesbar', '$e');
    return;
  }
  if (!context.mounted) return;
  final folder = await pickAblageFolder(context, docs, start: 'Lesestube', confirm: move ? 'Hierher verschieben' : 'Hierher kopieren');
  if (folder == null || !context.mounted) return;
  final msg = ValueNotifier<String>(move ? 'Verschiebe „${b.fileName}“ …' : 'Kopiere „${b.fileName}“ …');
  unawaited(
    showDialog<void>(
      useRootNavigator: false,
      barrierDismissible: false,
      context: context,
      builder: (x) => AlertDialog(
        content: ValueListenableBuilder<String>(
          valueListenable: msg,
          builder: (_, v, _) => Row(children: [const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2)), const SizedBox(width: 16), Expanded(child: Text(v))]),
        ),
      ),
    ),
  );
  String? fail;
  var originalGone = false;
  try {
    final bytes = await PdfLabNative.read(b.uri);
    if (bytes.isEmpty) throw const AblageException('Die Datei ist leer oder nicht lesbar.');
    final put = await AblageFeder.put(store, name: b.fileName, bytes: bytes, folder: folder, existing: docs, modified: b.modified > 0 ? b.modified : null);
    if (move) {
      msg.value = 'Prüfe die Kopie …';
      final back = await store.readAll(put.native);
      if (!listEquals(back, bytes)) throw const AblageException('Die Kopie in der Ablage stimmt nicht mit dem Original überein. Das Original bleibt.');
      msg.value = 'Lösche das Original …';
      originalGone = await PdfLabNative.deleteDoc(b.uri);
    }
  } on Object catch (e) {
    fail = '$e';
  } finally {
    if (context.mounted) Navigator.of(context).pop();
    msg.dispose();
  }
  if (fail != null) {
    await _problem(context, move ? 'Nicht verschoben' : 'Nicht kopiert', 'Die Datei in der Lesestube ist unverändert. Grund: $fail');
    return;
  }
  AblageAuto.requestSoon();
  if (move && originalGone) {
    try {
      await PdfLibrary.instance.removeFavoriteKey(b.key);
      await PdfLibrary.instance.rescan();
    } on Object {
      // Die Lesestube räumt sich beim nächsten Durchsuchen selbst auf.
    }
    _snack(context, '„${b.fileName}“ liegt jetzt in der Ablage und nicht mehr in der Lesestube.');
  } else if (move) {
    _snack(context, 'Kopie liegt in der Ablage. Das Original ließ sich nicht löschen (der Ordner erlaubt es nicht) und bleibt in der Lesestube.');
  } else {
    _snack(context, 'Kopie von „${b.fileName}“ liegt in der Ablage.');
  }
}

/// Öffnet ein Dokument oder eine Tabelle der Ablage im passenden Editor.
Future<void> openAblageFile(BuildContext context, AblageDoc d) => editAblageDoc(
  context,
  d,
  openEditor: (path) => context.push(FederKind.ofName(d.name) == FederKind.sheet ? RoutePaths.sheetPath(path) : RoutePaths.docPath(path)),
);

/// Meldung „liegt in der Ablage“ mit Knopf zum Öffnen. Vor langen Vorgängen aufrufen lassen
/// sich [messenger] und [navigator], damit der Knopf auch nach einem Seitenwechsel arbeitet.
void announceAblageFile(ScaffoldMessengerState messenger, NavigatorState navigator, AblageDoc d, [String? text]) {
  messenger.showSnackBar(
    SnackBar(
      persist: false,
      content: Text(text ?? '„${AblageDrop.label(d)}“ liegt in der Ablage unter „${d.folder}“.'),
      action: SnackBarAction(label: 'Öffnen', onPressed: () => openAblageFile(navigator.context, d)),
    ),
  );
}
