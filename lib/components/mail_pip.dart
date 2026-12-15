import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:saber/data/crypto/feder_session.dart';
import 'package:saber/data/kino/kino_player_service.dart';
import 'package:saber/data/mail/mail_account.dart';
import 'package:saber/data/mail/mail_badge.dart';
import 'package:saber/data/mail/mail_compose.dart';
import 'package:saber/data/mail/mail_db.dart';
import 'package:saber/data/mail/mail_service.dart';
import 'package:saber/data/mail/mail_sync.dart';
import 'package:saber/pages/mail/mail_actions.dart';
import 'package:saber/pages/mail/mail_compose_page.dart';
import 'package:saber/pages/mail/mail_read_page.dart';

/// Posteingang als schwebendes Fenster über allen Seiten der App: lesen, antworten und neue Mails schreiben,
/// während darunter Notizen, Dokumente oder Tabellen offen bleiben. Verschiebbar, in der Größe änderbar,
/// auf eine Blase mit Ungelesen-Zahl verkleinerbar.
abstract class MailPip {
  static OverlayEntry? _entry;

  static bool get isOpen => _entry != null;

  static void toggle() => isOpen ? close() : open();

  /// Öffnet das Fenster. Gibt `false` zurück, wenn gerade keine Oberfläche dafür da ist.
  static bool open() {
    final overlay = kinoNavigatorKey.currentState?.overlay;
    if (overlay == null) return false;
    if (isOpen) return true;
    _entry = OverlayEntry(builder: (_) => const _MailHost());
    overlay.insert(_entry!);
    openNotifier.value = true;
    return true;
  }

  static void close() {
    _entry?.remove();
    _entry?.dispose();
    _entry = null;
    openNotifier.value = false;
  }

  /// Für Anzeigen (Knopf in der Leiste), die den Zustand zeigen.
  static final openNotifier = ValueNotifier<bool>(false);
}

class _MailHost extends StatefulWidget {
  const _MailHost();

  @override
  State<_MailHost> createState() => _MailHostState();
}

class _MailHostState extends State<_MailHost> {
  Offset _pos = const Offset(24, 80);
  Size _size = const Size(380, 520);
  var _mini = false;

  static const _minSize = Size(260, 300);

  @override
  Widget build(BuildContext context) {
    final screen = MediaQuery.sizeOf(context);
    final size = Size(_size.width.clamp(_minSize.width, screen.width), _size.height.clamp(_minSize.height, screen.height));
    final extent = _mini ? const Size(64, 64) : size;
    final pos = Offset(
      _pos.dx.clamp(0, (screen.width - extent.width).clamp(0, double.infinity)).toDouble(),
      _pos.dy.clamp(0, (screen.height - extent.height).clamp(0, double.infinity)).toDouble(),
    );
    final scheme = Theme.of(context).colorScheme;
    return Positioned(
      left: pos.dx,
      top: pos.dy,
      width: extent.width,
      height: extent.height,
      child: _mini
          ? GestureDetector(
              key: const Key('mailpip-bubble'),
              onPanUpdate: (d) => setState(() => _pos = pos + d.delta),
              onTap: () => setState(() => _mini = false),
              child: Material(
                elevation: 8,
                shape: const CircleBorder(),
                color: scheme.primaryContainer,
                child: ValueListenableBuilder<int?>(
                  valueListenable: MailBadge.unread,
                  builder: (_, n, __) => Center(
                    child: Badge(
                      isLabelVisible: (n ?? 0) > 0,
                      label: Text('${n ?? 0}'),
                      child: Icon(Icons.mail_outline, color: scheme.onPrimaryContainer, size: 30),
                    ),
                  ),
                ),
              ),
            )
          : Material(
              key: const Key('mailpip-window'),
              elevation: 12,
              borderRadius: BorderRadius.circular(12),
              clipBehavior: Clip.antiAlias,
              color: scheme.surface,
              child: Stack(
                children: [
                  Column(
                    children: [
                      GestureDetector(
                        key: const Key('mailpip-title'),
                        behavior: HitTestBehavior.opaque,
                        onPanUpdate: (d) => setState(() => _pos = pos + d.delta),
                        child: Container(
                          color: scheme.secondaryContainer,
                          height: 40,
                          padding: const EdgeInsets.only(left: 12),
                          child: Row(
                            children: [
                              Icon(Icons.drag_indicator, size: 18, color: scheme.onSecondaryContainer),
                              const SizedBox(width: 6),
                              Expanded(child: Text('E-Mail', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: scheme.onSecondaryContainer))),
                              IconButton(key: const Key('mailpip-mini'), tooltip: 'Verkleinern', visualDensity: VisualDensity.compact, icon: const Icon(Icons.minimize), onPressed: () => setState(() => _mini = true)),
                              IconButton(key: const Key('mailpip-close'), tooltip: 'Schließen', visualDensity: VisualDensity.compact, icon: const Icon(Icons.close), onPressed: MailPip.close),
                            ],
                          ),
                        ),
                      ),
                      Expanded(
                        child: Navigator(
                          onGenerateRoute: (_) => MaterialPageRoute<void>(builder: (_) => const MailPipList()),
                        ),
                      ),
                    ],
                  ),
                  Positioned(
                    right: 0,
                    bottom: 0,
                    child: GestureDetector(
                      key: const Key('mailpip-resize'),
                      behavior: HitTestBehavior.opaque,
                      onPanUpdate: (d) => setState(() => _size = Size(size.width + d.delta.dx, size.height + d.delta.dy)),
                      child: Container(
                        width: 36,
                        height: 36,
                        alignment: Alignment.bottomRight,
                        padding: const EdgeInsets.all(4),
                        child: Icon(Icons.open_in_full, size: 18, color: scheme.primary),
                      ),
                    ),
                  ),
                ],
              ),
            ),
    );
  }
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
    setState(() => _headers = db.unifiedInbox(_ids, limit: 60));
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
          return ListTile(
            key: Key('mailpip-row-$i'),
            dense: true,
            title: Text(who, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: weight)),
            subtitle: Text(h.subject.isEmpty ? '(ohne Betreff)' : h.subject, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: weight)),
            trailing: Text(_when(h.date), style: TextStyle(fontSize: 12, fontWeight: weight)),
            onTap: () => unawaited(_open(h)),
          );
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
