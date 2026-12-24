import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:saber/data/ablage/ablage_backend.dart';
import 'package:saber/data/ablage/ablage_import.dart';
import 'package:saber/data/ablage/ablage_store.dart';
import 'package:saber/data/archive/archive_backup.dart';
import 'package:saber/data/archive/archive_catalog.dart';
import 'package:saber/data/archive/archive_import.dart';
import 'package:saber/data/archive/archive_session.dart';
import 'package:saber/data/pdf_lab/pdf_lab_native.dart';
import 'package:saber/pages/archive/archive_import_page.dart';
import 'package:saber/pages/archive/archive_widgets.dart';

/// [docs] verschlüsselt in einen gewählten Ordner kopieren. [everything]
/// merkt bei Erfolg den Zeitpunkt.
Future<void> exportEncrypted(BuildContext context, ArchiveSession s, List<ArchiveDoc> docs, {bool everything = false}) async {
  if (docs.isEmpty || !s.unlocked) return;
  final messenger = ScaffoldMessenger.of(context);
  if (s.importing) {
    messenger.showSnackBar(const SnackBar(content: Text('Bitte warte, bis die laufende Arbeit fertig ist.')));
    return;
  }
  try {
    final tree = await s.external(PdfLabNative.pickTree);
    if (tree == null || !s.unlocked) return;
    if (Uri.decodeFull(tree.uri).contains('Feder-')) {
      messenger.showSnackBar(const SnackBar(content: Text('Dieser Ordner gehört Feder selbst. Bitte einen anderen wählen.')));
      return;
    }
    final recovery = s.vault.config!.recovery;
    final started = DateTime.now().millisecondsSinceEpoch;
    s.progressLabel = 'Export';
    s.stopRequested = false;
    s.progress.value = (done: 0, total: docs.length);
    await archiveService(true, 'Archiv: Export läuft');
    final BackupReport report;
    try {
      report = await s.runJob((catalog, files, key) async {
        final r = await ArchiveBackup.export(
          docs: docs,
          files: files,
          target: (sub) => SafBackend(tree.uri, sub: sub.isEmpty ? ArchiveBackup.folderName : '${ArchiveBackup.folderName}/$sub'),
          recovery: recovery,
          key: key,
          stop: () => s.stopRequested,
          onProgress: (d, t) {
            s.progress.value = (done: d, total: t);
            s.touch();
          },
        );
        if (everything && r.complete) catalog.lastExport = started;
        return r;
      });
    } finally {
      s.progress.value = null;
      await archiveService(false);
    }
    messenger.showSnackBar(
      SnackBar(
        duration: const Duration(seconds: 10),
        content: Text('Export: ${report.title}. Zum Zurückholen brauchst du den Wiederherstellungsschlüssel des Archivs.'),
      ),
    );
  } on Object {
    messenger.showSnackBar(const SnackBar(content: Text('Der Export ist gescheitert. Prüfe das Ziel und starte ihn noch einmal.')));
  }
}

/// Export-Ordner wählen, Schlüssel eingeben, dann der gewöhnliche Import.
Future<void> restoreEncrypted(BuildContext context, ArchiveSession s) async {
  if (!s.unlocked) return;
  final messenger = ScaffoldMessenger.of(context);
  if (s.importing) {
    messenger.showSnackBar(const SnackBar(content: Text('Bitte warte, bis die laufende Arbeit fertig ist.')));
    return;
  }
  try {
    final tree = await s.external(PdfLabNative.pickTree);
    if (tree == null || !context.mounted || !s.unlocked) return;
    final input = TextEditingController();
    final key = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Wiederherstellungsschlüssel'),
        content: TextField(
          key: const Key('archive-restore-key'),
          controller: input,
          autocorrect: false,
          enableSuggestions: false,
          enableIMEPersonalizedLearning: false,
          decoration: const InputDecoration(labelText: 'Schlüssel, der beim Export galt'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Abbrechen')),
          FilledButton(onPressed: () => Navigator.pop(context, input.text), child: const Text('Weiter')),
        ],
      ),
    );
    if (key == null || !context.mounted || !s.unlocked) return;
    final ({List<ArchiveCandidate> files, int unreadable}) read;
    // Bei vielen Dokumenten dauert das Lesen: sichtbar und mit Dienst.
    s.progressLabel = 'Export wird durchsucht';
    s.progress.value = (done: 0, total: 0);
    await archiveService(true, 'Archiv: Export wird gelesen');
    try {
      final entries = <BackupEntry>[
      for (final c in await AblageImporter.walk(tree.uri)) (rel: c.rel, name: c.rel.split('/').last, size: c.size, open: c.open),
    ];
      read = await ArchiveBackup.read(
        entries,
        key,
        onProgress: (d, t) {
          s.progressLabel = 'Export lesen';
          s.progress.value = (done: d, total: t);
          s.touch();
        },
      );
    } finally {
      s.progress.value = null;
      await archiveService(false);
    }
    if (!context.mounted || !s.unlocked) return;
    if (read.unreadable > 0) {
      messenger.showSnackBar(SnackBar(content: Text('${read.unreadable} Dokumente im Export sind unvollständig oder beschädigt.')));
    }
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => ArchiveImportPage(session: s, restore: read.files)));
  } on AblageException catch (e) {
    messenger.showSnackBar(SnackBar(content: Text(e.message)));
  } on Object {
    messenger.showSnackBar(const SnackBar(content: Text('Der Export lässt sich nicht lesen.')));
  }
}
