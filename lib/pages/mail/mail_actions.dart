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

/// Ordnerauswahl als Blatt von unten, mit Suche. [top]: häufig genutzte Ziele
/// (werden oben angeboten). [exclude]: aktueller Ordner.
Future<MailFolder?> pickMailFolder(
  BuildContext context,
  List<MailFolder> folders, {
  String? exclude,
  String title = 'Ordner wählen',
  String? selected,
  List<String> top = const [],
}) {
  return showModalBottomSheet<MailFolder>(
    context: context,
    isScrollControlled: true,
    builder: (ctx) => _FolderPicker(folders: folders, exclude: exclude, title: title, selected: selected, top: top),
  );
}

/// Filtert Ordner nach Teilwort im Pfad (Groß-/Kleinschreibung egal, auch Umlaute).
List<MailFolder> filterMailFolders(List<MailFolder> folders, String query) {
  final q = query.trim().toLowerCase();
  if (q.isEmpty) return folders;
  return folders.where((f) => f.path.toLowerCase().contains(q)).toList();
}

class _FolderPicker extends StatefulWidget {
  const _FolderPicker({required this.folders, this.exclude, required this.title, this.selected, this.top = const []});
  final List<MailFolder> folders;
  final String? exclude;
  final String title;
  final String? selected;
  final List<String> top;

  @override
  State<_FolderPicker> createState() => _FolderPickerState();
}

class _FolderPickerState extends State<_FolderPicker> {
  var _q = '';

  Widget _tile(MailFolder f) => ListTile(
    dense: true,
    leading: Icon(mailFolderIcon(f.flags)),
    title: Text(f.path),
    trailing: f.unseen > 0 ? Text('${f.unseen}') : null,
    selected: f.path == widget.selected,
    onTap: () => Navigator.pop(context, f),
  );

  @override
  Widget build(BuildContext context) {
    final all = widget.folders.where((f) => f.path != widget.exclude).toList();
    final byPath = {for (final f in all) f.path: f};
    final top = _q.isEmpty ? [for (final p in widget.top) ?byPath[p]] : const <MailFolder>[];
    final list = filterMailFolders(all, _q);
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.85),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(padding: const EdgeInsets.fromLTRB(12, 12, 12, 4), child: Text(widget.title, style: Theme.of(context).textTheme.titleMedium)),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: TextField(
                  key: const Key('mail-folder-search'),
                  decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Ordner suchen', isDense: true),
                  onChanged: (v) => setState(() => _q = v),
                ),
              ),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    if (top.isNotEmpty) ...[
                      const Padding(padding: EdgeInsets.fromLTRB(16, 10, 16, 2), child: Text('Häufig genutzt')),
                      for (final f in top) _tile(f),
                      const Divider(),
                    ],
                    for (final f in list) _tile(f),
                    if (list.isEmpty) const Padding(padding: EdgeInsets.all(24), child: Text('Kein Ordner gefunden.', textAlign: TextAlign.center)),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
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
        await sync.move(h.path, [h.uid], target!.path);
        sync.db.noteMoveTarget(h.acc, target!.path);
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
Future<PlannedMailAction?> planMailAction(BuildContext context, MailAction action, MailHeader h, MailAccount acc, List<MailFolder> folders, {List<String> top = const []}) async {
  void hint(String t) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t)));
  final current = folders.where((f) => f.path == h.path).firstOrNull;
  switch (action) {
    case MailAction.none:
      return null;
    case MailAction.move:
      final t = await pickMailFolder(context, folders, exclude: h.path, title: 'Verschieben nach', top: top);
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

/// Abruf im Hintergrund und Meldungen.
Future<void> showMailFetchSettings(BuildContext context) => showDialog<void>(
  context: context,
  builder: (ctx) => StatefulBuilder(
    builder: (ctx, setState) => AlertDialog(
      title: const Text('Abruf und Meldungen'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          DropdownButtonFormField<int>(
            initialValue: const [0, 15, 30, 60, 180].contains(stows.mailFetchMin.value) ? stows.mailFetchMin.value : 15,
            decoration: const InputDecoration(labelText: 'Posteingänge im Hintergrund abrufen'),
            items: const [
              DropdownMenuItem(value: 0, child: Text('Aus')),
              DropdownMenuItem(value: 15, child: Text('alle 15 Minuten')),
              DropdownMenuItem(value: 30, child: Text('alle 30 Minuten')),
              DropdownMenuItem(value: 60, child: Text('jede Stunde')),
              DropdownMenuItem(value: 180, child: Text('alle 3 Stunden')),
            ],
            onChanged: (v) => setState(() => stows.mailFetchMin.value = v ?? 15),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Bei neuen Mails melden'),
            value: stows.mailNotify.value,
            onChanged: (v) => setState(() => stows.mailNotify.value = v),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Absender und Betreff in der Meldung zeigen'),
            subtitle: const Text('Auf dem gesperrten Bildschirm wird der Inhalt immer verborgen.'),
            value: stows.mailNotifyContent.value,
            onChanged: stows.mailNotify.value ? (v) => setState(() => stows.mailNotifyContent.value = v) : null,
          ),
          const SizedBox(height: 8),
          const Text('Android kann den Abruf verzögern, wenn der Akku gespart wird. Feder fragt immer den ganzen Posteingang ab, nie Inhalte von Mails.'),
        ],
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Fertig'))],
    ),
  ),
);
