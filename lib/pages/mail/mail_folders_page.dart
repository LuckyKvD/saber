import 'package:saber/components/theming/feder_context_menu.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/mail/mail_account.dart';
import 'package:saber/data/mail/mail_db.dart';
import 'package:saber/data/mail/mail_sync.dart';
import 'package:saber/pages/mail/mail_actions.dart';

/// Ordner eines Kontos anlegen, umbenennen und löschen (direkt auf dem Server).
class MailFoldersPage extends StatefulWidget {
  const MailFoldersPage({super.key, required this.account, required this.db});

  final MailAccount account;
  final MailDb db;

  @override
  State<MailFoldersPage> createState() => _MailFoldersPageState();
}

class _MailFoldersPageState extends State<MailFoldersPage> {
  late List<MailFolder> _folders = widget.db.folders(widget.account.id);
  var _q = '';
  var _busy = false;

  MailSync get _sync => MailSync(widget.account, widget.db);

  Future<void> _do(Future<void> Function() action, String done) async {
    setState(() => _busy = true);
    try {
      await action();
      await _sync.syncFolders();
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(done)));
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Fehlgeschlagen: $e')));
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _folders = widget.db.folders(widget.account.id);
        });
      }
    }
  }

  Future<String?> _askName(String title, {String initial = ''}) {
    final c = TextEditingController(text: initial);
    return showDialog<String>(useRootNavigator: false, 
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: TextField(contextMenuBuilder: federContextMenu, controller: c, autofocus: true, decoration: const InputDecoration(labelText: 'Name')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Abbrechen')),
          FilledButton(onPressed: () => Navigator.pop(ctx, c.text.trim()), child: const Text('OK')),
        ],
      ),
    ).whenComplete(c.dispose);
  }

  Future<void> _create() async {
    final parent = await showModalBottomSheet<String>(useRootNavigator: false, 
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(leading: const Icon(Icons.folder_outlined), title: const Text('Oberste Ebene'), onTap: () => Navigator.pop(ctx, '')),
            ListTile(leading: const Icon(Icons.subdirectory_arrow_right), title: const Text('Als Unterordner von …'), onTap: () => Navigator.pop(ctx, '…')),
          ],
        ),
      ),
    );
    if (parent == null || !mounted) return;
    String? parentPath;
    if (parent == '…') {
      final p = await pickMailFolder(context, _folders, title: 'Übergeordneter Ordner');
      if (p == null) return;
      parentPath = p.path;
    }
    final name = await _askName('Neuer Ordner');
    if (name == null || name.isEmpty) return;
    await _do(() => _sync.createFolder(name, parentPath: parentPath), 'Ordner angelegt.');
  }

  Future<void> _rename(MailFolder f) async {
    final current = f.sep.isEmpty ? f.path : f.path.split(f.sep).last;
    final name = await _askName('Ordner umbenennen', initial: current);
    if (name == null || name.isEmpty || name == current) return;
    await _do(() => _sync.renameFolder(f.path, name), 'Ordner umbenannt.');
  }

  Future<void> _delete(MailFolder f) async {
    final ok = await showDialog<bool>(useRootNavigator: false, 
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Ordner löschen?'),
        content: Text('„${f.path}“ wird mit allen Mails darin auf dem Server gelöscht. Unterordner können je nach Server ebenfalls verschwinden. Das lässt sich nicht rückgängig machen.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Abbrechen')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Löschen')),
        ],
      ),
    );
    if (ok != true) return;
    await _do(() => _sync.deleteFolder(f.path), 'Ordner gelöscht.');
  }

  Widget _menu(MailFolder f) => f.flags.isNotEmpty
      ? const SizedBox.shrink()
      : PopupMenuButton<String>(
          enabled: !_busy,
          onSelected: (v) => v == 'rename' ? _rename(f) : _delete(f),
          itemBuilder: (_) => const [
            PopupMenuItem(value: 'rename', child: Text('Umbenennen')),
            PopupMenuItem(value: 'delete', child: Text('Löschen')),
          ],
        );

  @override
  Widget build(BuildContext context) {
    final list = filterMailFolders(_folders, _q);
    return Scaffold(
      appBar: AppBar(title: const Text('Ordner verwalten')),
      floatingActionButton: FloatingActionButton(
        key: const Key('mail-folder-new'),
        onPressed: _busy ? null : _create,
        tooltip: 'Neuer Ordner',
        child: const Icon(Icons.create_new_folder_outlined),
      ),
      body: Column(
        children: [
          if (_busy) const LinearProgressIndicator(minHeight: 2),
          Padding(
            padding: const EdgeInsets.all(12),
            child: TextField(contextMenuBuilder: federContextMenu, 
              decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Ordner suchen', isDense: true),
              onChanged: (v) => setState(() => _q = v),
            ),
          ),
          Expanded(
            child: ListView(
              children: [
                if (_q.trim().isEmpty)
                  MailFolderTree(
                    folders: _folders,
                    itemBuilder: (n, exp, toggle) => mailFolderTreeTile(context, n, exp, toggle, trailing: n.folder == null ? const SizedBox.shrink() : _menu(n.folder!)),
                  )
                else
                  for (final f in list)
                    ListTile(
                      dense: true,
                      leading: Icon(mailFolderIcon(f.flags)),
                      title: Text(f.path),
                      trailing: _menu(f),
                    ),
                const SizedBox(height: 80),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
