import 'dart:async';
import 'dart:io';

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/pages/mail/share_or_mail.dart';
import 'package:saber/data/ablage/ablage_backend.dart';
import 'package:saber/data/archive/archive_catalog.dart';
import 'package:saber/data/archive/archive_output.dart';
import 'package:saber/data/archive/archive_session.dart';
import 'package:saber/data/archive/archive_temp.dart';
import 'package:saber/data/archive/archive_vault.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/pdf_lab/pdf_lab_native.dart';
import 'package:saber/data/pdf_library/pdf_library.dart';
import 'package:saber/data/routes.dart';
import 'package:saber/pages/archive/archive_backup_ui.dart';
import 'package:saber/pages/archive/archive_delete.dart';
import 'package:saber/pages/archive/archive_widgets.dart';
import 'package:share_plus/share_plus.dart';

/// Was mit Dokumenten außerhalb des Archivs geschehen soll.
enum ArchiveAction {
  share('Teilen', Icons.share),
  export('Exportieren', Icons.drive_folder_upload),
  library('In die Lesestube', Icons.menu_book_outlined),
  note('In Notizen', Icons.edit_note),
  backup('Verschlüsselt exportieren', Icons.enhanced_encryption),
  delete('Löschen', Icons.delete_outline);

  const ArchiveAction(this.label, this.icon);
  final String label;
  final IconData icon;
}

/// Mehr auf einmal verschickt keine App sinnvoll (dafür gibt es den Export).
const _shareLimit = 100;
const _shareBytes = 300 * 1024 * 1024;

/// Führt [action] für [docs] aus. Vor jeder Ausgabe stehen die Übersicht,
/// Fingerabdruck und PIN.
Future<void> releaseDocuments(BuildContext context, ArchiveSession s, ArchiveAction action, List<ArchiveDoc> docs) async {
  if (docs.isEmpty || !s.unlocked) return;
  if (action == ArchiveAction.delete) {
    await trashDocuments(context, s, docs);
    return;
  }
  // Verschlüsselt verlässt nichts Lesbares das Archiv: keine Freigabe nötig.
  if (action == ArchiveAction.backup) {
    await exportEncrypted(context, s, docs);
    return;
  }
  final messenger = ScaffoldMessenger.of(context);
  void say(String text) => messenger.showSnackBar(SnackBar(content: Text(text)));
  final bytes = docs.fold(0, (a, d) => a + d.size);
  if (action == ArchiveAction.share && (docs.length > _shareLimit || bytes > _shareBytes)) {
    say('Zum Teilen ist das zu viel (höchstens $_shareLimit Dokumente und ${archiveSize(_shareBytes)}). Nimm „Exportieren“.');
    return;
  }
  if (action == ArchiveAction.note && docs.length != 1) {
    say('In die Notizen geht immer nur ein Dokument.');
    return;
  }
  try {
    // Erst das Ziel wählen, damit die Abfrage sagen kann, wohin es geht.
    String target;
    AblageBackend Function(String folder)? backend;
    var into = '';
    switch (action) {
      case ArchiveAction.share:
        target = 'eine andere App';
      case ArchiveAction.delete || ArchiveAction.backup:
        return;
      case ArchiveAction.note:
        target = 'eine neue Notiz';
      case ArchiveAction.export:
        final tree = await s.external(PdfLabNative.pickTree);
        if (tree == null) return;
        final path = Uri.decodeFull(tree.uri);
        if (path.contains('Feder-Archiv') || path.contains('Feder-Ablage')) {
          say('Dieser Ordner gehört Feder selbst. Bitte einen anderen wählen.');
          return;
        }
        target = 'Ordner „${tree.name}“';
        backend = (f) => SafBackend(tree.uri, sub: f);
      case ArchiveAction.library:
        final lib = PdfLibrary.instance;
        await lib.load();
        if (!context.mounted) return;
        if (lib.roots.isEmpty) {
          say('Die Lesestube hat noch keinen Ordner. Füge dort zuerst einen hinzu.');
          return;
        }
        final root = await showDialog<PdfRoot>(
          context: context,
          builder: (context) => SimpleDialog(
            title: const Text('In welchen Ordner der Lesestube?'),
            children: [for (final r in lib.roots) SimpleDialogOption(onPressed: () => Navigator.pop(context, r), child: Text(r.name))],
          ),
        );
        if (root == null) return;
        target = 'Lesestube „${root.name}“, Unterordner „Aus dem Archiv“';
        into = 'Aus dem Archiv';
        backend = (f) => SafBackend(root.uri, sub: f);
    }
    if (!context.mounted || !s.unlocked) return;
    final ticket = await _confirm(context, s, action, docs.length, bytes, target);
    if (ticket == null || !context.mounted || !s.unlocked) return;
    final output = ArchiveOutput(s);
    switch (action) {
      case ArchiveAction.delete || ArchiveAction.backup:
        return;
      case ArchiveAction.export || ArchiveAction.library:
        // Solange geschrieben wird, läuft die Sperrzeit nicht ab.
        final report = await _progress(
          context,
          docs.length,
          (progress, stop) => output.export(
            ticket,
            docs,
            backend!,
            into: into,
            onProgress: (d, t) {
              s.touch();
              progress(d, t);
            },
            stop: stop,
          ),
        );
        if (action == ArchiveAction.library) unawaited(PdfLibrary.instance.rescan());
        say(report.title);
      case ArchiveAction.share:
        final dir = await ArchiveTemp.shareDir();
        final files = await output.temps(ticket, docs, dir);
        try {
          final params = ShareParams(files: [for (final f in files) XFile(f.path, mimeType: 'application/pdf')]);
          await shareOrMail(context, params, system: () => s.external(() => SharePlus.instance.share(params)));
        } finally {
          ArchiveTemp.expireShared();
        }
      case ArchiveAction.note:
        final dir = await ArchiveTemp.noteDir();
        final File file = (await output.temps(ticket, docs, dir)).single;
        final name = ArchiveOutput.safeName(docs.single.name);
        final note = await FileManager.suffixFilePathToMakeItUnique('/${name.toLowerCase().endsWith('.pdf') ? name.substring(0, name.length - 4) : name}');
        if (!context.mounted) return;
        // Erst sperren: Sonst würde das spätere Sperren auch die Notiz schließen.
        final router = GoRouter.of(context);
        s.lock();
        unawaited(router.push(RoutePaths.editImportPdf(note, file.path)));
    }
  } on ArchiveLocked catch (e) {
    say(e.message);
  } on KeystoreCancelled catch (e) {
    say(e.message);
  } on KeystoreInvalidated {
    say('Der Geräteschlüssel gilt nicht mehr. Öffne das Archiv mit dem Wiederherstellungsschlüssel.');
  } on Object catch (e) {
    say('Das hat nicht geklappt (${e.runtimeType}).');
  }
}

Future<ReleaseTicket?> _confirm(BuildContext context, ArchiveSession s, ArchiveAction action, int count, int bytes, String target) async {
  final go = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(action.label),
      content: Text(
        '$count ${count == 1 ? 'Dokument' : 'Dokumente'} (${archiveSize(bytes)}) ${count == 1 ? 'geht' : 'gehen'} unverschlüsselt an: $target.\n\n'
        '${switch (action) {
          ArchiveAction.delete || ArchiveAction.backup => '',
          ArchiveAction.share => 'Was die andere App damit macht, kann Feder nicht zurückholen. Die Zwischendatei wird nach 10 Minuten gelöscht.',
          ArchiveAction.export => 'Jeder mit Zugriff auf den Ordner kann die Dateien lesen.',
          ArchiveAction.library => 'Dort liegen sie offen auf dem Speicher. Lädt eine App diesen Ordner hoch, landen sie auch in der Cloud.',
          ArchiveAction.note => 'Die Notiz ist eine offene Kopie. Gleicht Feder die Notizen mit der Nextcloud ab, wird sie mit übertragen. Das Archiv sperrt sich dabei.',
        }}',
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Abbrechen')),
        FilledButton(key: const Key('archive-release-ok'), onPressed: () => Navigator.pop(context, true), child: const Text('Freigeben')),
      ],
    ),
  );
  if (go != true || !context.mounted) return null;
  return _ticket(context, s);
}

/// Fingerabdruck und PIN noch einmal, auch bei offenem Archiv.
Future<bool> confirmFingerprintPin(BuildContext context, ArchiveSession s) async => await _ticket(context, s) != null;

Future<ReleaseTicket?> _ticket(BuildContext context, ArchiveSession s) async {
  final wrapped = await s.external(s.vault.openWithFingerprint);
  String? error;
  while (context.mounted) {
    final pin = await askPin(context, error: error);
    if (pin == null) return null;
    try {
      return await ReleaseTicket.verify(s.vault, wrapped, pin);
    } on ArchiveLocked catch (e) {
      error = e.message;
      final c = s.vault.config!.throttle;
      if (c.exhausted || c.waitSeconds(DateTime.now().millisecondsSinceEpoch) > 0) rethrow;
    }
  }
  return null;
}

Future<ExportReport> _progress(
  BuildContext context,
  int total,
  Future<ExportReport> Function(void Function(int, int) progress, bool Function() stop) job,
) async {
  final done = ValueNotifier(0);
  var stopped = false;
  final navigator = Navigator.of(context, rootNavigator: true);
  final route = DialogRoute<void>(
    context: context,
    barrierDismissible: false,
    builder: (context) => PopScope(
      canPop: false,
      child: AlertDialog(
        title: const Text('Dateien werden geschrieben'),
        content: ValueListenableBuilder<int>(
          valueListenable: done,
          builder: (context, v, _) => Column(
            mainAxisSize: MainAxisSize.min,
            children: [LinearProgressIndicator(value: total == 0 ? null : v / total), const SizedBox(height: 8), Text('$v von $total')],
          ),
        ),
        actions: [TextButton(onPressed: () => stopped = true, child: const Text('Abbrechen'))],
      ),
    ),
  );
  unawaited(navigator.push(route));
  await _service(true);
  try {
    return await job((d, _) => done.value = d, () => stopped);
  } finally {
    await _service(false);
    if (route.isActive) navigator.removeRoute(route);
  }
}

Future<void> _service(bool on) async {
  try {
    await SafBackend.invoke(on ? 'ablSvcStart' : 'ablSvcStop', {'uri': 'content://archive', 'text': 'Archiv: Export läuft'});
  } on Object {
    // Läuft auch ohne Dienst, solange Feder offen ist.
  }
}
