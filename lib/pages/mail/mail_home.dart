import 'dart:async';
import 'package:saber/data/net_errors.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/crypto/feder_session.dart';
import 'package:saber/data/mail/mail_account.dart';
import 'package:saber/data/mail/mail_color.dart';
import 'package:saber/data/mail/mail_db.dart';
import 'package:saber/data/mail/mail_service.dart';
import 'package:saber/data/mail/mail_rules.dart';
import 'package:saber/data/mail/mail_sort.dart';
import 'package:saber/data/mail/mail_sync.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/pages/mail/mail_counts.dart';
import 'package:saber/pages/mail/mail_account_page.dart';
import 'package:saber/data/mail/mail_compose.dart';
import 'package:saber/components/mail_pip.dart';
import 'package:saber/components/offline_banner.dart';
import 'package:saber/pages/mail/mail_actions.dart';
import 'package:saber/pages/mail/mail_compose_page.dart';
import 'package:saber/pages/mail/mail_signature_page.dart';
import 'package:saber/pages/mail/mail_folder_panel.dart';
import 'package:saber/data/mail/mail_pins.dart';
import 'package:saber/pages/mail/mail_folders_page.dart';
import 'package:saber/pages/mail/mail_search_page.dart';
import 'package:saber/pages/mail/mail_read_page.dart';
import 'package:saber/pages/mail/mail_rules_page.dart';
import 'package:saber/pages/mail/mail_snooze.dart';
import 'package:saber/pages/mail/server_check_page.dart';
import 'package:saber/pages/organizer/organizer_page.dart';
import 'package:saber/components/theming/feder_context_menu.dart';

/// Chip „E-Mail“ im Organizer: Konten, Ordner, Kopfzeilen, Lesen.
class MailHome extends StatefulWidget {
  const MailHome({super.key, this.loadAccounts});

  /// Für Tests: Konten ohne sicheren Speicher liefern.
  final Future<List<MailAccount>> Function()? loadAccounts;

  /// Vom Widget gesetzt: diese Mail soll geöffnet werden, sobald der Mail-Reiter bereit ist.
  static final ValueNotifier<({String acc, String path, int uid})?> openRequest = ValueNotifier(null);

  @override
  State<MailHome> createState() => _MailHomeState();
}

class _MailHomeState extends State<MailHome> {
  List<MailAccount>? _accounts;
  MailAccount? _acc;
  MailDb? _db;
  String? _error;

  /// Kein Netz oder zu langsam: ruhiger Hinweis statt roter Fehlerzeile; die gespeicherten Mails bleiben sichtbar.
  bool _offline = false;
  List<MailFolder> _folders = const [];
  MailFolder? _folder;
  List<MailHeader> _headers = const [];
  int _total = 0;
  var _limit = 200;
  var _busy = false;
  String _progress = '';

  /// UIDs, deren Aktion noch in der Rückgängig-Frist ist (aus der Liste ausgeblendet).
  final _pending = <String>{};

  static String _key(MailHeader h) => '${h.acc}/${h.path}/${h.uid}';

  /// Sammeleingang: Posteingänge aller Konten zusammen.
  var _unified = false;
  var _startChosen = false;

  /// Ordner-Seitenreiter als Überlagerung (schmale Bildschirme) und ob ein Ziehen ihn geöffnet hat.
  var _panelOpen = false;
  var _panelByDrag = false;
  static const _wideWidth = 840.0;
  bool get _wideNow {
    final pin = stows.mailPanelPin.value;
    return pin == 1 || (pin == -1 && MediaQuery.sizeOf(context).width >= _wideWidth);
  }

  /// Mehrfachauswahl (lang drücken startet sie).
  final _selected = <String, MailHeader>{};
  bool get _selecting => _selected.isNotEmpty;

  void _toggleSelect(MailHeader h) => setState(() {
    if (_selected.remove(_key(h)) == null) _selected[_key(h)] = h;
  });

  /// Filter der Liste (alle, ungelesen, gelesen, markiert).
  var _filter = MailFilter.all;

  MailAccount? _accOf(MailHeader h) => (_accounts ?? const <MailAccount>[]).where((a) => a.id == h.acc).firstOrNull;

  @override
  void initState() {
    super.initState();
    MailService.instance.changed.addListener(_onServiceChanged);
    MailHome.openRequest.addListener(_checkOpen);
    MailService.instance.mailVisible = () => mounted && OrganizerPage.last == OrganizerTab.mail && (ModalRoute.of(context)?.isCurrent ?? true);
    _load();
  }

  @override
  void dispose() {
    MailService.instance.changed.removeListener(_onServiceChanged);
    MailHome.openRequest.removeListener(_checkOpen);
    MailService.instance.mailVisible = null;
    super.dispose();
  }

  /// Mail aus dem Widget öffnen, sobald Konten und Datenbank da sind (dieselbe Öffnung wie beim Antippen in der Liste).
  void _checkOpen() {
    final r = MailHome.openRequest.value;
    final db = _db;
    if (r == null || db == null || !mounted) return;
    MailHome.openRequest.value = null;
    final h = db.headerAt(r.acc, r.path, r.uid);
    final acc = h == null ? null : _accOf(h);
    if (h == null || acc == null) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(const SnackBar(content: Text('Die Mail aus dem Widget gibt es hier nicht mehr.')));
      return;
    }
    unawaited(_openRead(h, acc, db));
  }

  Future<void> _openRead(MailHeader h, MailAccount acc, MailDb db) async {
    final plan = await Navigator.of(context).push<PlannedMailAction>(MaterialPageRoute(builder: (_) => MailReadPage(sync: MailSync(acc, db), header: h)));
    if (!mounted) return;
    _showLocal();
    if (plan != null) await _runPlanned(plan);
    MailSync.updateBadge(db, _accounts ?? const []);
  }

  void _onServiceChanged() {
    if (mounted && !_busy) _showLocal();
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
    if (!_startChosen) {
      _startChosen = true;
      // Beim Start immer den Sammeleingang zeigen, sobald mehrere Konten dabei sind.
      if (accounts.where((a) => a.inUnified).length > 1) _unified = true;
    }
    _showLocal();
    _checkOpen();
    MailSync.updateBadge(_db!, accounts);
    await _refresh(folders: _folders.isEmpty);
  }

  /// Angeheftete Mails erscheinen trotz Filter nur, wenn sie ihn erfüllen.
  bool _pinOk(MailHeader h) => switch (_filter) {
    MailFilter.all => true,
    MailFilter.unread => !h.seen,
    MailFilter.read => h.seen,
    MailFilter.flagged => h.flagged,
  };

  Future<void> _bulkPin() async {
    final db = _db;
    if (db == null) return;
    final list = _selected.values.toList();
    final allPinned = list.every(db.isPinned);
    db.setPinned(list, !allPinned);
    setState(_selected.clear);
    _showLocal();
  }

  var _releasing = false;

  /// Fällige Erinnerungen wieder als ungelesen zeigen.
  Future<void> _releaseSnoozes() async {
    final db = _db;
    if (db == null || _releasing || db.dueSnoozed(DateTime.now()).isEmpty) return;
    _releasing = true;
    try {
      for (final a in _accounts ?? const <MailAccount>[]) {
        await MailSync(a, db).releaseDueSnoozes();
      }
      // Reste (Konto nicht mehr vorhanden) verwerfen, damit es nicht endlos weiterläuft.
      for (final h in db.dueSnoozed(DateTime.now())) {
        db.unsnooze(h.acc, h.path, h.uid);
      }
    } catch (_) {
    } finally {
      _releasing = false;
    }
    if (mounted) _showLocal();
  }

  Future<void> _bulkSnooze() async {
    final db = _db;
    if (db == null || _selected.isEmpty) return;
    final list = _selected.values.toList();
    if (await snoozeMails(context, db, list) && mounted) {
      setState(_selected.clear);
      _showLocal();
    }
  }

  void _showLocal() {
    final db = _db, acc = _acc;
    if (db == null || acc == null) return;
    _releaseSnoozes();
    final folders = db.folders(acc.id);
    final current = folders.where((f) => f.path == _folder?.path).firstOrNull ?? folders.where((f) => f.flags == 'inbox').firstOrNull ?? folders.firstOrNull;
    final ids = [for (final a in _accounts ?? const <MailAccount>[]) if (a.inUnified) a.id];
    setState(() {
      _folders = folders;
      _folder = current;
      if (_unified) {
        final scopes = [
          for (final id in ids)
            for (final f in db.folders(id).where((f) => f.flags == 'inbox')) (id, f.path),
        ];
        _headers = db.withPinsFirst(_sorted(db.unifiedInbox(ids, limit: _limit, filter: _filter)), scopes, keep: _pinOk).where((h) => !_pending.contains(_key(h))).toList();
        _total = db.unifiedCount(ids, filter: _filter);
        return;
      }
      _headers = current == null ? const [] : db.withPinsFirst(_sorted(db.headers(acc.id, current.path, limit: _limit, filter: _filter)), [(acc.id, current.path)], keep: _pinOk).where((h) => !_pending.contains(_key(h))).toList();
      _total = current == null ? 0 : db.count(acc.id, current.path, filter: _filter);
    });
  }

  Future<void> _refresh({bool folders = false}) async {
    final db = _db, acc = _acc;
    if (db == null || acc == null || _busy) return;
    setState(() {
      _busy = true;
      _error = null;
      _offline = false;
    });
    final sync = MailSync(acc, db)..onProgress = (t) {
        if (mounted) setState(() => _progress = t);
      };
    try {
      if (_unified) {
        for (final a in (_accounts ?? const <MailAccount>[]).where((a) => a.inUnified)) {
          final s = MailSync(a, db)..onProgress = (t) {
              if (mounted) setState(() => _progress = t.isEmpty ? '' : '${a.label}: $t');
            };
          try {
            if (folders || db.folders(a.id).isEmpty) await s.syncFolders();
            final inbox = db.folders(a.id).where((f) => f.flags == 'inbox').firstOrNull;
            if (inbox != null) {
              await s.syncHeaders(inbox.path);
              await s.prefetch(inbox.path, stows.mailPrefetch.value);
            }
          } catch (e) {
            if (mounted) {
              setState(() {
                if (NetErrors.isOffline(e)) {
                  _offline = true;
                } else {
                  _error = '${a.label}: $e';
                }
              });
            }
          }
        }
        _showLocal();
        MailSync.updateBadge(db, _accounts ?? const []);
        return;
      }
      if (folders || _folders.isEmpty) {
        await sync.syncFolders();
        _showLocal();
      }
      final f = _folder;
      if (f != null) {
        await sync.syncHeaders(f.path);
        _showLocal();
        await sync.prefetch(f.path, stows.mailPrefetch.value);
      }
      MailSync.updateBadge(db, _accounts ?? const []);
    } catch (e) {
      if (mounted) {
        setState(() {
          if (NetErrors.isOffline(e)) {
            _offline = true;
          } else {
            _error = 'Abgleich fehlgeschlagen: $e';
          }
        });
      }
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
    if (_unified && (_accounts?.length ?? 0) > 1) {
      // Im Sammeleingang erst das Konto wählen, dann dessen Ordner.
      final accs = _accounts!;
      final choice = await showModalBottomSheet<MailAccount?>(useRootNavigator: false, 
        context: context,
        builder: (ctx) => SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(leading: const Icon(Icons.all_inbox), title: const Text('Alle Posteingänge (Sammeleingang)'), onTap: () => Navigator.pop(ctx)),
              const Divider(height: 1),
              for (final a in accs) ListTile(leading: const Icon(Icons.folder_outlined), title: Text('Ordner von ${a.label}'), onTap: () => Navigator.pop(ctx, a)),
            ],
          ),
        ),
      );
      if (choice == null || !mounted) return;
      setState(() {
        _acc = choice;
        _unified = false;
        _folder = null;
      });
      _showLocal();
    }
    final picked = await pickMailFolder(context, _folders, selected: _unified ? null : _folder?.path);
    if (picked == null) return;
    setState(() {
      _unified = false;
      _folder = picked;
      _limit = 200;
    });
    _showLocal();
    await _refresh();
  }

  /// „Konto bearbeiten“: bei mehreren Konten erst das Konto wählen (auch im Sammeleingang).
  Future<void> _editChosen(MailAccount? current) async {
    final all = _accounts ?? const <MailAccount>[];
    var target = current;
    if (all.length > 1) {
      target = await showDialog<MailAccount>(useRootNavigator: false, 
        context: context,
        builder: (ctx) => SimpleDialog(
          title: const Text('Welches Konto bearbeiten?'),
          children: [
            for (final a in all)
              SimpleDialogOption(
                key: Key('mail-edit-pick-${a.id}'),
                onPressed: () => Navigator.pop(ctx, a),
                child: ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(a.id == current?.id ? Icons.mail : Icons.mail_outline),
                  title: Text(a.label),
                  subtitle: a.name.isEmpty ? null : Text(a.email),
                ),
              ),
          ],
        ),
      );
    }
    if (target == null || !mounted) return;
    await _editAccount(target);
  }

  Future<void> _editAccount([MailAccount? a]) async {
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => MailAccountPage(account: a, folders: a == null ? const [] : (_db?.folders(a.id) ?? const []))),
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
    final acc = _accOf(h), db = _db;
    if (acc == null || db == null) return false;
    final folders = acc.id == _acc?.id ? _folders : db.folders(acc.id);
    final plan = await planMailAction(context, action, h, acc, folders, top: db.topMoveTargets(acc.id));
    if (plan == null || !mounted) return false;
    await _runPlanned(plan);
    return true;
  }

  /// Führt eine Aktion nach Ablauf von „Rückgängig“ aus (Wischen und geöffnete Mail).
  Future<void> _runPlanned(PlannedMailAction plan) async {
    final h = plan.header;
    final acc = _accOf(h), db = _db;
    if (acc == null || db == null || !mounted) return;
    setState(() {
      _pending.add(_key(h));
      _headers = _headers.where((x) => _key(x) != _key(h)).toList();
    });
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    final reason = await messenger
        .showSnackBar(SnackBar(persist: false, 
          content: Text(plan.doneText),
          duration: const Duration(seconds: 5),
          action: SnackBarAction(label: 'Rückgängig', onPressed: () {}),
        ))
        .closed;
    if (reason == SnackBarClosedReason.action) {
      _pending.remove(_key(h));
      if (mounted) _showLocal();
      return;
    }
    try {
      await plan.run(MailSync(acc, db));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('Aktion fehlgeschlagen: $e')));
    } finally {
      _pending.remove(_key(h));
      if (mounted) _showLocal();
    }
  }

  /// Zeitraum dieses Ordners genau festlegen (Monate; 0 = alle). Geladen werden nur Kopfzeilen,
  /// damit die lokale Suche (Absender, Empfänger, Betreff) den ganzen Zeitraum abdeckt.
  Future<void> _setRange() async {
    final acc = _acc, db = _db, f = _folder;
    if (acc == null || db == null || f == null || _busy) return;
    final current = db.folderMonths(acc.id, f.path) ?? acc.months;
    final ctrl = TextEditingController(text: current <= 0 ? '' : '$current');
    final months = await showDialog<int>(useRootNavigator: false, 
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Zeitraum für „${f.name}“'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(contextMenuBuilder: federContextMenu, 
              key: const Key('mail-range-months'),
              controller: ctrl,
              keyboardType: TextInputType.number,
              autofocus: true,
              decoration: const InputDecoration(labelText: 'Letzte … Monate laden (leer = alle)'),
            ),
            const SizedBox(height: 8),
            Text(
              'Geladen werden Kopfzeilen (Absender, Empfänger, Betreff), den Mailtext erst beim Öffnen. '
              'Ein kleinerer Wert entfernt ältere Mails nur hier auf dem Gerät, auf dem Server bleiben sie. '
              'Bei sehr vielen Mails kann das erste Laden dauern.',
              style: Theme.of(ctx).textTheme.bodySmall,
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Abbrechen')),
          FilledButton(
            key: const Key('mail-range-save'),
            onPressed: () {
              final t = ctrl.text.trim();
              Navigator.pop(ctx, t.isEmpty ? 0 : (int.tryParse(t) ?? current).clamp(1, 1200));
            },
            child: const Text('Laden'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (months == null || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await (MailSync(acc, db)..onProgress = (t) {
            if (mounted) setState(() => _progress = t);
          })
          .setMonths(f.path, months);
      _showLocal();
    } catch (e) {
      if (mounted) {
        setState(() {
          if (NetErrors.isOffline(e)) {
            _offline = true;
          } else {
            _error = 'Laden fehlgeschlagen: $e';
          }
        });
      }
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _progress = '';
        });
      }
    }
  }

  Future<void> _loadOlder() async {
    final acc = _acc, db = _db, f = _folder;
    if (acc == null || db == null || f == null || _busy) return;
    final add = await showModalBottomSheet<int>(useRootNavigator: false, 
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Padding(padding: EdgeInsets.all(12), child: Text('Ältere Mails laden')),
            for (final m in const [1, 3, 6, 12]) ListTile(title: Text('+ $m ${m == 1 ? 'Monat' : 'Monate'}'), onTap: () => Navigator.pop(ctx, m)),
            ListTile(title: const Text('Alle'), subtitle: const Text('Bei großen Ordnern dauert das länger.'), onTap: () => Navigator.pop(ctx, 0)),
            ListTile(key: const Key('mail-range-exact'), title: const Text('Genau festlegen …'), onTap: () => Navigator.pop(ctx, -1)),
          ],
        ),
      ),
    );
    if (add == -1) {
      await _setRange();
      return;
    }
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
      if (mounted) {
        setState(() {
          if (NetErrors.isOffline(e)) {
            _offline = true;
          } else {
            _error = 'Nachladen fehlgeschlagen: $e';
          }
        });
      }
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
    final ok = await showDialog<bool>(useRootNavigator: false, 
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

  Future<void> _sortAccounts() async {
    final list = [...?_accounts];
    final ok = await showDialog<bool>(useRootNavigator: false, 
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setState) => AlertDialog(
          title: const Text('Postfächer sortieren'),
          content: SizedBox(
            width: 360,
            height: 60.0 * list.length + 20,
            child: ReorderableListView(
              buildDefaultDragHandles: true,
              onReorder: (a, b) => setState(() {
                if (b > a) b--;
                list.insert(b, list.removeAt(a));
              }),
              children: [for (final a in list) ListTile(key: ValueKey(a.id), leading: const Icon(Icons.drag_handle), title: Text(a.label))],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Abbrechen')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Speichern')),
          ],
        ),
      ),
    );
    if (ok != true) return;
    await MailAccounts.save(list);
    await _load();
  }

  void _openSearch() {
    final acc = _acc, db = _db;
    if (acc == null || db == null) return;
    Navigator.of(context)
        .push(MaterialPageRoute<void>(
          builder: (_) => MailSearchPage(account: acc, db: db, folders: _folders, folder: _unified ? null : _folder, allAccounts: _unified ? (_accounts ?? const []) : const []),
        ))
        .then((_) => _showLocal());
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
    return LayoutBuilder(
      builder: (context, c) {
        final pinPref = stows.mailPanelPin.value;
        final wide = pinPref == 1 || (pinPref == -1 && c.maxWidth >= _wideWidth);
        final stage = stows.mailPanelStage.value.clamp(0, 2);
        final panelWidth = switch (stage) { 0 => 64.0, 1 => 190.0, _ => 280.0 };
        final main = Stack(
          children: [
            Positioned.fill(child: _body(accounts, wide: wide)),
            if (!_selecting && _db != null)
              Positioned(
                right: 16,
                bottom: 16,
                child: FloatingActionButton.extended(
                  key: const Key('mail-compose'),
                  onPressed: () => _compose(),
                  icon: const Icon(Icons.edit_outlined),
                  label: const Text('Schreiben'),
                ),
              ),
          ],
        );
        final db = _db;
        if (db == null) return main;
        Widget panel() => MailFolderPanel(
          accounts: accounts,
          db: db,
          currentAcc: _acc?.id,
          currentPath: _folder?.path,
          unified: _unified,
          onUnified: _openUnified,
          onFolder: _openFolder,
          onDrop: (a, f, mails) => _bulk(MailAction.move, items: mails, target: f),
          stage: stage,
          pinned: wide,
          onStage: (v) => setState(() => stows.mailPanelStage.value = v),
          onPin: () => setState(() => stows.mailPanelPin.value = wide ? 0 : 1),
        );
        if (wide) {
          return Row(
            children: [
              SizedBox(width: panelWidth, child: panel()),
              const VerticalDivider(width: 1),
              Expanded(child: main),
            ],
          );
        }
        return Stack(
          children: [
            Positioned.fill(child: main),
            if (_panelOpen) ...[
              Positioned.fill(
                child: GestureDetector(onTap: () => setState(() => _panelOpen = false), child: const ColoredBox(color: Colors.black38)),
              ),
              Positioned(left: 0, top: 0, bottom: 0, width: panelWidth < 200 && stage != 0 ? 240 : panelWidth, child: Material(elevation: 8, child: panel())),
            ],
          ],
        );
      },
    );
  }

  void _openUnified() {
    setState(() {
      _unified = true;
      _limit = 200;
      _panelOpen = false;
      _selected.clear();
    });
    _showLocal();
    _refresh();
  }

  void _openFolder(MailAccount a, MailFolder f) {
    final db = _db;
    if (db == null) return;
    setState(() {
      _acc = a;
      _unified = false;
      _folder = f;
      _limit = 200;
      _panelOpen = false;
      _selected.clear();
    });
    _showLocal();
    _refresh(folders: db.folders(a.id).isEmpty);
  }

  Future<void> _compose([ComposeDraft? draft]) async {
    final db = _db, acc = _acc;
    final accounts = _accounts;
    if (db == null || acc == null || accounts == null) return;
    await openMailCompose(context, accounts: accounts, db: db, draft: draft ?? ComposeDraft(accountId: _unified ? accounts.first.id : acc.id));
    _showLocal();
  }

  Future<void> _openDrafts() async {
    final db = _db;
    if (db == null) return;
    final list = db.drafts();
    final picked = await showModalBottomSheet<ComposeDraft>(useRootNavigator: false, 
      context: context,
      builder: (ctx) => SafeArea(
        child: list.isEmpty
            ? const Padding(padding: EdgeInsets.all(24), child: Text('Keine Entwürfe gespeichert.'))
            : ListView(
                shrinkWrap: true,
                children: [
                  for (final d in list)
                    ListTile(
                      leading: const Icon(Icons.drafts_outlined),
                      title: Text(d.subject.isEmpty ? '(kein Betreff)' : d.subject),
                      subtitle: Text(d.to.isEmpty ? '(kein Empfänger)' : d.to, maxLines: 1, overflow: TextOverflow.ellipsis),
                      trailing: IconButton(
                        tooltip: 'Entwurf löschen',
                        icon: const Icon(Icons.delete_outline),
                        onPressed: () {
                          db.deleteDraft(d.id);
                          Navigator.pop(ctx);
                        },
                      ),
                      onTap: () => Navigator.pop(ctx, d),
                    ),
                ],
              ),
      ),
    );
    if (picked != null) await _compose(picked);
  }

  Future<void> _openScheduled() async {
    final db = _db;
    if (db == null) return;
    String two(int n) => n.toString().padLeft(2, '0');
    await showModalBottomSheet<void>(useRootNavigator: false, 
      context: context,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) {
          final list = db.scheduled();
          return SafeArea(
            child: list.isEmpty
                ? const Padding(padding: EdgeInsets.all(24), child: Text('Keine geplanten Mails.'))
                : ListView(
                    shrinkWrap: true,
                    children: [
                      for (final e in list)
                        ListTile(
                          leading: const Icon(Icons.schedule_send_outlined),
                          title: Text(e.draft.subject.isEmpty ? '(kein Betreff)' : e.draft.subject, maxLines: 1, overflow: TextOverflow.ellipsis),
                          subtitle: Text('${two(e.at.day)}.${two(e.at.month)}.${e.at.year} ${two(e.at.hour)}:${two(e.at.minute)} · an ${e.draft.to}${e.error == null ? '' : '\nFehler: ${e.error}'}', maxLines: 3, overflow: TextOverflow.ellipsis),
                          trailing: PopupMenuButton<String>(
                            onSelected: (v) async {
                              if (v == 'cancel') {
                                db.unschedule(e.id);
                              } else if (v == 'draft') {
                                db.unschedule(e.id);
                                db.saveDraft(e.draft);
                              } else if (v == 'now') {
                                db.schedule(e.draft, DateTime.now());
                                final accs = _accounts ?? const <MailAccount>[];
                                try {
                                  await db.sendDue(accs);
                                } catch (_) {}
                              }
                              setSheet(() {});
                            },
                            itemBuilder: (_) => const [
                              PopupMenuItem(value: 'now', child: Text('Jetzt senden')),
                              PopupMenuItem(value: 'draft', child: Text('Zurück in die Entwürfe')),
                              PopupMenuItem(value: 'cancel', child: Text('Verwerfen')),
                            ],
                          ),
                        ),
                    ],
                  ),
          );
        },
      ),
    );
  }

  Future<void> _editSignature() async {
    final db = _db, acc = _acc;
    if (db == null || acc == null) return;
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => MailSignaturePage(account: acc, db: db)));
  }

  Widget _body(List<MailAccount> accounts, {bool wide = false}) {

    final acc = _acc;
    return Column(
      children: [
        if (_selecting) _selectionBar() else Padding(
          padding: const EdgeInsets.fromLTRB(8, 0, 4, 0),
          child: Row(
            children: [
              if (!wide)
                IconButton(key: const Key('mail-panel'), tooltip: 'Ordner und Favoriten', icon: const Icon(Icons.account_tree_outlined), onPressed: () => setState(() => _panelOpen = true)),
              if (accounts.length > 1)
                DropdownButton<String>(
                  key: const Key('mail-account-pick'),
                  value: _unified ? '*' : acc?.id,
                  underline: const SizedBox.shrink(),
                  items: [
                    const DropdownMenuItem(value: '*', child: Text('Alle Posteingänge')),
                    for (final a in accounts) DropdownMenuItem(value: a.id, child: Text(a.label)),
                  ],
                  onChanged: (id) {
                    _limit = 200;
                    if (id == '*') {
                      _unified = true;
                    } else {
                      _unified = false;
                      _acc = accounts.firstWhere((a) => a.id == id);
                      _folder = null;
                      _folders = const [];
                    }
                    _showLocal();
                    _refresh(folders: !_unified);
                  },
                ),
              Expanded(
                child: TextButton.icon(
                  key: const Key('mail-folder'),
                  onPressed: _folders.isEmpty ? null : _pickFolder,
                  icon: Icon(mailFolderIcon(_unified ? 'inbox' : (_folder?.flags ?? ''))),
                  label: Align(
                    alignment: Alignment.centerLeft,
                    child: Text(_unified ? 'Posteingänge' : (_folder?.path ?? 'Ordner'), overflow: TextOverflow.ellipsis),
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
                      _editChosen(acc);
                    case 'order':
                      _chooseSort();
                    case 'drafts':
                      _openDrafts();
                    case 'scheduled':
                      _openScheduled();
                    case 'signature':
                      _editSignature();
                    case 'snoozed':
                      final d = _db;
                      if (d != null) showSnoozedList(context, d).then((c) {
                        if (c) _showLocal();
                      });
                    case 'rules':
                      final d = _db;
                      if (d != null) {
                        Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => MailRulesPage(db: d, accounts: accounts))).then((_) => _refresh());
                      }
                    case 'window':
                      MailPip.open();
                    case 'swipe':
                      showSwipeSettings(context);
                    case 'fetch':
                      showMailFetchSettings(context);
                    case 'counts':
                      unawaited(showMailCounts(context).then((_) async {
                        await _refresh();
                        final d = _db;
                        if (d != null) MailSync.updateBadge(d, await MailAccounts.load());
                      }));
                    case 'sort':
                      _sortAccounts();
                    case 'storage':
                      showMailCacheSettings(context);
                    case 'folders':
                      final a = _acc, d = _db;
                      if (a != null && d != null) {
                        Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => MailFoldersPage(account: a, db: d))).then((_) => _showLocal());
                      }
                    case 'range':
                      _setRange();
                    case 'empty':
                      _emptyTrash();
                    case 'allread':
                      unawaited(_markAllRead());
                    case 'check':
                      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const ServerCheckPage()));
                  }
                },
                itemBuilder: (_) => [
                  if (_unified || _folder != null) const PopupMenuItem(value: 'allread', child: Text('Alle E-Mails als gelesen markieren')),
                  if (!_unified && _folder?.flags == 'trash') const PopupMenuItem(value: 'empty', child: Text('Papierkorb leeren')),
                  if (!_unified && _folder != null) const PopupMenuItem(value: 'range', child: Text('Zeitraum dieses Ordners (Monate laden)')),
                  if (!_unified) const PopupMenuItem(value: 'folders', child: Text('Ordner verwalten')),
                  const PopupMenuItem(value: 'window', child: Text('Als schwebendes Fenster öffnen')),
                  const PopupMenuItem(value: 'order', child: Text('Sortieren')),
                  const PopupMenuItem(value: 'drafts', child: Text('Entwürfe')),
                  const PopupMenuItem(value: 'scheduled', child: Text('Geplante Mails')),
                  if (!_unified) const PopupMenuItem(value: 'signature', child: Text('Signatur')),
                  const PopupMenuItem(value: 'snoozed', child: Text('Zurückgestellte Mails')),
                  const PopupMenuItem(value: 'rules', child: Text('Sortierregeln')),
                  const PopupMenuItem(value: 'swipe', child: Text('Wischgesten')),
                  const PopupMenuItem(value: 'fetch', child: Text('Abruf und Meldungen')),
                  const PopupMenuItem(value: 'storage', child: Text('Zwischenspeicher')),
                  if (accounts.length > 1) const PopupMenuItem(value: 'sort', child: Text('Postfächer sortieren')),
                  const PopupMenuItem(value: 'counts', child: Text('Zähler und Meldungen')),
                  const PopupMenuItem(value: 'edit', child: Text('Konto bearbeiten')),
                  const PopupMenuItem(value: 'new', child: Text('Konto hinzufügen')),
                  const PopupMenuItem(value: 'check', child: Text('Server prüfen')),
                ],
              ),
            ],
          ),
        ),
        SizedBox(
          height: 40,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            children: [
              for (final f in MailFilter.values)
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: ChoiceChip(
                    key: Key('mail-filter-${f.name}'),
                    label: Text(f.label),
                    selected: _filter == f,
                    visualDensity: VisualDensity.compact,
                    onSelected: (_) {
                      _filter = f;
                      _limit = 200;
                      _showLocal();
                    },
                  ),
                ),
            ],
          ),
        ),
        if (_busy) LinearProgressIndicator(minHeight: 2),
        OfflineBanner(prefix: 'mail.', onChanged: _showLocal),
        if (_progress.isNotEmpty)
          Padding(padding: const EdgeInsets.symmetric(vertical: 4), child: Text(_progress, style: Theme.of(context).textTheme.bodySmall)),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.all(8),
            child: Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
          ),
        if (_offline && _error == null)
          Padding(
            key: const Key('mail-offline-note'),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            child: Row(
              children: [
                Icon(Icons.cloud_off_outlined, size: 16, color: Theme.of(context).colorScheme.onSurfaceVariant),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'Gerade kein Netz zum Mailserver. Die gespeicherten Mails bleiben lesbar. Zum Wiederholen nach unten ziehen.',
                    style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant),
                  ),
                ),
              ],
            ),
          ),
        Expanded(
          child: RefreshIndicator(
            onRefresh: () => _refresh(),
            child: _headers.isEmpty
                ? ListView(children: [
                    ..._draftTiles(),
                    Padding(
                      padding: const EdgeInsets.all(32),
                      child: Text(_busy ? 'Wird geladen …' : (_filter == MailFilter.all ? 'Keine Mails in diesem Zeitraum.' : 'Keine Mails für den Filter „${_filter.label}“.'), textAlign: TextAlign.center),
                    ),
                    if (!_busy && _folder != null && !_unified) _footer(),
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
                      itemCount: _draftTiles().length + _headers.length + 1,
                      separatorBuilder: (_, _) => const Divider(height: 1),
                      itemBuilder: (_, i) {
                        final dt = _draftTiles();
                        if (i < dt.length) return dt[i];
                        final k = i - dt.length;
                        return k < _headers.length ? _swipeable(_headers[k]) : _footer();
                      },
                    ),
                  ),
          ),
        ),
      ],
    );
  }

  /// Im Ordner „Entwürfe“ stehen die lokal gespeicherten Entwürfe ganz oben (Tippen öffnet sie zum Weiterschreiben).
  List<Widget> _draftTiles() {
    final db = _db, f = _folder;
    if (db == null || f == null || _unified || f.flags != 'drafts') return const [];
    final acc = _acc;
    return [
      for (final d in db.drafts().where((d) => acc == null || d.accountId == acc.id || d.accountId.isEmpty))
        ListTile(
          key: Key('local-draft-${d.id}'),
          leading: const Icon(Icons.edit_note_outlined),
          title: Text(d.subject.isEmpty ? '(kein Betreff)' : d.subject, maxLines: 1, overflow: TextOverflow.ellipsis),
          subtitle: Text('Entwurf · ${d.to.isEmpty ? '(kein Empfänger)' : d.to}', maxLines: 1, overflow: TextOverflow.ellipsis),
          trailing: IconButton(
            tooltip: 'Entwurf löschen',
            icon: const Icon(Icons.delete_outline),
            onPressed: () {
              db.deleteDraft(d.id);
              _showLocal();
            },
          ),
          onTap: () => _compose(d),
        ),
    ];
  }

  List<MailHeader> _sorted(List<MailHeader> l) => sortMailHeaders(l, MailSortKey.parse(stows.mailSort.value), ascending: stows.mailSortAsc.value);

  Future<void> _chooseSort() async {
    var key = MailSortKey.parse(stows.mailSort.value);
    var asc = stows.mailSortAsc.value;
    final ok = await showDialog<bool>(useRootNavigator: false, 
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => AlertDialog(
          key: const Key('mail-sort-dialog'),
          title: const Text('Mails sortieren'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SegmentedButton<MailSortKey>(
                showSelectedIcon: false,
                segments: [for (final k in MailSortKey.values) ButtonSegment(value: k, label: Text(k.label))],
                selected: {key},
                onSelectionChanged: (v) => set(() => key = v.first),
              ),
              const SizedBox(height: 12),
              SegmentedButton<bool>(
                showSelectedIcon: false,
                segments: [
                  ButtonSegment(value: false, label: Text(key == MailSortKey.date ? 'Neueste zuerst' : 'Z bis A')),
                  ButtonSegment(value: true, label: Text(key == MailSortKey.date ? 'Älteste zuerst' : 'A bis Z')),
                ],
                selected: {asc},
                onSelectionChanged: (v) => set(() => asc = v.first),
              ),
              const SizedBox(height: 12),
              const Text('Sortiert die geladenen Mails. Mit „Mehr laden“ kommen weitere dazu. Angeheftete Mails bleiben oben.', style: TextStyle(fontSize: 12)),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Abbrechen')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Übernehmen')),
          ],
        ),
      ),
    );
    if (ok != true) return;
    stows.mailSort.value = key.name;
    stows.mailSortAsc.value = asc;
    await _load();
  }

  bool _inJunk(MailHeader h) => _db?.folders(h.acc).any((f) => f.path == h.path && f.flags == 'junk') ?? false;

  Widget _selectionBar() {
    final n = _selected.length;
    final allFlagged = _selected.values.every((h) => h.flagged);
    final allSeen = _selected.values.every((h) => h.seen);
    final inJunk = _selected.values.every(_inJunk);
    // Reihenfolge wie angezeigt; prio: kleiner = wichtiger (bleibt bei wenig Platz sichtbar).
    final acts = <({String tip, IconData icon, VoidCallback tap, Key? key, int prio})>[
      (tip: 'Alle auswählen', icon: Icons.select_all, key: null, prio: 6, tap: () => setState(() {
        for (final h in _headers) {
          _selected[_key(h)] = h;
        }
      })),
      (tip: allSeen ? 'Als ungelesen' : 'Als gelesen', icon: allSeen ? Icons.mark_email_unread_outlined : Icons.drafts_outlined, key: null, prio: 4, tap: () => _bulkFlags(seen: !allSeen)),
      (tip: allFlagged ? 'Markierung entfernen' : 'Markieren', icon: allFlagged ? Icons.outlined_flag : Icons.flag, key: null, prio: 5, tap: () => _bulkFlags(flagged: !allFlagged)),
      (tip: 'Oben anheften / lösen', icon: Icons.push_pin_outlined, key: const Key('mail-select-pin'), prio: 7, tap: _bulkPin),
      (tip: 'Erinnern', icon: Icons.snooze, key: const Key('mail-select-snooze'), prio: 8, tap: _bulkSnooze),
      (tip: inJunk ? 'Kein Spam (in den Posteingang)' : 'Als Spam markieren', icon: inJunk ? Icons.mark_email_read_outlined : Icons.report_gmailerrorred, key: const Key('mail-select-spam'), prio: 3, tap: _spam),
      (tip: 'Verschieben', icon: Icons.drive_file_move_outline, key: const Key('mail-select-move'), prio: 1, tap: () => _bulk(MailAction.move)),
      (tip: 'Löschen (Papierkorb)', icon: Icons.delete_outline, key: const Key('mail-select-trash'), prio: 2, tap: () => _bulk(MailAction.trash)),
    ];
    return Container(
      color: Theme.of(context).colorScheme.secondaryContainer,
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: LayoutBuilder(
        builder: (context, box) {
          // Schmale Fenster (Seitenleiste, Telefon): Zahl statt Text, nur so viele Symbole, wie passen; Rest im Menü.
          final narrow = box.maxWidth < 600;
          final countW = narrow ? 36.0 : 130.0;
          final fit = ((box.maxWidth - 96 - countW) / 48).floor().clamp(0, acts.length);
          final byPrio = [...acts]..sort((a, b) => a.prio.compareTo(b.prio));
          final shown = byPrio.take(fit).toSet();
          final hidden = [for (final a in acts) if (!shown.contains(a)) a];
          return Row(
            children: [
              IconButton(key: const Key('mail-select-cancel'), tooltip: 'Auswahl beenden', icon: const Icon(Icons.close), onPressed: () => setState(_selected.clear)),
              Expanded(child: Text(narrow ? '$n' : '$n ausgewählt', key: const Key('mail-select-count'), maxLines: 1, overflow: TextOverflow.ellipsis)),
              for (final a in acts)
                if (shown.contains(a)) IconButton(key: a.key, tooltip: a.tip, icon: Icon(a.icon), onPressed: a.tap),
              PopupMenuButton<int>(
                key: const Key('mail-select-more'),
                onSelected: (v) {
                  if (v == 1000) {
                    _bulk(MailAction.archive);
                  } else if (v == 1001) {
                    _bulk(MailAction.delete);
                  } else {
                    hidden[v].tap();
                  }
                },
                itemBuilder: (_) => [
                  for (var i = 0; i < hidden.length; i++) PopupMenuItem(value: i, child: Row(children: [Icon(hidden[i].icon, size: 20), const SizedBox(width: 12), Flexible(child: Text(hidden[i].tip))])),
                  const PopupMenuItem(value: 1000, child: Text('Archivieren')),
                  const PopupMenuItem(value: 1001, child: Text('Endgültig löschen')),
                ],
              ),
            ],
          );
        },
      ),
    );
  }

  /// Spam markieren (verschiebt in den Spam-Ordner, auf Wunsch mit Absenderregel) bzw. „Kein Spam“ (zurück in den
  /// Posteingang, Spam-Regeln dieser Absender fallen weg).
  Future<void> _spam({List<MailHeader>? items}) async {
    final db = _db;
    if (db == null) return;
    final list = items ?? _selected.values.toList();
    if (list.isEmpty) return;
    void hint(String t) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t)));
    final accIds = list.map((h) => h.acc).toSet();
    if (accIds.length > 1) {
      hint('Spam markieren geht nur innerhalb eines Postfachs.');
      return;
    }
    final acc = accIds.first;
    final folders = db.folders(acc);
    final junk = folders.where((f) => f.flags == 'junk').firstOrNull;
    final inbox = folders.where((f) => f.flags == 'inbox').firstOrNull;
    if (junk == null) {
      hint('Kein Spam-Ordner gefunden. Prüfe die Ordnerzuordnung des Kontos (⋮ → Konto bearbeiten).');
      return;
    }
    final addrs = {for (final h in list) h.fromAddr.trim().toLowerCase()}..remove('');
    if (list.every(_inJunk)) {
      if (inbox == null) {
        hint('Kein Posteingang gefunden.');
        return;
      }
      MailRules.removeSpamRules(db, acc, addrs, junk.path);
      await _bulk(MailAction.move, items: list, target: inbox);
      return;
    }
    final todo = list.where((h) => !_inJunk(h)).toList();
    final withRule = await askSpamRule(context, addrs);
    if (withRule == null || !mounted) return;
    if (withRule) MailRules.addSpamRules(db, acc, addrs, junk.path);
    await _bulk(MailAction.move, items: todo, target: junk);
  }

  /// Gruppiert nach Konto und Ordner.
  Map<(String, String), List<MailHeader>> _groups(Iterable<MailHeader> list) {
    final m = <(String, String), List<MailHeader>>{};
    for (final h in list) {
      (m[(h.acc, h.path)] ??= []).add(h);
    }
    return m;
  }

  /// Der offene Ordner, im Sammeleingang alle Posteingänge darin.
  Future<void> _markAllRead() async {
    final db = _db;
    if (db == null) return;
    final accounts = _accounts ?? const <MailAccount>[];
    final targets = <(MailAccount, String)>[
      if (_unified)
        for (final a in accounts.where((a) => a.inUnified))
          for (final f in db.folders(a.id).where((f) => f.flags == 'inbox')) (a, f.path)
      else if (_acc != null && _folder != null)
        (_acc!, _folder!.path),
    ];
    if (targets.isEmpty) return;
    final ok = await showDialog<bool>(
      useRootNavigator: false,
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('Alle als gelesen markieren?'),
        content: Text(_unified ? 'Alle Mails in allen Posteingängen.' : 'Alle Mails im Ordner „${_folder?.name}“.'),
        actions: [
          TextButton(onPressed: () => Navigator.of(d).pop(false), child: const Text('Abbrechen')),
          FilledButton(key: const Key('mail-allread-ok'), onPressed: () => Navigator.of(d).pop(true), child: const Text('Als gelesen markieren')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _busy = true);
    final failed = <String>[];
    for (final (account, path) in targets) {
      try {
        await MailSync(account, db).markAllRead(path);
      } catch (e) {
        failed.add('${account.label}: $e');
      }
    }
    MailSync.updateBadge(db, accounts);
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (failed.isNotEmpty) _error = 'Fehlgeschlagen: ${failed.join(' · ')}';
    });
    _showLocal();
  }

  Future<void> _bulkFlags({bool? seen, bool? flagged}) async {
    final db = _db;
    if (db == null) return;
    final list = _selected.values.toList();
    setState(() {
      _busy = true;
      _selected.clear();
    });
    try {
      for (final e in _groups(list).entries) {
        final acc = (_accounts ?? const <MailAccount>[]).where((a) => a.id == e.key.$1).firstOrNull;
        if (acc == null) continue;
        await MailSync(acc, db).setFlagsBulk(e.key.$2, [for (final h in e.value) h.uid], seen: seen, flagged: flagged);
      }
      MailSync.updateBadge(db, _accounts ?? const []);
    } catch (e) {
      if (mounted) setState(() => _error = 'Fehlgeschlagen: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
      _showLocal();
    }
  }

  Future<void> _bulk(MailAction action, {List<MailHeader>? items, MailFolder? target}) async {
    final db = _db;
    if (db == null) return;
    final list = items ?? _selected.values.toList();
    final accounts = _accounts ?? const <MailAccount>[];
    final accIds = list.map((h) => h.acc).toSet();
    void hint(String t) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t)));

    // Ziel je Konto bestimmen.
    final targets = <String, MailFolder?>{};
    var forever = action == MailAction.delete;
    switch (action) {
      case MailAction.none:
        return;
      case MailAction.move:
        if (accIds.length > 1) {
          hint('Verschieben geht nur innerhalb eines Postfachs.');
          return;
        }
        final acc = accIds.first;
        final t = target ?? await pickMailFolderAnywhere(context, db, acc, exclude: list.length == list.where((h) => h.path == list.first.path).length ? list.first.path : null, title: 'Verschieben nach', top: db.topMoveTargets(acc));
        if (t == null) return;
        targets[acc] = t;
      case MailAction.archive:
        for (final id in accIds) {
          final a = accounts.where((x) => x.id == id).firstOrNull;
          final fs = db.folders(id);
          final t = fs.where((f) => f.path == a?.archivePath).firstOrNull ?? fs.where((f) => f.flags == 'archive').firstOrNull;
          if (t == null) {
            hint('Kein Archivordner gewählt (⋮ → Konto bearbeiten).');
            return;
          }
          targets[id] = t;
        }
      case MailAction.trash:
        for (final id in accIds) {
          targets[id] = db.folders(id).where((f) => f.flags == 'trash').firstOrNull;
        }
        // Im Papierkorb (oder ohne Papierkorb): endgültig löschen.
        forever = list.any((h) => targets[h.acc] == null || targets[h.acc]!.path == h.path);
      case MailAction.delete:
        break;
    }
    if (forever) {
      final ok = await showDialog<bool>(useRootNavigator: false, 
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text('${list.length} Mails endgültig löschen?'),
          content: const Text('Sie werden auf dem Server gelöscht und landen nicht im Papierkorb.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Abbrechen')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Löschen')),
          ],
        ),
      );
      if (ok != true) return;
    }
    if (!mounted) return;
    final keys = list.map(_key).toSet();
    setState(() {
      _selected.clear();
      _pending.addAll(keys);
      _headers = _headers.where((x) => !keys.contains(_key(x))).toList();
    });
    final text = switch (action) {
      _ when forever => '${list.length} Mails endgültig gelöscht',
      MailAction.move => '${list.length} Mails verschoben nach „${targets.values.first?.path}“',
      MailAction.archive => '${list.length} Mails archiviert',
      _ => '${list.length} Mails in den Papierkorb gelegt',
    };
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    final reason = await messenger
        .showSnackBar(SnackBar(persist: false, content: Text(text), duration: const Duration(seconds: 5), action: SnackBarAction(label: 'Rückgängig', onPressed: () {})))
        .closed;
    if (reason != SnackBarClosedReason.action) {
      try {
        for (final e in _groups(list).entries) {
          final acc = accounts.where((a) => a.id == e.key.$1).firstOrNull;
          if (acc == null) continue;
          final sync = MailSync(acc, db);
          final uids = [for (final h in e.value) h.uid];
          if (forever) {
            await sync.deleteForever(e.key.$2, uids);
          } else if (targets[e.key.$1]!.acc != acc.id) {
            final other = accounts.where((a) => a.id == targets[e.key.$1]!.acc).firstOrNull;
            if (other == null) throw StateError('Das Zielpostfach gibt es nicht mehr.');
            await sync.moveAcross(e.value, MailSync(other, db), targets[e.key.$1]!.path);
          } else {
            await sync.move(e.key.$2, uids, targets[e.key.$1]!.path);
            if (action == MailAction.move) db.noteMoveTarget(acc.id, targets[e.key.$1]!.path);
          }
        }
      } catch (e) {
        messenger.showSnackBar(SnackBar(content: Text('Aktion fehlgeschlagen: $e')));
      }
    }
    _pending.removeAll(keys);
    MailSync.updateBadge(db, accounts);
    if (mounted) _showLocal();
  }

  Widget _footer() {
    if (_headers.length < _total || _unified) return const SizedBox(height: 48);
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
    if (_selecting || (right == MailAction.none && left == MailAction.none)) return _tile(h);
    return Dismissible(
      key: ValueKey(_key(h)),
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
    final picked = _selected.containsKey(_key(h));
    final stripe = MailColors.forId(_accounts ?? const <MailAccount>[], h.acc);
    final tile = MailColors.strip(stripe, ListTile(
      dense: true,
      selected: picked,
      // Ausgewählte Mails lassen sich per langem Drücken und Ziehen verschieben (siehe unten).
      onLongPress: picked ? null : () => _toggleSelect(h),
      leading: _selecting
          ? Icon(picked ? Icons.check_box : Icons.check_box_outline_blank)
          : h.flagged
          ? const Icon(Icons.flag, color: Colors.orange)
          : h.answered
          ? const Icon(Icons.reply, size: 20)
          : Icon(h.seen ? Icons.mail_outline : Icons.mark_email_unread, size: 20),
      title: Row(
        children: [
          Expanded(child: Text(h.fromLabel, maxLines: 1, overflow: TextOverflow.ellipsis, style: bold)),
          if (_db?.isPinned(h) == true) const Padding(padding: EdgeInsets.only(right: 4), child: Icon(Icons.push_pin, size: 16, color: Colors.deepOrange)),
          if (h.hasAttachment == true) const Padding(padding: EdgeInsets.only(right: 4), child: Icon(Icons.attach_file, size: 16)),
          Text(_date(h.date), style: Theme.of(context).textTheme.bodySmall),
        ],
      ),
      subtitle: Text(
        '${_unified ? '${_accOf(h)?.label ?? ''} · ' : ''}${h.subject.isEmpty ? '(kein Betreff)' : h.subject}',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: bold,
      ),
      onTap: () async {
        if (_selecting) {
          _toggleSelect(h);
          return;
        }
        final acc = _accOf(h), db = _db;
        if (acc == null || db == null) return;
        await _openRead(h, acc, db);
      },
    ));
    if (!picked || !_selecting) return tile;
    return LongPressDraggable<List<MailHeader>>(
      data: _selected.values.toList(),
      feedback: Material(
        elevation: 6,
        borderRadius: BorderRadius.circular(8),
        child: Padding(padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10), child: Text(_selected.length == 1 ? '1 Mail' : '${_selected.length} Mails')),
      ),
      onDragStarted: () {
        if (!_wideNow && !_panelOpen) setState(() {
          _panelOpen = true;
          _panelByDrag = true;
        });
      },
      onDragEnd: (_) {
        if (_panelByDrag && mounted) setState(() {
          _panelOpen = false;
          _panelByDrag = false;
        });
      },
      child: tile,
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
