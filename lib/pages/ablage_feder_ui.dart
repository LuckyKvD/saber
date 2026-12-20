import 'dart:async';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:saber/data/ablage/ablage_feder.dart';
import 'package:saber/data/ablage/ablage_feder_files.dart';
import 'package:saber/data/ablage/ablage_service.dart';
import 'package:saber/data/ablage/ablage_store.dart';
import 'package:saber/data/doc_export.dart';
import 'package:saber/data/documents.dart';
import 'package:saber/data/file_manager/file_manager.dart';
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
    if (office) {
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
    _snack(context, deleted ? 'Abgelegt, aber lokal nicht gelöscht: $fail' : 'Nicht verschoben, die Datei ist unverändert: $fail');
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
    edit = await AblageFeder.startEdit(store, d, files, edits);
  } on Object catch (e) {
    _snack(context, '$e');
    return;
  }
  final path = edit.workPath.substring(0, edit.workPath.length - edit.kind.extension.length);
  await openEditor(path);
  await finishAblageEdit(context, edit);
}

/// Schließt eine Bearbeitung ab und meldet das Ergebnis.
Future<void> finishAblageEdit(BuildContext context, AblageEdit edit, {bool quiet = false}) async {
  try {
    final store = await AblageService.open();
    final edits = await AblageService.edits();
    final docs = (await store.scan(cloudOnlyOk: !stows.ablageKeepLocal.value)).docs;
    final r = await AblageFeder.finishEdit(store, edit, const FileManagerFederFiles(), edits, docs);
    if (r.outcome != EditOutcome.unchanged && r.outcome != EditOutcome.workCopyMissing) AblageAuto.requestSoon();
    if (!context.mounted || quiet && r.outcome == EditOutcome.unchanged) return;
    _snack(context, switch (r.outcome) {
      EditOutcome.unchanged => 'Keine Änderung, die Ablage bleibt wie sie war.',
      EditOutcome.saved => '„${edit.name}“ ist als neue Fassung in der Ablage gespeichert (die alte bleibt erhalten).',
      EditOutcome.savedAsCopy => 'Auf einem anderen Gerät wurde inzwischen auch geändert. Deine Fassung liegt als eigene Datei „${r.doc?.name}“ in der Ablage, beide sind erhalten.',
      EditOutcome.savedAsNew => 'Das Dokument gab es in der Ablage nicht mehr. Deine Fassung liegt als „${r.doc?.name}“ im Eingang.',
      EditOutcome.workCopyMissing => 'Die Arbeitskopie war nicht mehr vorhanden.',
    });
  } on Object catch (e) {
    // Arbeitskopie und Merkzettel bleiben erhalten; beim nächsten Öffnen der Ablage wird es erneut versucht.
    if (context.mounted && !quiet) _snack(context, 'Noch nicht zurückgeschrieben (Arbeitskopie bleibt in Feder erhalten): $e');
  }
}

/// Offene Bearbeitungen (z. B. nach App-Neustart) zurückschreiben.
Future<void> resolveAblageEdits(BuildContext context) async {
  final edits = await AblageService.edits();
  for (final e in await edits.all()) {
    if (!context.mounted) return;
    await finishAblageEdit(context, e, quiet: true);
  }
}
