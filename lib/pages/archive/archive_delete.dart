import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:saber/data/archive/archive_catalog.dart';
import 'package:saber/data/archive/archive_session.dart';
import 'package:saber/pages/archive/archive_release.dart';
import 'package:saber/pages/archive/archive_widgets.dart';

/// Nach Rückfrage in den Papierkorb. `true`, wenn verschoben.
Future<bool> trashDocuments(BuildContext context, ArchiveSession s, List<ArchiveDoc> docs) async {
  if (docs.isEmpty || !s.unlocked) return false;
  if (s.importing) {
    _say(context, 'Bitte warte, bis der Import fertig ist.');
    return false;
  }
  final ok = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('In den Papierkorb?'),
      content: Text(
        '${_count(docs.length)} ${docs.length == 1 ? 'verschwindet' : 'verschwinden'} aus Archiv und Suche. '
        'Aus dem Papierkorb kannst du zurückholen, bis du ihn leerst.',
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Abbrechen')),
        FilledButton(key: const Key('archive-trash-ok'), onPressed: () => Navigator.pop(context, true), child: const Text('In den Papierkorb')),
      ],
    ),
  );
  if (ok != true || !s.unlocked) return false;
  await s.runJob((catalog, files, key) async => catalog.trash([for (final d in docs) d.id], DateTime.now().millisecondsSinceEpoch));
  s.touch();
  return true;
}

/// Löscht alles im Archiv. PIN, Wiederherstellungsschlüssel und Einstellungen
/// bleiben. Nur nach dem Wort LÖSCHEN und Fingerabdruck samt PIN.
Future<void> wipeArchive(BuildContext context, ArchiveSession s) async {
  if (!s.unlocked) return;
  if (s.importing) {
    _say(context, 'Bitte warte, bis der Import fertig ist.');
    return;
  }
  final docs = [...s.catalog.under(''), ...s.catalog.trashed];
  final typed = await _typedConfirm(
    context,
    'Archiv leeren',
    '${_count(docs.length)} und alle Importberichte werden endgültig gelöscht. Nichts davon kommt zurück. '
        'Mach das nur, wenn deine Originale vollständig vorhanden sind.',
  );
  if (!typed || !context.mounted || !s.unlocked) return;
  if (!await confirmFingerprintPin(context, s) || !context.mounted || !s.unlocked) return;
  await _erase(context, s, docs, all: true);
}

/// Löscht endgültig. Der Fortschritt liegt in der Sitzung und bleibt auch auf
/// dem Sperrbild sichtbar.
Future<void> _erase(BuildContext context, ArchiveSession s, List<ArchiveDoc> docs, {bool all = false}) async {
  final messenger = ScaffoldMessenger.of(context);
  String? error;
  s.progressLabel = all ? 'Archiv leeren, Ordner' : 'Löschen';
  s.progress.value = (done: 0, total: all ? 256 : docs.length);
  await archiveService(true, 'Archiv: Löschen läuft');
  try {
    await s.runJob((catalog, files, key) async {
      // Ist der Speicher nicht da, nichts vergessen: sonst blieben Reste liegen.
      if (!await files.reachable()) throw StateError('weg');
      if (all) {
        await files.deleteAll((d, t) {
          s.progress.value = (done: d, total: t);
          s.touch();
        });
        catalog.wipe();
        return;
      }
      var done = 0;
      for (final d in docs) {
        for (final blob in catalog.blobsOf(d)) {
          await files.delete(blob);
        }
        catalog.forget(d.id);
        s.progress.value = (done: ++done, total: docs.length);
        s.touch();
      }
    });
  } on Object {
    error = 'Das Löschen wurde unterbrochen. Prüfe den Speicher und starte es noch einmal.';
  } finally {
    s.progress.value = null;
    await archiveService(false);
  }
  messenger.showSnackBar(SnackBar(content: Text(error ?? (all ? 'Das Archiv ist leer.' : '${_count(docs.length)} endgültig gelöscht.'))));
}

Future<bool> _typedConfirm(BuildContext context, String title, String text) async {
  final c = TextEditingController();
  final ok = await showDialog<bool>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, set) => AlertDialog(
        title: Text(title),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('$text\n\nTippe zur Bestätigung LÖSCHEN.'),
              TextField(key: const Key('archive-delete-word'), controller: c, autocorrect: false, onChanged: (_) => set(() {})),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Abbrechen')),
          FilledButton(
            key: const Key('archive-delete-ok'),
            onPressed: c.text.trim() == 'LÖSCHEN' ? () => Navigator.pop(context, true) : null,
            child: const Text('Endgültig löschen'),
          ),
        ],
      ),
    ),
  );
  return ok == true;
}

String _count(int n) => '$n ${n == 1 ? 'Dokument' : 'Dokumente'}';

void _say(BuildContext context, String text) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

/// Gelöschte Dokumente: zurückholen oder endgültig löschen.
class ArchiveTrashPage extends StatefulWidget {
  const ArchiveTrashPage({super.key, required this.session});
  final ArchiveSession session;

  @override
  State<ArchiveTrashPage> createState() => _ArchiveTrashPageState();
}

class _ArchiveTrashPageState extends State<ArchiveTrashPage> with ClosesOnArchiveLock {
  @override
  ArchiveSession get archiveSession => widget.session;

  Future<void> _restore(List<ArchiveDoc> docs) async {
    await archiveSession.runJob((catalog, files, key) async => catalog.restore([for (final d in docs) d.id]));
    archiveSession.touch();
    if (mounted) setState(() {});
  }

  Future<void> _empty(List<ArchiveDoc> docs) async {
    final typed = await _typedConfirm(context, 'Papierkorb leeren', '${_count(docs.length)} werden endgültig gelöscht.');
    if (!typed || !mounted || !archiveSession.unlocked) return;
    await _erase(context, archiveSession, docs);
    if (mounted && archiveSession.unlocked) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final docs = archiveSession.unlocked ? archiveSession.catalog.trashed : const <ArchiveDoc>[];
    return Listener(
      onPointerDown: (_) => archiveSession.touch(),
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Papierkorb'),
          actions: [
            if (docs.isNotEmpty) ...[
              IconButton(key: const Key('archive-restore-all'), tooltip: 'Alle zurückholen', onPressed: () => unawaited(_restore(docs)), icon: const Icon(Icons.restore)),
              IconButton(key: const Key('archive-trash-empty'), tooltip: 'Papierkorb leeren', onPressed: () => unawaited(_empty(docs)), icon: const Icon(Icons.delete_forever)),
            ],
          ],
        ),
        body: docs.isEmpty
            ? const Center(child: Text('Der Papierkorb ist leer.'))
            : Column(children: [ArchiveImportProgress(session: archiveSession), Expanded(child: ListView.builder(
                itemCount: docs.length,
                itemBuilder: (context, i) => ListTile(
                  leading: const Icon(Icons.picture_as_pdf_outlined),
                  title: Text(docs[i].name),
                  subtitle: Text('${docs[i].folder.isEmpty ? '' : '${docs[i].folder} · '}${archiveSize(docs[i].size)}'),
                  trailing: IconButton(tooltip: 'Zurückholen', onPressed: () => unawaited(_restore([docs[i]])), icon: const Icon(Icons.restore)),
                ),
              ))]),
      ),
    );
  }
}
