import 'package:material_ui/material_ui.dart';
import 'package:saber/data/crypto/feder_session.dart';
import 'package:saber/data/mail/mail_account.dart';
import 'package:saber/data/mail/mail_db.dart';
import 'package:saber/data/mail/mail_sync.dart';
import 'package:saber/pages/mail/mail_account_page.dart';
import 'package:saber/pages/mail/mail_actions.dart';
import 'package:saber/pages/mail/mail_search_page.dart';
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

  /// UIDs, deren Aktion noch in der Rückgängig-Frist ist (aus der Liste ausgeblendet).
  final _pending = <int>{};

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
      _headers = current == null ? const [] : db.headers(acc.id, current.path, limit: _limit).where((h) => !_pending.contains(h.uid)).toList();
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
    final picked = await pickMailFolder(context, _folders, selected: _folder?.path);
    if (picked == null) return;
    setState(() {
      _folder = picked;
      _limit = 200;
    });
    _showLocal();
    await _refresh();
  }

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

  Future<bool> _swipe(MailHeader h, MailAction action) async {
    final acc = _acc, db = _db;
    if (acc == null || db == null) return false;
    final plan = await planMailAction(context, action, h, acc, _folders);
    if (plan == null || !mounted) return false;
    setState(() {
      _pending.add(h.uid);
      _headers = _headers.where((x) => x.uid != h.uid).toList();
    });
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    final reason = await messenger
        .showSnackBar(SnackBar(
          content: Text(plan.doneText),
          duration: const Duration(seconds: 5),
          action: SnackBarAction(label: 'Rückgängig', onPressed: () {}),
        ))
        .closed;
    if (reason == SnackBarClosedReason.action) {
      _pending.remove(h.uid);
      if (mounted) _showLocal();
      return true;
    }
    try {
      await plan.run(MailSync(acc, db));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('Aktion fehlgeschlagen: $e')));
    } finally {
      _pending.remove(h.uid);
      if (mounted) _showLocal();
    }
    return true;
  }

  Future<void> _loadOlder() async {
    final acc = _acc, db = _db, f = _folder;
    if (acc == null || db == null || f == null || _busy) return;
    final add = await showModalBottomSheet<int>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Padding(padding: EdgeInsets.all(12), child: Text('Ältere Mails laden')),
            for (final m in const [1, 3, 6, 12]) ListTile(title: Text('+ $m ${m == 1 ? 'Monat' : 'Monate'}'), onTap: () => Navigator.pop(ctx, m)),
            ListTile(title: const Text('Alle'), subtitle: const Text('Bei großen Ordnern dauert das länger.'), onTap: () => Navigator.pop(ctx, 0)),
          ],
        ),
      ),
    );
    if (add == null) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await (MailSync(acc, db)..onProgress = (t) {
            if (mounted) setState(() => _progress = t);
          })
          .loadOlder(f.path, add);
      _showLocal();
    } catch (e) {
      if (mounted) setState(() => _error = 'Nachladen fehlgeschlagen: $e');
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _progress = '';
        });
      }
    }
  }

  String _rangeText() {
    final acc = _acc, db = _db, f = _folder;
    if (acc == null || db == null || f == null) return '';
    final m = db.folderMonths(acc.id, f.path) ?? acc.months;
    return m <= 0 ? 'Alle Mails dieses Ordners sind geladen.' : 'Geladen: die letzten $m ${m == 1 ? 'Monat' : 'Monate'}.';
  }

  Future<void> _emptyTrash() async {
    final acc = _acc, db = _db, f = _folder;
    if (acc == null || db == null || f == null) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Papierkorb leeren?'),
        content: const Text('Alle Mails im Papierkorb werden auf dem Server endgültig gelöscht. Das lässt sich nicht rückgängig machen.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Abbrechen')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Leeren')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _busy = true);
    try {
      final n = await MailSync(acc, db).emptyFolder(f.path);
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$n Mails endgültig gelöscht.')));
    } catch (e) {
      if (mounted) setState(() => _error = 'Leeren fehlgeschlagen: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
      _showLocal();
    }
  }

  void _openSearch() {
    final acc = _acc, db = _db;
    if (acc == null || db == null) return;
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => MailSearchPage(account: acc, db: db, folders: _folders, folder: _folder))).then((_) => _showLocal());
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
                  icon: Icon(mailFolderIcon(_folder?.flags ?? '')),
                  label: Align(
                    alignment: Alignment.centerLeft,
                    child: Text(_folder?.path ?? 'Ordner', overflow: TextOverflow.ellipsis),
                  ),
                ),
              ),
              IconButton(
                key: const Key('mail-search'),
                tooltip: 'Suchen',
                onPressed: _folders.isEmpty ? null : _openSearch,
                icon: const Icon(Icons.search),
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
                    case 'swipe':
                      showSwipeSettings(context);
                    case 'empty':
                      _emptyTrash();
                    case 'check':
                      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const ServerCheckPage()));
                  }
                },
                itemBuilder: (_) => [
                  if (_folder?.flags == 'trash') const PopupMenuItem(value: 'empty', child: Text('Papierkorb leeren')),
                  const PopupMenuItem(value: 'swipe', child: Text('Wischgesten')),
                  const PopupMenuItem(value: 'edit', child: Text('Konto bearbeiten')),
                  const PopupMenuItem(value: 'new', child: Text('Konto hinzufügen')),
                  const PopupMenuItem(value: 'check', child: Text('Server prüfen')),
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
                    if (!_busy && _folder != null) _footer(),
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
                      itemCount: _headers.length + 1,
                      separatorBuilder: (_, _) => const Divider(height: 1),
                      itemBuilder: (_, i) => i < _headers.length ? _swipeable(_headers[i]) : _footer(),
                    ),
                  ),
          ),
        ),
      ],
    );
  }

  Widget _footer() {
    if (_headers.length < _total) return const SizedBox(height: 48);
    final all = _rangeText().startsWith('Alle');
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 12),
      child: Column(
        children: [
          Text(_rangeText(), style: Theme.of(context).textTheme.bodySmall),
          if (!all) ...[
            const SizedBox(height: 8),
            OutlinedButton.icon(
              key: const Key('mail-load-older'),
              onPressed: _busy ? null : _loadOlder,
              icon: const Icon(Icons.history),
              label: const Text('Ältere Mails laden'),
            ),
          ],
        ],
      ),
    );
  }

  Widget _swipeBg(MailAction a, Alignment align) => Container(
    color: a == MailAction.delete || a == MailAction.trash ? Colors.red.shade400 : Theme.of(context).colorScheme.primary,
    alignment: align,
    padding: const EdgeInsets.symmetric(horizontal: 20),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [Icon(a.icon, color: Colors.white), const SizedBox(width: 8), Text(a.label, style: const TextStyle(color: Colors.white))],
    ),
  );

  Widget _swipeable(MailHeader h) {
    final right = MailAction.right, left = MailAction.left;
    if (right == MailAction.none && left == MailAction.none) return _tile(h);
    return Dismissible(
      key: ValueKey('${h.path}/${h.uid}'),
      direction: right == MailAction.none
          ? DismissDirection.endToStart
          : left == MailAction.none
          ? DismissDirection.startToEnd
          : DismissDirection.horizontal,
      background: _swipeBg(right, Alignment.centerLeft),
      secondaryBackground: _swipeBg(left, Alignment.centerRight),
      // Die Zeile bleibt stehen, bis Ziel/Rückfrage geklärt sind; das Ausblenden übernimmt _swipe.
      confirmDismiss: (dir) async {
        _swipe(h, dir == DismissDirection.startToEnd ? right : left);
        return false;
      },
      child: _tile(h),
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
