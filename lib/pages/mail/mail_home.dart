import 'package:material_ui/material_ui.dart';
import 'package:saber/data/crypto/feder_session.dart';
import 'package:saber/data/mail/mail_account.dart';
import 'package:saber/data/mail/mail_db.dart';
import 'package:saber/data/mail/mail_sync.dart';
import 'package:saber/pages/mail/mail_account_page.dart';
import 'package:saber/pages/mail/mail_read_page.dart';
import 'package:saber/pages/mail/server_check_page.dart';

/// Chip „E-Mail“ im Organizer: Konten, Ordner, Kopfzeilen, Lesen.
class MailHome extends StatefulWidget {
  const MailHome({super.key, this.loadAccounts});

  /// Für Tests: Konten ohne sicheren Speicher liefern.
  final Future<List<MailAccount>> Function()? loadAccounts;

  @override
  State<MailHome> createState() => _MailHomeState();
}

class _MailHomeState extends State<MailHome> {
  List<MailAccount>? _accounts;
  MailAccount? _acc;
  MailDb? _db;
  String? _error;
  List<MailFolder> _folders = const [];
  MailFolder? _folder;
  List<MailHeader> _headers = const [];
  int _total = 0;
  var _limit = 200;
  var _busy = false;
  String _progress = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final accounts = await (widget.loadAccounts ?? MailAccounts.load)();
    if (!mounted) return;
    setState(() => _accounts = accounts);
    if (accounts.isEmpty) return;
    if (!FederSession.isUnlocked) {
      setState(() => _error = 'Feder ist nicht entsperrt. Die Mail-Datenbank ist mit deinem Feder-Schlüssel verschlüsselt.');
      return;
    }
    try {
      _db = await MailDb.instance();
    } catch (e) {
      if (mounted) setState(() => _error = 'Mail-Datenbank lässt sich nicht öffnen: $e');
      return;
    }
    _acc = accounts.firstWhere((a) => a.id == _acc?.id, orElse: () => accounts.first);
    _showLocal();
    MailSync.updateBadge(_db!, accounts);
    await _refresh(folders: _folders.isEmpty);
  }

  void _showLocal() {
    final db = _db, acc = _acc;
    if (db == null || acc == null) return;
    final folders = db.folders(acc.id);
    final current = folders.where((f) => f.path == _folder?.path).firstOrNull ?? folders.where((f) => f.flags == 'inbox').firstOrNull ?? folders.firstOrNull;
    setState(() {
      _folders = folders;
      _folder = current;
      _headers = current == null ? const [] : db.headers(acc.id, current.path, limit: _limit);
      _total = current == null ? 0 : db.count(acc.id, current.path);
    });
  }

  Future<void> _refresh({bool folders = false}) async {
    final db = _db, acc = _acc;
    if (db == null || acc == null || _busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final sync = MailSync(acc, db)..onProgress = (t) {
        if (mounted) setState(() => _progress = t);
      };
    try {
      if (folders || _folders.isEmpty) {
        await sync.syncFolders();
        _showLocal();
      }
      final f = _folder;
      if (f != null) {
        await sync.syncHeaders(f.path);
        _showLocal();
      }
      MailSync.updateBadge(db, _accounts ?? const []);
    } catch (e) {
      if (mounted) setState(() => _error = 'Abgleich fehlgeschlagen: $e');
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _progress = '';
        });
      }
    }
  }

  Future<void> _pickFolder() async {
    final picked = await showModalBottomSheet<MailFolder>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.8),
          child: ListView(
            shrinkWrap: true,
            children: [
              for (final f in _folders)
                ListTile(
                  leading: Icon(_folderIcon(f.flags)),
                  title: Text(f.path),
                  trailing: f.unseen > 0 ? Text('${f.unseen}') : null,
                  selected: f.path == _folder?.path,
                  onTap: () => Navigator.pop(ctx, f),
                ),
            ],
          ),
        ),
      ),
    );
    if (picked == null) return;
    setState(() {
      _folder = picked;
      _limit = 200;
    });
    _showLocal();
    await _refresh();
  }

  static IconData _folderIcon(String flags) => switch (flags) {
    'inbox' => Icons.inbox,
    'sent' => Icons.send_outlined,
    'drafts' => Icons.drafts_outlined,
    'trash' => Icons.delete_outline,
    'junk' => Icons.report_gmailerrorred,
    'archive' => Icons.archive_outlined,
    _ => Icons.folder_outlined,
  };

  Future<void> _editAccount([MailAccount? a]) async {
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => MailAccountPage(account: a, folders: a == null ? const [] : _folders)),
    );
    if (changed == true) {
      if (a != null && _db != null) {
        final still = (await MailAccounts.load()).any((x) => x.id == a.id);
        if (!still) {
          _db!.removeAccount(a.id);
          _acc = null;
          _folders = const [];
          _folder = null;
        }
      }
      await _load();
    }
  }

  String _date(DateTime d) {
    final now = DateTime.now();
    String two(int n) => n.toString().padLeft(2, '0');
    if (d.year == now.year && d.month == now.month && d.day == now.day) return '${two(d.hour)}:${two(d.minute)}';
    if (d.year == now.year) return '${two(d.day)}.${two(d.month)}.';
    return '${two(d.day)}.${two(d.month)}.${d.year % 100}';
  }

  @override
  Widget build(BuildContext context) {
    final accounts = _accounts;
    if (accounts == null) return const Center(child: CircularProgressIndicator());
    if (accounts.isEmpty) return _empty();

    final acc = _acc;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 0, 4, 0),
          child: Row(
            children: [
              if (accounts.length > 1)
                DropdownButton<String>(
                  value: acc?.id,
                  underline: const SizedBox.shrink(),
                  items: [for (final a in accounts) DropdownMenuItem(value: a.id, child: Text(a.label))],
                  onChanged: (id) {
                    _acc = accounts.firstWhere((a) => a.id == id);
                    _folder = null;
                    _folders = const [];
                    _showLocal();
                    _refresh(folders: true);
                  },
                ),
              Expanded(
                child: TextButton.icon(
                  key: const Key('mail-folder'),
                  onPressed: _folders.isEmpty ? null : _pickFolder,
                  icon: Icon(_folderIcon(_folder?.flags ?? '')),
                  label: Align(
                    alignment: Alignment.centerLeft,
                    child: Text(_folder?.path ?? 'Ordner', overflow: TextOverflow.ellipsis),
                  ),
                ),
              ),
              IconButton(
                key: const Key('mail-refresh'),
                tooltip: 'Abgleichen',
                onPressed: _busy ? null : () => _refresh(folders: true),
                icon: const Icon(Icons.sync),
              ),
              PopupMenuButton<String>(
                onSelected: (v) {
                  switch (v) {
                    case 'new':
                      _editAccount();
                    case 'edit':
                      _editAccount(acc);
                    case 'check':
                      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const ServerCheckPage()));
                  }
                },
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 'edit', child: Text('Konto bearbeiten')),
                  PopupMenuItem(value: 'new', child: Text('Konto hinzufügen')),
                  PopupMenuItem(value: 'check', child: Text('Server prüfen')),
                ],
              ),
            ],
          ),
        ),
        if (_busy) LinearProgressIndicator(minHeight: 2),
        if (_progress.isNotEmpty)
          Padding(padding: const EdgeInsets.symmetric(vertical: 4), child: Text(_progress, style: Theme.of(context).textTheme.bodySmall)),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.all(8),
            child: Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
          ),
        Expanded(
          child: RefreshIndicator(
            onRefresh: () => _refresh(),
            child: _headers.isEmpty
                ? ListView(children: [
                    Padding(
                      padding: const EdgeInsets.all(32),
                      child: Text(_busy ? 'Wird geladen …' : 'Keine Mails in diesem Zeitraum.', textAlign: TextAlign.center),
                    ),
                  ])
                : NotificationListener<ScrollNotification>(
                    onNotification: (n) {
                      if (n.metrics.extentAfter < 600 && _headers.length < _total) {
                        _limit += 200;
                        _showLocal();
                      }
                      return false;
                    },
                    child: ListView.separated(
                      key: const Key('mail-list'),
                      itemCount: _headers.length,
                      separatorBuilder: (_, _) => const Divider(height: 1),
                      itemBuilder: (_, i) => _tile(_headers[i]),
                    ),
                  ),
          ),
        ),
      ],
    );
  }

  Widget _tile(MailHeader h) {
    final bold = h.seen ? null : const TextStyle(fontWeight: FontWeight.bold);
    return ListTile(
      dense: true,
      leading: h.flagged
          ? const Icon(Icons.flag, color: Colors.orange)
          : h.answered
          ? const Icon(Icons.reply, size: 20)
          : Icon(h.seen ? Icons.mail_outline : Icons.mark_email_unread, size: 20),
      title: Row(
        children: [
          Expanded(child: Text(h.fromLabel, maxLines: 1, overflow: TextOverflow.ellipsis, style: bold)),
          Text(_date(h.date), style: Theme.of(context).textTheme.bodySmall),
        ],
      ),
      subtitle: Text(h.subject.isEmpty ? '(kein Betreff)' : h.subject, maxLines: 1, overflow: TextOverflow.ellipsis, style: bold),
      onTap: () async {
        final acc = _acc, db = _db;
        if (acc == null || db == null) return;
        await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => MailReadPage(sync: MailSync(acc, db), header: h)));
        _showLocal();
        MailSync.updateBadge(db, _accounts ?? const []);
      },
    );
  }

  Widget _empty() => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.mail_outline, size: 48),
          const SizedBox(height: 12),
          const Text(
            'Noch kein Postfach eingerichtet.',
            key: Key('org-mail-soon'),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 20),
          FilledButton.icon(
            key: const Key('mail-add-account'),
            icon: const Icon(Icons.add),
            label: const Text('Konto hinzufügen'),
            onPressed: () => _editAccount(),
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            key: const Key('mail-server-check'),
            icon: const Icon(Icons.dns_outlined),
            label: const Text('Server prüfen'),
            onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const ServerCheckPage())),
          ),
        ],
      ),
    ),
  );
}
