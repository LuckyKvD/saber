import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:saber/data/crypto/feder_session.dart';
import 'package:saber/components/pip_windows.dart';
import 'package:saber/data/mail/mail_account.dart';
import 'package:saber/data/mail/mail_compose.dart';
import 'package:saber/data/mail/mail_db.dart';
import 'package:saber/data/mail/mail_service.dart';
import 'package:saber/data/mail/mail_sync.dart';
import 'package:saber/pages/mail/mail_actions.dart';
import 'package:saber/pages/mail/mail_compose_page.dart';
import 'package:saber/pages/mail/mail_read_page.dart';

/// Posteingang als schwebendes Fenster (siehe [FederPip]). Bleibt als Kurzform für den Mail-Bereich erhalten.
abstract class MailPip {
  static bool get isOpen => FederPip.isOpen(PipKind.mail);

  static void toggle() => FederPip.toggle(PipKind.mail);

  static bool open() => FederPip.open(PipKind.mail);

  static void close() => FederPip.close(PipKind.mail);

  /// Für Anzeigen, die den Zustand zeigen.
  static ValueNotifier<bool> get openNotifier => FederPip.notifier(PipKind.mail);
}

/// Kompakter Posteingang im Fenster (Sammeleingang aller Postfächer, die im Sammeleingang stehen).
class MailPipList extends StatefulWidget {
  const MailPipList({super.key, this.loadAccounts});

  /// Für Tests: Konten ohne sicheren Speicher liefern.
  final Future<List<MailAccount>> Function()? loadAccounts;

  @override
  State<MailPipList> createState() => _MailPipListState();
}

class _MailPipListState extends State<MailPipList> {
  List<MailAccount>? _accounts;
  MailDb? _db;
  List<MailHeader> _headers = const [];
  String? _error;
  var _busy = false;

  /// Mails, deren Wischaktion läuft (bis „Rückgängig“ abgelaufen ist) – die Zeile ist schon weg.
  final _pending = <String>{};

  static String _key(MailHeader h) => '${h.acc}/${h.path}/${h.uid}';

  @override
  void initState() {
    super.initState();
    MailService.instance.changed.addListener(_reload);
    unawaited(_load());
  }

  @override
  void dispose() {
    MailService.instance.changed.removeListener(_reload);
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final accounts = await (widget.loadAccounts ?? MailAccounts.load)();
      if (!mounted) return;
      if (accounts.isEmpty) {
        setState(() => _accounts = accounts);
        return;
      }
      if (!FederSession.isUnlocked) {
        setState(() {
          _accounts = accounts;
          _error = 'Feder ist nicht entsperrt.';
        });
        return;
      }
      final db = await MailDb.instance();
      if (!mounted) return;
      _accounts = accounts;
      _db = db;
      _reload();
    } catch (e) {
      if (mounted) setState(() => _error = 'Postfach lässt sich nicht öffnen.');
    }
  }

  List<String> get _ids {
    final accounts = _accounts ?? const <MailAccount>[];
    final ids = [for (final a in accounts) if (a.inUnified) a.id];
    return ids.isEmpty && accounts.isNotEmpty ? [accounts.first.id] : ids;
  }

  void _reload() {
    final db = _db;
    if (db == null || !mounted) return;
    setState(() => _headers = [for (final h in db.unifiedInbox(_ids, limit: 60)) if (!_pending.contains(_key(h))) h]);
  }

  Future<void> _refresh() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await MailService.instance.poll();
    } catch (_) {
      // Offline: die gespeicherten Mails bleiben sichtbar.
    } finally {
      if (mounted) {
        setState(() => _busy = false);
        _reload();
      }
    }
  }

  MailAccount? _accOf(MailHeader h) => (_accounts ?? const <MailAccount>[]).where((a) => a.id == h.acc).firstOrNull;

  Future<void> _open(MailHeader h) async {
    final acc = _accOf(h), db = _db;
    if (acc == null || db == null) return;
    final plan = await Navigator.of(context).push<PlannedMailAction>(MaterialPageRoute(builder: (_) => MailReadPage(sync: MailSync(acc, db), header: h)));
    if (!mounted) return;
    if (plan != null) {
      try {
        await plan.run(MailSync(acc, db));
      } catch (e) {
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Aktion fehlgeschlagen: $e')));
      }
    }
    _reload();
    MailSync.updateBadge(db, _accounts ?? const []);
  }

  /// Wischen wie im Posteingang: gleiche Aktionen (Löschen, Verschieben, …) und fünf Sekunden „Rückgängig“.
  Future<void> _swipe(MailHeader h, MailAction action) async {
    final acc = _accOf(h), db = _db;
    if (acc == null || db == null) return;
    final plan = await planMailAction(context, action, h, acc, db.folders(acc.id), top: db.topMoveTargets(acc.id));
    if (plan == null || !mounted) return;
    setState(() {
      _pending.add(_key(h));
      _headers = _headers.where((x) => _key(x) != _key(h)).toList();
    });
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    final reason = await messenger
        .showSnackBar(SnackBar(
          persist: false,
          content: Text(plan.doneText),
          duration: const Duration(seconds: 5),
          action: SnackBarAction(label: 'Rückgängig', onPressed: () {}),
        ))
        .closed;
    if (reason == SnackBarClosedReason.action) {
      _pending.remove(_key(h));
      if (mounted) _reload();
      return;
    }
    try {
      await plan.run(MailSync(acc, db));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('Aktion fehlgeschlagen: $e')));
    } finally {
      _pending.remove(_key(h));
      if (mounted) _reload();
      MailSync.updateBadge(db, _accounts ?? const []);
    }
  }

  Widget _bg(MailAction a, Alignment align) => Container(
    color: a == MailAction.delete || a == MailAction.trash ? Colors.red.shade400 : Theme.of(context).colorScheme.primary,
    alignment: align,
    padding: const EdgeInsets.symmetric(horizontal: 16),
    child: Row(mainAxisSize: MainAxisSize.min, children: [Icon(a.icon, color: Colors.white, size: 20), const SizedBox(width: 6), Text(a.label, style: const TextStyle(color: Colors.white, fontSize: 12))]),
  );

  Widget _swipeable(MailHeader h, Widget tile) {
    final right = MailAction.right, left = MailAction.left;
    if (right == MailAction.none && left == MailAction.none) return tile;
    return Dismissible(
      key: ValueKey(_key(h)),
      direction: right == MailAction.none
          ? DismissDirection.endToStart
          : left == MailAction.none
          ? DismissDirection.startToEnd
          : DismissDirection.horizontal,
      background: _bg(right, Alignment.centerLeft),
      secondaryBackground: _bg(left, Alignment.centerRight),
      // Die Zeile bleibt stehen, bis Ziel/Rückfrage geklärt sind; das Ausblenden übernimmt _swipe.
      confirmDismiss: (dir) async {
        unawaited(_swipe(h, dir == DismissDirection.startToEnd ? right : left));
        return false;
      },
      child: tile,
    );
  }

  Future<void> _compose() async {
    final db = _db, accounts = _accounts;
    if (db == null || accounts == null || accounts.isEmpty) return;
    final first = _ids.isEmpty ? accounts.first.id : _ids.first;
    await openMailCompose(context, accounts: accounts, db: db, draft: ComposeDraft(accountId: first));
    _reload();
  }

  static String _when(DateTime d) {
    final now = DateTime.now();
    String two(int n) => n.toString().padLeft(2, '0');
    if (d.year == now.year && d.month == now.month && d.day == now.day) return '${two(d.hour)}:${two(d.minute)}';
    return '${two(d.day)}.${two(d.month)}.';
  }

  @override
  Widget build(BuildContext context) {
    final accounts = _accounts;
    Widget body;
    if (_error != null) {
      body = Center(child: Padding(padding: const EdgeInsets.all(16), child: Text(_error!, textAlign: TextAlign.center)));
    } else if (accounts == null) {
      body = const Center(child: CircularProgressIndicator());
    } else if (accounts.isEmpty) {
      body = const Center(child: Padding(padding: EdgeInsets.all(16), child: Text('Noch kein Postfach eingerichtet (Organizer → E-Mail).', textAlign: TextAlign.center)));
    } else if (_headers.isEmpty) {
      body = const Center(child: Text('Keine Mails im Posteingang.', key: Key('mailpip-empty')));
    } else {
      body = ListView.builder(
        key: const Key('mailpip-list'),
        itemCount: _headers.length,
        itemBuilder: (_, i) {
          final h = _headers[i];
          final who = h.fromName.trim().isEmpty ? h.fromAddr : h.fromName;
          final weight = h.seen ? FontWeight.normal : FontWeight.bold;
          return _swipeable(h, ListTile(
            key: Key('mailpip-row-$i'),
            dense: true,
            title: Text(who, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: weight)),
            subtitle: Text(h.subject.isEmpty ? '(ohne Betreff)' : h.subject, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: weight)),
            trailing: Text(_when(h.date), style: TextStyle(fontSize: 12, fontWeight: weight)),
            onTap: () => unawaited(_open(h)),
          ));
        },
      );
    }
    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: false,
        toolbarHeight: 44,
        title: const Text('Posteingang', style: TextStyle(fontSize: 16)),
        actions: [
          IconButton(
            key: const Key('mailpip-refresh'),
            tooltip: 'Abrufen',
            visualDensity: VisualDensity.compact,
            icon: _busy ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.refresh),
            onPressed: _db == null ? null : _refresh,
          ),
          IconButton(key: const Key('mailpip-compose'), tooltip: 'Neue Mail', visualDensity: VisualDensity.compact, icon: const Icon(Icons.edit_outlined), onPressed: _db == null ? null : _compose),
        ],
      ),
      body: body,
    );
  }
}
