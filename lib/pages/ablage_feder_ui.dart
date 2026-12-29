import 'dart:async';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:saber/components/theming/feder_context_menu.dart';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/switch_cover.dart';
import 'package:go_router/go_router.dart';
import 'package:saber/data/open_docs.dart';
import 'package:saber/data/routes.dart';
import 'package:saber/data/ablage/ablage_ref.dart';
import 'package:saber/data/feder_link.dart';
import 'package:saber/data/ablage/ablage_drop.dart';
import 'package:saber/data/ablage/ablage_feder.dart';
import 'package:saber/data/ablage/ablage_office.dart';
import 'package:saber/pages/pptx/pres_editor_page.dart';
import 'package:saber/data/ablage/edit_sessions.dart';
import 'package:saber/data/ablage/ablage_feder_files.dart';
import 'package:saber/data/ablage/ablage_service.dart';
import 'package:saber/data/ablage/ablage_store.dart';
import 'package:saber/data/pdf_lab/pdf_lab_native.dart';
import 'package:saber/data/pdf_library/pdf_library.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/pages/ablage_folder_picker.dart';

void _snack(BuildContext c, String m) {
  if (c.mounted) ScaffoldMessenger.of(c).showSnackBar(SnackBar(content: Text(m)));
}

/// Mittelfenster für Dinge, die man nicht übersehen darf (Fehler, Konflikte). Erfolg bleibt eine kurze Meldung unten.
Future<void> _problem(BuildContext c, String title, String text) async {
  if (!c.mounted) return;
  await showDialog<void>(
    useRootNavigator: false,
    context: c,
    builder: (x) => AlertDialog(title: Text(title), content: Text(text), actions: [TextButton(onPressed: () => Navigator.pop(x), child: const Text('OK'))]),
  );
}

Future<bool> _chooseVersion(BuildContext context, AblageDoc chosen) async =>
    await showDialog<bool>(
      useRootNavigator: false,
      context: context,
      builder: (x) => AlertDialog(
        title: const Text('Zwei Fassungen'),
        content: Text('Von dieser Datei gibt es mehrere Fassungen. „${chosen.name}“ wird die gültige und geöffnet. Die andere bleibt als frühere Fassung erhalten.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(x, false), child: const Text('Abbrechen')),
          FilledButton(key: const Key('ablage-choose-version'), onPressed: () => Navigator.pop(x, true), child: const Text('Diese Fassung bearbeiten')),
        ],
      ),
    ) ??
    false;

/// Öffnet ein Feder-Dokument oder eine -Tabelle aus der Ablage zum Bearbeiten.
/// [openEditor] zeigt den Editor der Arbeitskopie (Pfad ohne Endung) und kehrt zurück, wenn er geschlossen wird.
/// Danach wird eine Änderung als neue Fassung zurückgeschrieben; die alte Fassung bleibt erhalten.
/// Laufendes Zurückschreiben je Dokument. Wer dasselbe Dokument gleich wieder öffnet, wartet darauf.
final _saving = <String, Future<void>>{};

Future<void> _waitForSave(BuildContext context, String id) async {
  if (!_saving.containsKey(id)) return;
  final navigator = Navigator.of(context, rootNavigator: false);
  unawaited(
    showDialog<void>(
      useRootNavigator: false,
      barrierDismissible: false,
      context: context,
      builder: (_) => const AlertDialog(
        content: Row(children: [SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2)), SizedBox(width: 16), Expanded(child: Text('Wird noch gespeichert …'))]),
      ),
    ),
  );
  while (_saving.containsKey(id)) {
    await _saving[id];
  }
  navigator.pop();
}

Future<void> editAblageDoc(
  BuildContext context,
  AblageDoc d, {
  required Future<void> Function(String pathWithoutExt) openEditor,
}) async {
  var opened = false;
  try {
    await _editAblageDoc(context, d, openEditor: openEditor, onOpened: () => opened = true);
  } finally {
    // Kam kein Editor, darf die Fläche vom Wechsel nicht stehen bleiben.
    if (!opened) SwitchCover.hide();
  }
}

Future<void> _editAblageDoc(
  BuildContext context,
  AblageDoc d, {
  required Future<void> Function(String pathWithoutExt) openEditor,
  required VoidCallback onOpened,
}) async {
  const files = FileManagerFederFiles();
  final store = await AblageService.open();
  final edits = await AblageService.edits();
  AblageEdit edit;
  await _waitForSave(context, d.id);
  if (!context.mounted) return;
  try {
    // Die Liste kann veraltet sein: immer mit dem aktuellen Stand beginnen.
    final now = (await store.scan(cloudOnlyOk: !stows.ablageKeepLocal.value)).docs;
    final versions = [for (final x in now) if (x.id == d.id) x];
    var doc = versions.where((x) => !x.conflictCopy).firstOrNull ?? d;
    if (versions.length > 1) {
      // Vor dem Bearbeiten festlegen, welche Fassung gilt.
      final chosen = versions.where((x) => x.metaFile == d.metaFile).firstOrNull ?? doc;
      if (!context.mounted || !await _chooseVersion(context, chosen)) return;
      doc = await store.resolveConflict(chosen, [for (final x in versions) if (x.metaFile != chosen.metaFile) x]);
      AblageAuto.requestSoon();
    }
    edit = await AblageFeder.startEdit(store, doc, files, edits);
  } on Object catch (e) {
    await _problem(context, 'Nicht geöffnet', '$e');
    return;
  }
  if (edit.notes.isNotEmpty) {
    if (!context.mounted || !await _confirmNotes(context, edit)) {
      await AblageFeder.discard(edit, files, edits);
      return;
    }
  }
  final path = edit.workPath.substring(0, edit.workPath.length - edit.kind.extension.length);
  EditSessions.open(path);
  OpenDocs.bind(path, id: d.id, folder: d.folder, reopen: (c) => openAblageFile(c, d));
  var switches = SwitchCover.switches;
  try {
    final editor = openEditor(path);
    onOpened();
    switches = SwitchCover.switches;
    WidgetsBinding.instance
      ..addPostFrameCallback((_) => SwitchCover.hide())
      ..ensureVisualUpdate();
    await Future.any([editor, EditSessions.editorGone(path)]);
  } finally {
    EditSessions.close(path);
  }
  // Wechsel auf eine andere Datei: still speichern, nur Probleme melden.
  final silent = SwitchCover.switches != switches;
  final done = Completer<void>();
  _saving[edit.docId] = done.future;
  if (context.mounted && !silent) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(duration: const Duration(minutes: 2), content: Text('„${AblageRef.title(edit.name)}“ wird gespeichert …')));
  }
  final clock = Stopwatch()..start();
  try {
    // Erst wenn der Editor wirklich zu und fertig gespeichert ist.
    await EditSessions.closed(path);
    await finishAblageEdit(context, edit, took: clock, silent: silent);
  } finally {
    _saving.remove(edit.docId);
    done.complete();
  }
}

Future<bool> _confirmNotes(BuildContext context, AblageEdit edit) async {
  final shown = edit.notes.take(6).toList();
  final ok = await showDialog<bool>(
    useRootNavigator: false,
    context: context,
    builder: (x) => AlertDialog(
      title: Text(edit.name, maxLines: 2, overflow: TextOverflow.ellipsis),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Beim Öffnen fiel Feder auf:'),
            const SizedBox(height: 8),
            for (final n in shown) Text('• $n'),
            if (edit.notes.length > shown.length) Text('… und ${edit.notes.length - shown.length} weitere'),
            const SizedBox(height: 12),
            const Text('Was Feder nicht kennt, fehlt nach dem Speichern. Vor der ersten Änderung bleibt das Original als „… (Original)“ daneben liegen.'),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(x, false), child: const Text('Abbrechen')),
        FilledButton(key: const Key('ablage-office-open'), onPressed: () => Navigator.pop(x, true), child: const Text('Öffnen')),
      ],
    ),
  );
  return ok == true;
}

/// Fragt nach dem Ordner und legt die Datei dort unverändert ab. `null`, wenn abgebrochen.
Future<AblageDoc?> saveIntoAblage(BuildContext context, String name, Uint8List bytes, {String start = 'Dokumente'}) async {
  final store = await AblageService.open();
  final docs = (await store.scan(cloudOnlyOk: true)).docs;
  if (!context.mounted) return null;
  final folder = await pickAblageFolder(context, docs, start: start, confirm: 'Hier speichern');
  if (folder == null) return null;
  final r = await AblageFeder.put(store, name: name, bytes: bytes, folder: folder, existing: docs);
  AblageAuto.requestSoon();
  return r.native;
}

/// Der passende Editor zu einer Arbeitskopie der Ablage.
Future<void> openFederEditor(BuildContext context, String name, String path) async {
  switch (FederKind.ofName(name) ?? AblageOffice.kindOf(name)) {
    case FederKind.pres:
      await PresEditorPage.open(context, path);
    case FederKind.sheet:
      await context.push(RoutePaths.sheetPath(path));
    case FederKind.doc || null:
      await context.push(RoutePaths.docPath(path));
  }
}

/// Schließt eine Bearbeitung ab und meldet das Ergebnis.
/// [silent]: keine Meldung, wenn alles geklappt hat; Probleme werden weiter gezeigt.
Future<void> finishAblageEdit(BuildContext context, AblageEdit edit, {bool quiet = false, bool silent = false, Stopwatch? took}) async {
  try {
    final store = await AblageService.open();
    final edits = await AblageService.edits();
    // Den aktuellen Stand liest finishEdit selbst; ein zweites Einlesen hier wäre doppelte Arbeit.
    final r = await AblageFeder.finishEdit(store, edit, const FileManagerFederFiles(), edits, const []);
    if (context.mounted && !quiet && !silent) ScaffoldMessenger.of(context).hideCurrentSnackBar();
    if (const {EditOutcome.saved, EditOutcome.savedAsCopy, EditOutcome.savedAsNew}.contains(r.outcome)) AblageAuto.requestSoon();
    if (!context.mounted || quiet && r.outcome == EditOutcome.unchanged) return;
    if (silent && (r.outcome == EditOutcome.saved || r.outcome == EditOutcome.unchanged)) return;
    switch (r.outcome) {
      case EditOutcome.alreadyDone:
        break;
      case EditOutcome.unchanged:
        _snack(context, 'Keine Änderung, die Ablage bleibt wie sie war.');
      case EditOutcome.saved:
        // Dauer und Größe helfen, lahme Stellen zu finden.
        final info = took == null || r.doc == null ? '' : ' Dauer ${(took.elapsedMilliseconds / 1000).toStringAsFixed(1).replaceAll('.', ',')} s bei ${(r.doc!.size / (1024 * 1024)).toStringAsFixed(1).replaceAll('.', ',')} MB.';
        _snack(context, '„${edit.name}“ ist als neue Fassung in der Ablage gespeichert.$info');
      case EditOutcome.savedAsCopy:
        await _problem(context, 'Zwei Fassungen', 'Während der Bearbeitung hat sich dieses Dokument in der Ablage geändert. Deine Fassung liegt als eigene Datei „${r.doc?.name}“ in der Ablage. Beide sind erhalten.');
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
    if (_saving.containsKey(e.docId) || EditSessions.isOpen(e.workPath.substring(0, e.workPath.length - e.kind.extension.length))) continue;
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
  openEditor: (path) => openFederEditor(context, d.name, path),
);

/// „Speichern unter“: fragt Name und Zielort. In der Ablage liegt [bytes] verschlüsselt im
/// gewählten Ordner; an jedem anderen Ort (Gerät, SD-Karte, Cloud) entsteht über den
/// Android-Dialog eine Word- bzw. Excel-Datei aus [outside]. Das offene Original bleibt.
Future<void> saveCopyAs(BuildContext context, {required String title, required FederKind kind, required Uint8List bytes, required Uint8List Function() outside}) async {
  final ext = kind == FederKind.sheet ? '.xlsx' : '.docx';
  var name = '$title (Kopie)';
  final chosen = await showDialog<({String name, bool ablage})>(
    useRootNavigator: false,
    context: context,
    builder: (x) => AlertDialog(
      title: const Text('Speichern unter'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextFormField(
            key: const Key('save-as-name'),
            initialValue: name,
            autofocus: true,
            contextMenuBuilder: federContextMenu,
            decoration: const InputDecoration(labelText: 'Name der Kopie'),
            onChanged: (v) => name = v,
          ),
          const SizedBox(height: 12),
          Text('Außerhalb der Ablage entsteht eine unverschlüsselte $ext-Datei.'),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(x), child: const Text('Abbrechen')),
        TextButton(key: const Key('save-as-outside'), onPressed: () => Navigator.pop(x, (name: name, ablage: false)), child: const Text('Anderer Ort …')),
        FilledButton(key: const Key('save-as-ok'), onPressed: () => Navigator.pop(x, (name: name, ablage: true)), child: const Text('In der Ablage …')),
      ],
    ),
  );
  final clean = chosen?.name.trim().replaceAll(RegExp(r'[\\/]'), '_') ?? '';
  if (clean.isEmpty || !context.mounted) return;
  final messenger = ScaffoldMessenger.of(context);
  final navigator = Navigator.of(context);
  try {
    if (!chosen!.ablage) {
      final path = await FilePicker.saveFile(fileName: '$clean$ext', bytes: outside());
      if (path != null) messenger.showSnackBar(SnackBar(content: Text('„$clean$ext“ ist gespeichert.')));
      return;
    }
    final saved = await saveIntoAblage(context, '$clean${kind.extension}', bytes, start: kind == FederKind.sheet ? 'Tabellen' : 'Dokumente');
    if (saved != null) announceAblageFile(messenger, navigator, saved);
  } on Object catch (e) {
    messenger.showSnackBar(SnackBar(content: Text('Die Kopie wurde nicht gespeichert: $e')));
  }
}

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

/// Öffnet das Ziel einer Verknüpfung aus einer Aufgabe oder einem Termin.
Future<void> openFederLink(BuildContext context, FederLink link) async {
  if (link.isRemoved) return _snack(context, 'Diese Verknüpfung zeigt auf den früheren Bereich, den es nicht mehr gibt.');
  if (!AblageRef.isRef(link.path)) {
    unawaited(GoRouter.of(context).push(link.route));
    return;
  }
  AblageDoc? doc;
  try {
    doc = await AblageRef.find(link.path);
  } on Object catch (e) {
    if (context.mounted) _snack(context, 'Ablage nicht lesbar: $e');
    return;
  }
  if (!context.mounted) return;
  if (doc == null) return _snack(context, '„${link.label}“ ist nicht mehr in der Ablage.');
  await openAblageFile(context, doc);
}
