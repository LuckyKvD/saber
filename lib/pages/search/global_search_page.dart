import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:saber/components/theming/feder_context_menu.dart';
import 'package:saber/data/ablage/ablage_service.dart';
import 'package:saber/data/calendar/cal_model.dart';
import 'package:saber/data/calendar/cal_repo.dart';
import 'package:saber/data/mail/mail_account.dart';
import 'package:saber/data/mail/mail_db.dart';
import 'package:saber/data/mail/mail_sync.dart';
import 'package:saber/data/search/global_search.dart';
import 'package:saber/data/tasks/dav_contacts.dart';
import 'package:saber/data/tasks/nextcloud_dav.dart';
import 'package:saber/pages/ablage_browser_page.dart';
import 'package:saber/pages/mail/mail_read_page.dart';

const globalSearchRouteName = 'feder-global-search';

/// Die Gesamtsuche als eigene Seite (Lupe in der obersten Leiste).
Route<void> globalSearchRoute() => MaterialPageRoute<void>(settings: const RouteSettings(name: globalSearchRouteName), builder: (_) => const GlobalSearchPage());

/// Ablage-Suche für die Gesamtsuche: genaue Runde ohne Tippfehler, zweite Runde nur die unscharfen Treffer.
Future<List<GlobalHit>> ablageHits(String query, {bool fuzzy = false}) async {
  if (!AblageService.unlocked || !AblageService.hasLocation) return const [];
  final store = await AblageService.open();
  final idx = await AblageService.searchIndex(store);
  final hits = await idx.search(query, fuzzy: fuzzy);
  return [
    for (final h in hits)
      if (!fuzzy || h.fuzzy)
        GlobalHit(
          kind: GlobalKind.ablage,
          title: h.name.contains('/') ? h.name.substring(h.name.lastIndexOf('/') + 1) : h.name,
          subtitle: h.name.contains('/') ? h.name.substring(0, h.name.lastIndexOf('/')) : '',
          snippet: h.snippet,
          score: h.score,
          fuzzy: h.fuzzy,
          ref: h.docId,
        ),
  ];
}

class GlobalSearchPage extends StatefulWidget {
  const GlobalSearchPage({super.key, this.search});

  /// Für Tests: eigene Datenquellen statt der lokalen Speicher.
  final GlobalSearch? search;

  @override
  State<GlobalSearchPage> createState() => _GlobalSearchPageState();
}

class _GlobalSearchPageState extends State<GlobalSearchPage> {
  final _c = TextEditingController();
  late final GlobalSearch _search =
      widget.search ??
      GlobalSearch(
        GlobalData(
          tasks: cachedTasks,
          contacts: cachedContacts,
          mails: () async => (await MailDb.instance()).allHeaders(),
          events: CalRepo.instance.searchMatching,
          ablage: ablageHits,
        ),
      );
  Timer? _timer;
  List<GlobalHit> _hits = const [];
  var _busy = false;
  var _ran = '';
  final _expanded = <GlobalKind>{};
  static const _shown = 6;

  @override
  void initState() {
    super.initState();
    // Die Ablage hält ihren Index aktuell, sobald sie geöffnet wird; hier nur anstoßen, falls sie noch nie offen war.
    if (widget.search == null && AblageService.unlocked && AblageService.hasLocation) unawaited(_refreshAblage());
  }

  Future<void> _refreshAblage() async {
    try {
      final store = await AblageService.open();
      final scan = await store.scan(cloudOnlyOk: true);
      await AblageService.updateSearchIndex(store, scan);
    } on Object {
      // Ohne frischen Index bleibt der alte Stand.
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _c.dispose();
    super.dispose();
  }

  void _onChanged(String q) {
    _timer?.cancel();
    if (q.trim().isEmpty) {
      setState(() {
        _hits = const [];
        _ran = '';
      });
      return;
    }
    _timer = Timer(const Duration(milliseconds: 300), () => unawaited(_run(q)));
  }

  Future<void> _run(String q) async {
    setState(() => _busy = true);
    try {
      final hits = await _search.run(q);
      if (mounted && q == _c.text) {
        setState(() {
          _hits = hits;
          _ran = q;
          _expanded.clear();
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  static IconData _icon(GlobalKind k) => switch (k) {
    GlobalKind.ablage => Icons.folder_copy_outlined,
    GlobalKind.termin => Icons.event_outlined,
    GlobalKind.aufgabe => Icons.checklist,
    GlobalKind.kontakt => Icons.person_outline,
    GlobalKind.mail => Icons.mail_outline,
  };

  Future<void> _open(GlobalHit h) async {
    switch (h.kind) {
      case GlobalKind.ablage:
        await Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => AblageBrowserPage(initialQuery: _ran)));
      case GlobalKind.mail:
        await _openMail(h.ref! as MailHeader);
      case GlobalKind.termin:
      case GlobalKind.aufgabe:
      case GlobalKind.kontakt:
        await _details(h);
    }
  }

  Future<void> _openMail(MailHeader h) async {
    try {
      final db = await MailDb.instance();
      final acc = (await MailAccounts.load()).where((a) => a.id == h.acc).firstOrNull;
      if (acc == null) {
        _snack('Das Mailkonto dieser Mail gibt es nicht mehr.');
        return;
      }
      if (!mounted) return;
      await Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => MailReadPage(sync: MailSync(acc, db), header: h)));
    } on Object catch (e) {
      _snack('Mail lässt sich nicht öffnen: $e');
    }
  }

  void _snack(String m) => ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(m)));

  /// Termine, Aufgaben und Kontakte: Einzelheiten zum Lesen (Bearbeiten geht in der jeweiligen Rubrik).
  Future<void> _details(GlobalHit h) async {
    final lines = <String>[];
    final r = h.ref;
    if (r is DavContact) {
      for (final p in r.phones) {
        lines.add('${p.label.isEmpty ? 'Telefon' : p.label}: ${p.number}');
      }
      for (final e in r.emails) {
        lines.add('E-Mail: $e');
      }
      if (r.birthday.isNotEmpty) lines.add('Geburtstag: ${r.birthday}');
      for (final a in r.addresses) {
        final t = a.skip(1).where((x) => x.isNotEmpty).join(', ');
        if (t.isNotEmpty) lines.add('Adresse: $t');
      }
    } else if (r is DavTask) {
      if (h.subtitle.isNotEmpty) lines.add(h.subtitle);
      if ((r.description ?? '').isNotEmpty) lines.add(r.description!);
    } else if (r is CalOccurrence) {
      lines.add(h.subtitle);
      final loc = r.event.location;
      final desc = r.event.description;
      if (loc != null && loc.isNotEmpty) lines.add('Ort: $loc');
      if (desc != null && desc.isNotEmpty) lines.add(desc);
    }
    await showDialog<void>(
      useRootNavigator: false,
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(h.title),
        content: SingleChildScrollView(child: SelectableText(contextMenuBuilder: federContextMenu, lines.isEmpty ? h.subtitle : lines.join('\n'))),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Schließen'))],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final groups = [
      for (final k in GlobalKind.values)
        if (_hits.any((h) => h.kind == k)) (k, [for (final h in _hits) if (h.kind == k) h]),
    ];
    return Scaffold(
      appBar: AppBar(
        title: TextField(
          key: const Key('global-search-field'),
          controller: _c,
          autofocus: true,
          contextMenuBuilder: federContextMenu,
          textInputAction: TextInputAction.search,
          decoration: const InputDecoration(hintText: 'Ablage, Termine, Aufgaben, Kontakte, Mail', border: InputBorder.none),
          onChanged: _onChanged,
          onSubmitted: (q) => unawaited(_run(q)),
        ),
        actions: [
          if (_c.text.isNotEmpty)
            IconButton(
              tooltip: 'Leeren',
              icon: const Icon(Icons.clear),
              onPressed: () {
                _c.clear();
                _onChanged('');
              },
            ),
        ],
      ),
      body: Column(
        children: [
          if (_busy) const LinearProgressIndicator(),
          Expanded(
            child: groups.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        _ran.isEmpty
                            ? 'Suche in Ablage (Namen und Inhalte), Terminen, Aufgaben, Kontakten und Mail-Kopfzeilen. Umlaute (ä = ae) und kleine Tippfehler sind egal.'
                            : 'Keine Treffer.',
                        textAlign: TextAlign.center,
                      ),
                    ),
                  )
                : ListView(
                    children: [
                      for (final g in groups) ..._group(g.$1, g.$2),
                      const SizedBox(height: 24),
                    ],
                  ),
          ),
        ],
      ),
    );
  }

  List<Widget> _group(GlobalKind k, List<GlobalHit> hits) {
    final open = _expanded.contains(k);
    final shown = open ? hits : hits.take(_shown).toList();
    return [
      Padding(
        key: Key('global-group-${k.name}'),
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
        child: Row(
          children: [
            Icon(_icon(k), size: 18, color: Theme.of(context).colorScheme.primary),
            const SizedBox(width: 8),
            Text('${k.label} (${hits.length})', style: Theme.of(context).textTheme.titleSmall),
          ],
        ),
      ),
      for (final h in shown)
        ListTile(
          key: Key('global-hit-${k.name}-${hits.indexOf(h)}'),
          dense: true,
          title: Text(h.title, maxLines: 1, overflow: TextOverflow.ellipsis),
          subtitle: (h.subtitle.isEmpty && h.snippet.isEmpty)
              ? null
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (h.subtitle.isNotEmpty) Text(h.subtitle + (h.fuzzy ? ' · ähnlich' : ''), maxLines: 1, overflow: TextOverflow.ellipsis),
                    if (h.snippet.isNotEmpty) Text(h.snippet, maxLines: 2, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.bodySmall),
                  ],
                ),
          onTap: () => unawaited(_open(h)),
        ),
      if (hits.length > _shown && !open)
        TextButton(
          key: Key('global-more-${k.name}'),
          onPressed: () => setState(() => _expanded.add(k)),
          child: Text('Alle ${hits.length} zeigen'),
        ),
    ];
  }
}
