import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:saber/data/archive/archive_names.dart';
import 'package:saber/data/archive/archive_platform.dart';
import 'package:saber/data/archive/archive_search.dart';
import 'package:saber/data/archive/archive_session.dart';
import 'package:saber/data/archive/archive_vault.dart';
import 'package:saber/pages/archive/archive_search_page.dart';
import 'package:saber/pages/archive/archive_viewer_page.dart';
import 'package:saber/pages/archive/archive_widgets.dart';

/// Die Gruppe „Archiv“ in der Gesamtsuche. Gesperrt zeigt sie höchstens Name
/// und Ordner, geöffnet auch Fundstellen. Die KI-Suche sieht davon nichts.
class ArchiveGlobalGroup extends StatefulWidget {
  const ArchiveGlobalGroup({super.key, required this.query, this.session});
  final String query;

  /// In Tests vorgegeben.
  final ArchiveSession? session;

  @override
  State<ArchiveGlobalGroup> createState() => _ArchiveGlobalGroupState();
}

class _ArchiveGlobalGroupState extends State<ArchiveGlobalGroup> {
  static const _shown = 6;

  ArchiveSession? _session;
  List<ArchiveName>? _names;
  List<ArchiveName> _locked = const [];
  ArchiveResult? _open;
  String? _error;
  var _secured = false;
  var _all = false;

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    final ArchiveSession s;
    try {
      s = widget.session ?? await ArchiveSession.instance();
    } on Object {
      return;
    }
    if (!mounted) return;
    s.addListener(_changed);
    _session = s;
    await _search();
  }

  @override
  void didUpdateWidget(ArchiveGlobalGroup old) {
    super.didUpdateWidget(old);
    if (old.query != widget.query) {
      _all = false;
      _search();
    }
  }

  @override
  void dispose() {
    final s = _session;
    s?.removeListener(_changed);
    _secure(false);
    // „Bei jedem Öffnen“ gilt auch hier: Beim Verlassen der Treffer wird gesperrt.
    if (s != null && s.vault.config?.lockAfter == 0) scheduleMicrotask(s.lock);
    super.dispose();
  }

  void _secure(bool on) {
    if (on == _secured) return;
    _secured = on;
    unawaited(holdSecure(on));
  }

  void _changed() {
    if (!mounted) return;
    if (!_session!.unlocked) {
      setState(() => _open = null);
      _secure(false);
    }
    _names = null;
    _search();
  }

  Future<void> _search() async {
    final s = _session;
    if (s == null || s.vault.config == null) return;
    final query = widget.query;
    if (s.unlocked) {
      try {
        final service = await s.searcher();
        service.search(ArchiveRequest(query, limit: 20), (r) {
          if (!mounted || query != widget.query || !s.unlocked) return;
          _secure(r.hits.isNotEmpty);
          setState(() => _open = r);
        });
      } on Object {
        if (mounted) setState(() => _error = 'Die Archiv-Suche steht gerade nicht zur Verfügung.');
      }
      return;
    }
    if (!s.vault.config!.namesInSearch) {
      if (mounted) setState(() => _locked = const []);
      return;
    }
    final names = _names ??= await s.names?.read() ?? const [];
    if (mounted && query == widget.query) setState(() => _locked = ArchiveNames.match(names, query));
  }

  /// Entsperrt (Fingerabdruck und PIN); `false`, wenn nichts daraus wurde.
  Future<bool> _unlock() async {
    setState(() => _error = null);
    try {
      return await unlockArchive(context, _session!);
    } on ArchiveLocked catch (e) {
      if (mounted) setState(() => _error = e.message);
    } on KeystoreCancelled catch (e) {
      if (mounted) setState(() => _error = e.message);
    } on KeystoreInvalidated {
      if (mounted) setState(() => _error = 'Der Geräteschlüssel gilt nicht mehr. Öffne das Archiv selbst, um es wiederherzustellen.');
    } on Object catch (e) {
      if (mounted) setState(() => _error = 'Das hat nicht geklappt (${e.runtimeType}).');
    }
    return false;
  }

  Future<void> _view(String id, {int page = 0, List<String> terms = const []}) async {
    if (!await _unlock() || !mounted) return;
    final s = _session!;
    final doc = s.catalog.byId(id);
    if (doc == null) {
      setState(() => _error = 'Dieses Dokument gibt es im Archiv nicht mehr.');
      return;
    }
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => ArchiveViewerPage(session: s, doc: doc, page: page, terms: terms)));
  }

  Widget _row(String key, {required String title, required String subtitle, String snippet = '', required VoidCallback onTap, bool locked = false}) => ListTile(
    key: Key(key),
    dense: true,
    leading: Icon(locked ? Icons.lock_outline : Icons.picture_as_pdf_outlined, size: 20),
    title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
    subtitle: subtitle.isEmpty && snippet.isEmpty
        ? null
        : Text([subtitle, snippet].where((x) => x.isNotEmpty).join('\n'), maxLines: 3, overflow: TextOverflow.ellipsis),
    onTap: onTap,
  );

  @override
  Widget build(BuildContext context) {
    final s = _session;
    if (s == null || s.vault.config == null) return const SizedBox.shrink();
    final open = s.unlocked ? _open : null;
    final total = s.unlocked ? (open?.total ?? 0) : _locked.length;
    final limit = _all ? 50 : _shown;
    return Listener(
      onPointerDown: (_) => s.touch(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            key: const Key('global-group-archive'),
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
            child: Row(
              children: [
                Icon(s.unlocked ? Icons.lock_open : Icons.lock_outline, size: 18, color: Theme.of(context).colorScheme.primary),
                const SizedBox(width: 8),
                Text(total > 0 ? 'Archiv ($total)' : 'Archiv', style: Theme.of(context).textTheme.titleSmall),
              ],
            ),
          ),
          if (s.unlocked)
            for (final h in (open?.hits ?? const <ArchiveHit>[]).take(limit))
              _row(
                'global-archive-${h.id}',
                title: h.name,
                subtitle: [if (h.folder.isNotEmpty) h.folder, if (h.page > 0) 'Seite ${h.page}'].join(' · '),
                snippet: h.snippet,
                onTap: () => _view(h.id, page: h.page, terms: h.terms),
              )
          else
            for (final n in _locked.take(limit)) _row('global-archive-${n.id}', title: n.name, subtitle: n.folder, locked: true, onTap: () => _view(n.id)),
          if (total > limit)
            TextButton(
              onPressed: () {
                if (s.unlocked) {
                  Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => ArchiveSearchPage(session: s, initialQuery: widget.query)));
                } else {
                  setState(() => _all = true);
                }
              },
              child: Text('Alle $total zeigen'),
            ),
          if (!s.unlocked)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                key: const Key('global-archive-unlock'),
                onPressed: _unlock,
                icon: const Icon(Icons.fingerprint),
                label: Text(s.vault.config!.namesInSearch ? 'Auch in den Inhalten suchen' : 'Archiv entsperren und mitsuchen'),
              ),
            )
          else if (open != null && open.hits.isEmpty && open.complete)
            const Padding(padding: EdgeInsets.symmetric(horizontal: 16), child: Text('Im Archiv nichts gefunden.')),
          if (_error != null) Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error))),
        ],
      ),
    );
  }
}
