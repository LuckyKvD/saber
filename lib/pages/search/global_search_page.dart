import 'dart:async';

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/theming/feder_context_menu.dart';
import 'package:saber/data/ablage/ablage_service.dart';
import 'package:saber/data/calendar/cal_model.dart';
import 'package:saber/data/calendar/cal_repo.dart';
import 'package:saber/data/move/ai_calendar_guard.dart';
import 'package:saber/data/mail/mail_account.dart';
import 'package:saber/data/mail/mail_db.dart';
import 'package:saber/data/mail/mail_sync.dart';
import 'package:saber/data/ai/ai_client.dart';
import 'package:saber/data/mail/mail_cache.dart';
import 'package:saber/data/search/ai_search.dart';
import 'package:saber/data/kino/kino_library.dart';
import 'package:saber/data/pdf_library/pdf_library.dart';
import 'package:saber/data/routes.dart';
import 'package:saber/data/search/global_search.dart';
import 'package:saber/pages/kino/kino_detail_page.dart';
import 'package:saber/data/search/index_location.dart';
import 'package:saber/data/search/mail_text_index.dart';
import 'package:saber/data/tasks/dav_contacts.dart';
import 'package:saber/data/tasks/nextcloud_dav.dart';
import 'package:saber/pages/ablage_browser_page.dart';
import 'package:saber/pages/archive/archive_global_group.dart';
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

Map<String, MailHeader> _hdrByKey = const {};
DateTime? _hdrAt;

/// Filme und Serien der Filmbibliothek (aus dem lokalen Bestand, ohne Netz).
Future<List<GlobalFilm>> libraryFilms() async {
  final lib = KinoLibrary.instance;
  await lib.load();
  return [
    for (final e in lib.entries)
      GlobalFilm(
        key: e.key,
        title: lib.titleOf(e),
        alt: [e.title, if (lib.meta[e.key]?.originalTitle.isNotEmpty ?? false) lib.meta[e.key]!.originalTitle],
        year: e.year,
        isSeries: e.isSeries,
        overview: lib.meta[e.key]?.overview ?? '',
        genres: lib.genresOf(e),
        files: [for (final f in e.files.take(40)) f.rel],
      ),
  ];
}

/// PDFs und EPUBs der Lesestube (Name und Ordner).
Future<List<GlobalBook>> libraryBooks() async {
  final lib = PdfLibrary.instance;
  await lib.load();
  return [for (final b in lib.books) GlobalBook(key: b.key, title: b.title, folder: b.folder, root: b.rootName, epub: b.isEpub)];
}

/// Mailtext-Suche für die Gesamtsuche (Index über zwischengespeicherte Mails).
Future<List<GlobalHit>> mailTextHits(String query, {bool fuzzy = false}) async {
  final idx = await MailTextIndex.open();
  final hits = await idx.search(query, fuzzy: fuzzy);
  if (hits.isEmpty) return const [];
  if (_hdrAt == null || DateTime.now().difference(_hdrAt!).inSeconds > 60) {
    final db = await MailDb.instance();
    _hdrByKey = {for (final h in db.allHeaders()) '${h.acc}|${h.path}|${h.uid}': h};
    _hdrAt = DateTime.now();
  }
  final byKey = _hdrByKey;
  final out = <GlobalHit>[];
  for (final t in hits) {
    final h = byKey['${t.acc}|${t.path}|${t.uid}'];
    if (h == null) continue;
    final d = h.date;
    out.add(GlobalHit(
      kind: GlobalKind.mail,
      title: h.subject.isEmpty ? '(kein Betreff)' : h.subject,
      subtitle: '${h.fromLabel} · ${d.day.toString().padLeft(2, '0')}.${d.month.toString().padLeft(2, '0')}.${d.year}',
      snippet: t.snippet,
      score: t.score,
      fuzzy: t.fuzzy,
      ref: h,
    ));
  }
  // Neueste zuerst, egal in welcher Reihenfolge der Index die Mails aufgenommen hat.
  out.sort((a, b) => ((b.ref! as MailHeader).date).compareTo((a.ref! as MailHeader).date));
  return out;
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
          mailText: mailTextHits,
          films: libraryFilms,
          books: libraryBooks,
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
    if (widget.search == null) unawaited(_refreshMail());
  }

  var _mailIndexed = 0;
  var _closed = false;

  Future<void> _refreshMail() async {
    try {
      final idx = await MailTextIndex.open();
      final db = await MailDb.instance();
      final cache = await MailCache.instance();
      await idx.update(db, cache, budget: const Duration(seconds: 25), cancelled: () => _closed);
      _mailIndexed = await idx.size();
      if (mounted) setState(() {});
    } on Object {
      // Ohne Mailtext-Index bleibt die Suche über die Kopfzeilen.
    }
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
    _closed = true;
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
    GlobalKind.film => Icons.movie_outlined,
    GlobalKind.pdf => Icons.menu_book_outlined,
  };

  Future<void> _open(GlobalHit h) async {
    switch (h.kind) {
      case GlobalKind.ablage:
        await Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => AblageBrowserPage(initialQuery: _ran)));
      case GlobalKind.mail:
        await _openMail(h.ref! as MailHeader);
      case GlobalKind.film:
        await Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => KinoDetailPage(entryKey: (h.ref! as GlobalFilm).key)));
      case GlobalKind.pdf:
        context.push('${RoutePaths.pdfRead}?key=${Uri.encodeQueryComponent((h.ref! as GlobalBook).key)}');
      case GlobalKind.termin:
      case GlobalKind.aufgabe:
      case GlobalKind.kontakt:
        await _details(h);
    }
  }

  Future<void> _aiSearch({String? question, String? previous}) async {
    if (!AiClient.configured) {
      _snack('Für die KI-Suche fehlt ein Schlüssel (Einstellungen → KI).');
      return;
    }
    final q = question ?? _c.text.trim();
    setState(() => _busy = true);
    List<GlobalHit> cands;
    try {
      cands = await AiSearch.candidates(_search, q);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    if (!mounted) return;
    if (cands.isEmpty) {
      _snack('Zu dieser Frage habe ich lokal nichts gefunden, das ich senden könnte.');
      return;
    }
    // Ohne Termine braucht es die Einstellungen nicht.
    final guard = cands.any((c) => c.kind == GlobalKind.termin) ? await AiCalendarGuard.load() : AiCalendarGuard();
    if (!mounted) return;
    final chosen = {for (var i = 0; i < cands.length; i++) i};
    final send = await showDialog<bool>(
      useRootNavigator: false,
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) {
          final picked = [for (final i in chosen.toList()..sort()) cands[i]];
          final chars = AiSearch.prompt(q, picked, previous: previous, guard: guard).length;
          return AlertDialog(
            title: const Text('An die KI senden?'),
            content: SizedBox(
              width: double.maxFinite,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Anbieter: ${AiClient.provider.label}. Gesendet werden nur die angehakten Ausschnitte und deine Frage (ca. $chars Zeichen), nicht der ganze Bestand.'),
                  const SizedBox(height: 8),
                  Flexible(
                    child: ListView(
                      shrinkWrap: true,
                      children: [
                        for (var i = 0; i < cands.length; i++)
                          CheckboxListTile(
                            key: Key('global-ai-cand-$i'),
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            value: chosen.contains(i),
                            onChanged: (v) => set(() => v == true ? chosen.add(i) : chosen.remove(i)),
                            title: Text('${cands[i].kind.label}: ${cands[i].title}', maxLines: 1, overflow: TextOverflow.ellipsis),
                            subtitle: Text(AiSearch.excerptOf(cands[i], guard), maxLines: 3, overflow: TextOverflow.ellipsis),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Abbrechen')),
              FilledButton(key: const Key('global-ai-send'), onPressed: chosen.isEmpty ? null : () => Navigator.pop(ctx, true), child: const Text('Senden')),
            ],
          );
        },
      ),
    );
    if (send != true || !mounted) return;
    final picked = [for (final i in chosen.toList()..sort()) cands[i]];
    setState(() => _busy = true);
    String answer;
    try {
      answer = await AiSearch.ask(q, picked, previous: previous, guard: guard);
    } on Object catch (e) {
      answer = 'Die KI hat nicht geantwortet: $e';
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    if (!mounted) return;
    final follow = TextEditingController();
    final next = await showDialog<String>(
      useRootNavigator: false,
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Antwort der KI'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SelectableText(contextMenuBuilder: federContextMenu, answer),
              const SizedBox(height: 12),
              TextField(
                key: const Key('global-ai-follow'),
                controller: follow,
                contextMenuBuilder: federContextMenu,
                textInputAction: TextInputAction.send,
                decoration: const InputDecoration(labelText: 'Nachfrage oder genauer suchen', hintText: 'z. B. nur aus 2025, oder: von Müller'),
                onSubmitted: (v) => Navigator.pop(ctx, v.trim()),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Schließen')),
          FilledButton(key: const Key('global-ai-follow-send'), onPressed: () => Navigator.pop(ctx, follow.text.trim()), child: const Text('Nachfragen')),
        ],
      ),
    );
    follow.dispose();
    if (next != null && next.isNotEmpty && mounted) {
      // Neue Runde: Feder wählt die Ausschnitte neu (Frage plus Nachfrage) und fragt dich vor dem Senden wieder.
      await _aiSearch(question: '$q $next', previous: answer);
    }
  }

  Future<void> _indexDialog() async {
    final onSd = await IndexLocation.onSd();
    final sd = await IndexLocation.sd();
    final bytes = await IndexLocation.bytes();
    if (!mounted) return;
    final mb = bytes / (1024 * 1024);
    final target = !onSd && sd != null;
    final back = onSd;
    final go = await showDialog<bool>(
      useRootNavigator: false,
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Suchindex'),
        content: Text(
          'Größe: ${mb.toStringAsFixed(mb < 10 ? 1 : 0)} MB, Ort: ${onSd ? 'SD-Karte' : 'interner Speicher'}.\n'
          'Mails im Textindex: $_mailIndexed (nur Mails, die schon im Mail-Zwischenspeicher liegen, ohne Anhänge).\n'
          'Der Index ist verschlüsselt und wird nie hochgeladen.${sd == null && !onSd ? '\nEine SD-Karte ist nicht eingelegt.' : ''}',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Schließen')),
          if (target) FilledButton(key: const Key('global-index-to-sd'), onPressed: () => Navigator.pop(ctx, true), child: const Text('Auf SD-Karte auslagern')),
          if (back) FilledButton(key: const Key('global-index-to-internal'), onPressed: () => Navigator.pop(ctx, true), child: const Text('Zurück in den internen Speicher')),
        ],
      ),
    );
    if (go != true || !mounted) return;
    setState(() => _busy = true);
    final err = await IndexLocation.moveTo(sdCard: target);
    if (mounted) setState(() => _busy = false);
    _snack(err == null ? (target ? 'Index liegt jetzt auf der SD-Karte.' : 'Index liegt wieder im internen Speicher.') : 'Nicht verschoben, alles bleibt am alten Ort: $err');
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
          decoration: const InputDecoration(hintText: 'Ablage, Termine, Aufgaben, Kontakte, Mail, Filme, Lesestube', border: InputBorder.none),
          onChanged: _onChanged,
          onSubmitted: (q) => unawaited(_run(q)),
        ),
        actions: [
          IconButton(
            key: const Key('global-ai-btn'),
            tooltip: 'KI-Suche (fragt erst nach, was gesendet würde)',
            icon: const Icon(Icons.auto_awesome),
            onPressed: _c.text.trim().isEmpty ? null : () => unawaited(_aiSearch()),
          ),
          IconButton(key: const Key('global-index-btn'), tooltip: 'Suchindex', icon: const Icon(Icons.storage_outlined), onPressed: () => unawaited(_indexDialog())),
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
            child: groups.isEmpty && (_ran.isEmpty || widget.search != null)
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        _ran.isEmpty
                            ? 'Suche in Ablage (Namen und Inhalte), Terminen, Aufgaben, Kontakten, Mail (Kopfzeilen und gespeicherter Text), Filmbibliothek und Lesestube (Namen). Umlaute (ä = ae) und kleine Tippfehler sind egal.'
                            : 'Keine Treffer.',
                        textAlign: TextAlign.center,
                      ),
                    ),
                  )
                : ListView(
                    children: [
                      if (widget.search == null && _ran.isNotEmpty) ArchiveGlobalGroup(query: _ran),
                      if (groups.isEmpty) const Padding(padding: EdgeInsets.all(24), child: Text('Sonst keine Treffer.', textAlign: TextAlign.center)),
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
