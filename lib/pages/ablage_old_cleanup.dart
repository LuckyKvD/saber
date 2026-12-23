import 'package:crypto/crypto.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/ablage/ablage_browse.dart';
import 'package:saber/data/ablage/ablage_feder.dart';
import 'package:saber/data/ablage/ablage_service.dart';
import 'package:saber/data/ablage/edit_sessions.dart';
import 'package:saber/data/ablage/old_areas.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/prefs.dart';

Future<({List<String> old, List<String> orphans})> _find() async {
  final running = {
    for (final e in await (await AblageService.edits()).all()) e.workPath,
  };
  final parts = OldAreas.split(OldAreas.files(FileManager.documentsDirectory), running);
  return (old: parts.old, orphans: [for (final p in parts.orphans) if (!EditSessions.isOpen(p.substring(0, p.lastIndexOf('.')))) p]);
}

/// Löscht nach Rückfrage die Reste der alten Bereiche. Liegen gebliebene
/// Arbeitskopien mit unbekanntem Inhalt kommen vorher in die Ablage (Eingang).
Future<void> cleanUpOldAreas(BuildContext context) async {
  final messenger = ScaffoldMessenger.of(context);
  void say(String t) => messenger.showSnackBar(SnackBar(content: Text(t)));
  try {
    final found = await _find();
    if (found.old.isEmpty && found.orphans.isEmpty) {
      say('In den alten Bereichen liegt nichts mehr.');
      return;
    }
    if (!context.mounted) return;
    final docs = found.old.where((p) => p.endsWith(FederKind.doc.extension)).length;
    final ok = await showDialog<bool>(
      useRootNavigator: false,
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Alte Bereiche leeren?'),
        content: Text(
          '$docs alte Dokumente und ${found.old.length - docs} alte Tabellen werden endgültig gelöscht '
          '(auch auf den abgeglichenen Geräten).'
          '${found.orphans.isEmpty ? '' : '\n\n${found.orphans.length} liegen gebliebene Arbeitskopien werden geprüft: Was noch nicht in der Ablage ist, kommt zuerst in den Eingang.'}'
          '\n\nVorlagen und die Ablage selbst bleiben unberührt.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Abbrechen')),
          FilledButton(key: const Key('old-clean-ok'), onPressed: () => Navigator.pop(c, true), child: const Text('Löschen')),
        ],
      ),
    );
    if (ok != true) return;
    var rescued = 0, removed = 0;
    if (found.orphans.isNotEmpty) {
      final store = await AblageService.open();
      final known = (await store.scan(cloudOnlyOk: !stows.ablageKeepLocal.value)).docs;
      final hashes = {for (final d in known) d.sha256};
      for (final p in found.orphans) {
        final bytes = await FileManager.readFile(p);
        if (bytes == null) continue;
        if (bytes.isNotEmpty && !hashes.contains(sha256.convert(bytes).toString())) {
          final name = p.substring(p.lastIndexOf('/') + 1);
          final dot = name.lastIndexOf('.');
          await AblageFeder.put(store, name: '${name.substring(0, dot)} (gerettet)${name.substring(dot)}', bytes: bytes, folder: AblageBrowse.inbox, existing: known);
          hashes.add(sha256.convert(bytes).toString());
          rescued++;
        }
        await FileManager.deleteFile(p);
      }
      if (rescued > 0) AblageAuto.requestSoon();
    }
    for (final p in found.old) {
      await FileManager.deleteFile(p);
      removed++;
    }
    say('$removed alte Dateien gelöscht${rescued > 0 ? ', $rescued Arbeitskopien in den Eingang gerettet' : ''}.');
  } on Object catch (e) {
    say('Aufräumen abgebrochen, nicht Gelöschtes bleibt erhalten: $e');
  }
}
