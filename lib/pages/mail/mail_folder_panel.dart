import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:saber/data/mail/folder_tree.dart';
import 'package:saber/data/mail/mail_account.dart';
import 'package:saber/data/mail/mail_db.dart';
import 'package:saber/pages/mail/mail_actions.dart';

/// Favoriten-Ordner (konto-übergreifend) in der Mail-Datenbank: Schlüssel `fav` = JSON-Liste „konto|pfad“.
extension MailFavorites on MailDb {
  static String keyOf(String acc, String path) => '$acc|$path';

  List<String> favoriteKeys() {
    try {
      final s = getValue('fav');
      if (s == null) return [];
      return [for (final e in jsonDecode(s) as List) '$e'];
    } catch (_) {
      return [];
    }
  }

  bool isFavorite(String acc, String path) => favoriteKeys().contains(keyOf(acc, path));

  void toggleFavorite(String acc, String path) {
    final l = favoriteKeys();
    final k = keyOf(acc, path);
    if (!l.remove(k)) l.add(k);
    setValue('fav', jsonEncode(l));
  }
}

/// Ordner-Seitenreiter: „Alle Posteingänge“, Favoriten und je Konto der Ordnerbaum mit Zählern.
/// Mails (auch eine ganze Auswahl) lassen sich per Ziehen auf einen Ordner desselben Kontos verschieben.
class MailFolderPanel extends StatefulWidget {
  const MailFolderPanel({
    super.key,
    required this.accounts,
    required this.db,
    required this.currentAcc,
    required this.currentPath,
    required this.unified,
    required this.onUnified,
    required this.onFolder,
    required this.onDrop,
  });

  final List<MailAccount> accounts;
  final MailDb db;
  final String? currentAcc;
  final String? currentPath;
  final bool unified;
  final VoidCallback onUnified;
  final void Function(MailAccount acc, MailFolder folder) onFolder;
  final void Function(MailAccount acc, MailFolder folder, List<MailHeader> mails) onDrop;

  @override
  State<MailFolderPanel> createState() => _MailFolderPanelState();
}

class _MailFolderPanelState extends State<MailFolderPanel> {
  late final Set<String> _openAcc = {if (widget.currentAcc != null) widget.currentAcc!};
  final _openFolders = <String>{};
  var _favOpen = true;

  Widget _count(int n) => n <= 0
      ? const SizedBox.shrink()
      : Container(
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1),
          decoration: BoxDecoration(color: Theme.of(context).colorScheme.primary, borderRadius: BorderRadius.circular(10)),
          child: Text('$n', style: TextStyle(fontSize: 11, color: Theme.of(context).colorScheme.onPrimary)),
        );

  Widget _target(MailAccount a, MailFolder f, Widget Function(bool hover) build) {
    return DragTarget<List<MailHeader>>(
      onWillAcceptWithDetails: (d) => d.data.isNotEmpty && d.data.every((h) => h.acc == a.id) && d.data.any((h) => h.path != f.path),
      onAcceptWithDetails: (d) => widget.onDrop(a, f, d.data),
      builder: (context, cand, rej) => build(cand.isNotEmpty),
    );
  }

  Widget _folderTile(MailAccount a, MailFolder f, {required String label, int depth = 0, Widget? lead, bool showAcc = false}) {
    final selected = !widget.unified && widget.currentAcc == a.id && widget.currentPath == f.path;
    final fav = widget.db.isFavorite(a.id, f.path);
    return _target(
      a,
      f,
      (hover) => Material(
        color: hover ? Theme.of(context).colorScheme.tertiaryContainer : Colors.transparent,
        child: ListTile(
          key: Key('panel-folder-${a.id}-${f.path}'),
          dense: true,
          selected: selected,
          contentPadding: EdgeInsets.only(left: 12.0 + depth * 14, right: 4),
          leading: lead ?? Icon(mailFolderIcon(f.flags), size: 20),
          title: Text(showAcc ? '$label · ${a.label}' : label, maxLines: 1, overflow: TextOverflow.ellipsis),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _count(f.unseen),
              IconButton(
                tooltip: fav ? 'Aus Favoriten entfernen' : 'Zu Favoriten',
                visualDensity: VisualDensity.compact,
                icon: Icon(fav ? Icons.star : Icons.star_border, size: 18, color: fav ? Colors.amber.shade700 : null),
                onPressed: () => setState(() => widget.db.toggleFavorite(a.id, f.path)),
              ),
            ],
          ),
          onTap: () => widget.onFolder(a, f),
        ),
      ),
    );
  }

  List<Widget> _tree(MailAccount a) {
    final folders = widget.db.folders(a.id);
    if (folders.isEmpty) {
      return [const Padding(padding: EdgeInsets.fromLTRB(16, 4, 16, 8), child: Text('Ordner werden beim ersten Abruf geladen.', style: TextStyle(fontSize: 12)))];
    }
    final tree = buildFolderTree(folders);
    final open = {for (final k in _openFolders) if (k.startsWith('${a.id}|')) k.substring(a.id.length + 1)};
    final out = <Widget>[];
    for (final n in visibleFolderNodes(tree, open)) {
      final chevron = n.hasChildren
          ? IconButton(
              visualDensity: VisualDensity.compact,
              padding: EdgeInsets.zero,
              icon: Icon(open.contains(n.path) ? Icons.expand_more : Icons.chevron_right, size: 20),
              onPressed: () => setState(() {
                final k = '${a.id}|${n.path}';
                if (!_openFolders.remove(k)) _openFolders.add(k);
              }),
            )
          : const SizedBox(width: 40);
      final f = n.folder;
      if (f == null) {
        out.add(
          ListTile(
            dense: true,
            contentPadding: EdgeInsets.only(left: 12.0 + n.depth * 14),
            leading: chevron,
            title: Text(n.label, maxLines: 1, overflow: TextOverflow.ellipsis),
            onTap: () => setState(() {
              final k = '${a.id}|${n.path}';
              if (!_openFolders.remove(k)) _openFolders.add(k);
            }),
          ),
        );
      } else {
        out.add(_folderTile(a, f, label: n.label, depth: n.depth, lead: Row(mainAxisSize: MainAxisSize.min, children: [chevron, Icon(mailFolderIcon(f.flags), size: 20)])));
      }
    }
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final multi = widget.accounts.length > 1;
    final inboxUnseen = [
      for (final a in widget.accounts.where((a) => a.inUnified))
        for (final f in widget.db.folders(a.id).where((f) => f.flags == 'inbox')) f.unseen,
    ].fold<int>(0, (s, n) => s + n);
    final favs = <(MailAccount, MailFolder)>[];
    for (final k in widget.db.favoriteKeys()) {
      final i = k.indexOf('|');
      if (i < 0) continue;
      final a = widget.accounts.where((x) => x.id == k.substring(0, i)).firstOrNull;
      final f = a == null ? null : widget.db.folders(a.id).where((f) => f.path == k.substring(i + 1)).firstOrNull;
      if (a != null && f != null) favs.add((a, f));
    }
    return Material(
      color: Theme.of(context).colorScheme.surfaceContainerLow,
      child: SafeArea(
        child: ListView(
          key: const Key('mail-folder-panel'),
          padding: const EdgeInsets.symmetric(vertical: 8),
          children: [
            if (multi)
              ListTile(
                key: const Key('panel-unified'),
                dense: true,
                selected: widget.unified,
                leading: const Icon(Icons.all_inbox, size: 20),
                title: const Text('Alle Posteingänge'),
                trailing: _count(inboxUnseen),
                onTap: widget.onUnified,
              ),
            ListTile(
              dense: true,
              leading: Icon(_favOpen ? Icons.expand_more : Icons.chevron_right, size: 20),
              title: Text('Favoriten', style: Theme.of(context).textTheme.titleSmall),
              onTap: () => setState(() => _favOpen = !_favOpen),
            ),
            if (_favOpen)
              if (favs.isEmpty)
                const Padding(padding: EdgeInsets.fromLTRB(16, 0, 16, 8), child: Text('Mit dem Stern bei einem Ordner machst du ihn zum Favoriten.', style: TextStyle(fontSize: 12)))
              else
                for (final (a, f) in favs) _folderTile(a, f, label: f.name.isEmpty ? f.path : f.name, showAcc: multi, lead: const Icon(Icons.star, size: 20, color: Colors.amber)),
            const Divider(),
            for (final a in widget.accounts) ...[
              ListTile(
                dense: true,
                leading: Icon(_openAcc.contains(a.id) ? Icons.expand_more : Icons.chevron_right, size: 20),
                title: Text(a.label, style: Theme.of(context).textTheme.titleSmall, maxLines: 1, overflow: TextOverflow.ellipsis),
                onTap: () => setState(() {
                  if (!_openAcc.remove(a.id)) _openAcc.add(a.id);
                }),
              ),
              if (_openAcc.contains(a.id)) ..._tree(a),
            ],
          ],
        ),
      ),
    );
  }
}
