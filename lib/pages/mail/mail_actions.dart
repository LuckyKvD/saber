import 'package:material_ui/material_ui.dart';
import 'package:saber/data/mail/mail_account.dart';
import 'package:saber/data/mail/mail_db.dart';
import 'package:saber/data/mail/mail_sync.dart';
import 'package:saber/data/prefs.dart';

/// Aktionen für Wischgesten und Menüs.
enum MailAction {
  move('Verschieben', Icons.drive_file_move_outline),
  archive('Archiv', Icons.archive_outlined),
  trash('Papierkorb', Icons.delete_outline),
  delete('Endgültig löschen', Icons.delete_forever_outlined),
  none('Nichts', Icons.block);

  const MailAction(this.label, this.icon);
  final String label;
  final IconData icon;

  static MailAction parse(String v) => values.firstWhere((a) => a.name == v, orElse: () => none);

  static MailAction get right => parse(stows.mailSwipeRight.value);
  static MailAction get left => parse(stows.mailSwipeLeft.value);
}

IconData mailFolderIcon(String flags) => switch (flags) {
  'inbox' => Icons.inbox,
  'sent' => Icons.send_outlined,
  'drafts' => Icons.drafts_outlined,
  'trash' => Icons.delete_outline,
  'junk' => Icons.report_gmailerrorred,
  'archive' => Icons.archive_outlined,
  _ => Icons.folder_outlined,
};

/// Ordnerauswahl als Blatt von unten. [exclude]: aktueller Ordner.
Future<MailFolder?> pickMailFolder(BuildContext context, List<MailFolder> folders, {String? exclude, String title = 'Ordner wählen', String? selected}) {
  return showModalBottomSheet<MailFolder>(
    context: context,
    isScrollControlled: true,
    builder: (ctx) => SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(padding: const EdgeInsets.all(12), child: Text(title, style: Theme.of(ctx).textTheme.titleMedium)),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                children: [
                  for (final f in folders)
                    if (f.path != exclude)
                      ListTile(
                        leading: Icon(mailFolderIcon(f.flags)),
                        title: Text(f.path),
                        trailing: f.unseen > 0 ? Text('${f.unseen}') : null,
                        selected: f.path == selected,
                        onTap: () => Navigator.pop(ctx, f),
                      ),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

/// Vorbereitete Aktion: Zielordner steht fest, ausgeführt wird erst nach der Rückgängig-Frist.
class PlannedMailAction {
  PlannedMailAction(this.action, this.header, {this.target});
  final MailAction action;
  final MailHeader header;
  final MailFolder? target;

  String get doneText => switch (action) {
    MailAction.move => 'Verschoben nach „${target?.path}“',
    MailAction.archive => 'Archiviert',
    MailAction.trash => 'In den Papierkorb gelegt',
    MailAction.delete => 'Endgültig gelöscht',
    MailAction.none => '',
  };

  Future<void> run(MailSync sync) async {
    final h = header;
    switch (action) {
      case MailAction.move:
      case MailAction.archive:
      case MailAction.trash:
        await sync.move(h.path, [h.uid], target!.path);
      case MailAction.delete:
        await sync.deleteForever(h.path, [h.uid]);
      case MailAction.none:
        break;
    }
  }
}

/// Bestimmt Zielordner und Rückfragen. `null` = abgebrochen oder nicht möglich (Hinweis wird gezeigt).
Future<PlannedMailAction?> planMailAction(BuildContext context, MailAction action, MailHeader h, MailAccount acc, List<MailFolder> folders) async {
  void hint(String t) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t)));
  final current = folders.where((f) => f.path == h.path).firstOrNull;
  switch (action) {
    case MailAction.none:
      return null;
    case MailAction.move:
      final t = await pickMailFolder(context, folders, exclude: h.path, title: 'Verschieben nach');
      return t == null ? null : PlannedMailAction(action, h, target: t);
    case MailAction.archive:
      final t = folders.where((f) => f.path == acc.archivePath).firstOrNull ?? folders.where((f) => f.flags == 'archive').firstOrNull;
      if (t == null) {
        hint('Kein Archivordner gewählt (⋮ → Konto bearbeiten).');
        return null;
      }
      if (t.path == h.path) return null;
      return PlannedMailAction(action, h, target: t);
    case MailAction.trash:
      final t = folders.where((f) => f.flags == 'trash').firstOrNull;
      // Im Papierkorb selbst heißt „Papierkorb“: endgültig löschen, mit Rückfrage.
      if (t == null || current?.flags == 'trash') {
        return await _confirmDelete(context) ? PlannedMailAction(MailAction.delete, h) : null;
      }
      return PlannedMailAction(action, h, target: t);
    case MailAction.delete:
      return PlannedMailAction(action, h);
  }
}

Future<bool> _confirmDelete(BuildContext context) async =>
    await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Endgültig löschen?'),
        content: const Text('Die Mail wird auf dem Server gelöscht und landet nicht im Papierkorb.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Abbrechen')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Löschen')),
        ],
      ),
    ) ??
    false;

/// Einstellung der Wischgesten.
Future<void> showSwipeSettings(BuildContext context) => showDialog<void>(
  context: context,
  builder: (ctx) => StatefulBuilder(
    builder: (ctx, setState) {
      Widget pick(String label, MailAction value, void Function(MailAction) set) => DropdownButtonFormField<MailAction>(
        initialValue: value,
        decoration: InputDecoration(labelText: label),
        items: [for (final a in MailAction.values) DropdownMenuItem(value: a, child: Row(children: [Icon(a.icon, size: 18), const SizedBox(width: 8), Text(a.label)]))],
        onChanged: (v) => setState(() => set(v ?? MailAction.none)),
      );
      return AlertDialog(
        title: const Text('Wischgesten'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            pick('Nach rechts wischen', MailAction.right, (a) => stows.mailSwipeRight.value = a.name),
            const SizedBox(height: 12),
            pick('Nach links wischen', MailAction.left, (a) => stows.mailSwipeLeft.value = a.name),
            const SizedBox(height: 12),
            const Text('Nach jeder Aktion bleibt einige Sekunden „Rückgängig“ stehen. „Endgültig löschen“ umgeht den Papierkorb.'),
          ],
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Fertig'))],
      );
    },
  ),
);
