import 'package:saber/components/kino/tv_rating_chip.dart';
import 'package:saber/components/theming/feder_context_menu.dart';
import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:saber/pages/kino/parliament_section.dart';
import 'package:saber/data/kino/kino_library.dart';
import 'package:saber/data/kino/live_epg.dart';
import 'package:saber/data/kino/live_tv.dart';
import 'package:saber/data/kino/media_save.dart';
import 'package:saber/data/kino/media_save_plan.dart';
import 'package:saber/data/pdf_lab/pdf_lab_native.dart';
import 'package:saber/data/kino/mediathek.dart';
import 'package:saber/data/kino/tmdb.dart';
import 'package:saber/data/kino/mediathek_kind.dart';
import 'package:saber/data/kino/mediathek_thumb.dart';
import 'package:saber/pages/kino/kino_player_page.dart';
import 'package:saber/pages/kino/recommend_page.dart';
import 'package:saber/pages/kino/program_page.dart';

typedef MediathekSearcher = Future<MediathekResult> Function({String text, String? channel, int minMinutes, int offset});

/// Lädt die Kino-Bibliothek (dort liegt der TMDB-Schlüssel); ohne Speicher (Tests) bleibt er leer.
Future<void> _loadLibrary(KinoLibrary lib) async {
  try {
    await lib.load();
  } on Object {
    // Dann gibt es keine Wertungen.
  }
}

/// Die laufende Sendung als Beitrag, damit dieselbe Schätzung (Spielfilm, Serie) greift.
MediathekItem _asItem(NowShow n) => MediathekItem(
  id: 'live',
  channel: '',
  topic: n.title,
  title: n.subtitle.isEmpty ? n.title : n.subtitle,
  description: n.description,
  duration: n.end.difference(n.start).inSeconds,
);

/// Mediathek und Live-TV der öffentlich-rechtlichen Sender. Welche Reiter es gibt, bestimmen die
/// Schalter in den Einstellungen ([showMediathek], [showLive]). Alles läuft im Kino-Player (nur Streaming).
class MediathekPage extends StatelessWidget {
  const MediathekPage({super.key, this.searcher, this.showMediathek = true, this.showLive = true});

  /// Für Tests: ersetzt die Netzabfrage.
  final MediathekSearcher? searcher;
  final bool showMediathek, showLive;

  @override
  Widget build(BuildContext context) {
    final both = showMediathek && showLive;
    final body = [
      if (showMediathek) _MediathekTab(searcher: searcher),
      if (showLive) const LivePanel(),
    ];
    return DefaultTabController(
      length: body.length.clamp(1, 2),
      child: Scaffold(
        appBar: AppBar(
          title: Text(both ? 'Mediathek und Live' : (showLive ? 'Live-TV' : 'Mediathek')),
          bottom: both ? const TabBar(tabs: [Tab(key: Key('mt-tab-mediathek'), text: 'Mediathek'), Tab(key: Key('mt-tab-live'), text: 'Live')]) : null,
        ),
        body: body.isEmpty
            ? const Center(child: Text('Mediathek und Live-TV sind in den Einstellungen ausgeschaltet.'))
            : (both ? TabBarView(children: body) : body.first),
      ),
    );
  }
}

class _MediathekTab extends StatefulWidget {
  const _MediathekTab({this.searcher});
  final MediathekSearcher? searcher;

  @override
  State<_MediathekTab> createState() => _MediathekTabState();
}

class _MediathekTabState extends State<_MediathekTab> {
  final lib = KinoLibrary.instance;
  final saver = MediaSave.instance;
  final _text = TextEditingController();
  Timer? _debounce;
  var _items = <MediathekItem>[];
  var _total = 0;
  var _loading = false;
  var _favs = false;
  String? _channel;
  var _minMinutes = 0;
  MediathekKind? _kind;
  var _group = MediathekGroup.date;
  var _fillTries = 0;
  String? _error;
  var _round = 0; // verwirft veraltete Antworten

  MediathekSearcher get _search => widget.searcher ?? ({String text = '', String? channel, int minMinutes = 0, int offset = 0}) => MediathekApi.search(text: text, channel: channel, minMinutes: minMinutes, offset: offset);

  @override
  void initState() {
    super.initState();
    lib.addListener(_changed);
    saver.addListener(_changed);
    unawaited(saver.load());
    unawaited(_loadLibrary(lib));
    unawaited(_load(reset: true));
  }

  @override
  void dispose() {
    lib.removeListener(_changed);
    saver.removeListener(_changed);
    _debounce?.cancel();
    _text.dispose();
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  Future<void> _load({required bool reset}) async {
    final round = ++_round;
    if (reset) _fillTries = 0;
    setState(() {
      _loading = true;
      _error = null;
      if (reset) _items = [];
    });
    try {
      final r = await _search(text: _text.text, channel: _channel, minMinutes: _minMinutes, offset: reset ? 0 : _items.length);
      if (!mounted || round != _round) return;
      setState(() {
        _items = reset ? r.items : [..._items, ...r.items];
        _total = r.total;
      });
    } on Object catch (e) {
      if (!mounted || round != _round) return;
      setState(() => _error = 'Die Mediathek-Suche ist gerade nicht erreichbar: $e');
    }
    if (mounted && round == _round) setState(() => _loading = false);
    if (mounted && round == _round) _fillForKind();
  }

  /// Ist eine Art gewählt und kaum etwas übrig, automatisch weitere Beiträge nachladen (höchstens dreimal je Suche).
  void _fillForKind() {
    final k = _kind;
    if (k == null || _loading || _items.length >= _total || _error != null) return;
    final have = _items.where((i) => MediathekKind.of(i) == k).length;
    if (have >= 15 || _fillTries >= 3) return;
    _fillTries++;
    unawaited(_load(reset: false));
  }

  void _queued() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 450), () => unawaited(_load(reset: true)));
  }

  Future<void> _pickChannel() async {
    final c = await showModalBottomSheet<String>(useRootNavigator: false, 
      context: context,
      builder: (ctx) => SafeArea(
        child: ListView(
          children: [
            ListTile(key: const Key('mt-channel-all'), title: const Text('Alle Sender'), selected: _channel == null, onTap: () => Navigator.pop(ctx, '')),
            for (final s in MediathekApi.channels) ListTile(key: Key('mt-channel-$s'), title: Text(MediathekApi.channelLabel(s)), selected: _channel == s, onTap: () => Navigator.pop(ctx, s)),
          ],
        ),
      ),
    );
    if (c == null) return;
    _channel = c.isEmpty ? null : c;
    unawaited(_load(reset: true));
  }

  Future<void> _pickMinutes() async {
    final m = await showModalBottomSheet<int>(useRootNavigator: false, 
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final v in const [0, 20, 45, 60, 90]) ListTile(key: Key('mt-min-$v'), title: Text(v == 0 ? 'Jede Länge' : 'Mindestens $v Minuten'), selected: _minMinutes == v, onTap: () => Navigator.pop(ctx, v)),
          ],
        ),
      ),
    );
    if (m == null) return;
    _minMinutes = m;
    unawaited(_load(reset: true));
  }

  Future<void> _play(MediathekItem i) async {
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => KinoPlayerPage(file: i.toFile(), title: i.title, overview: i.description)));
  }

  static String _date(int ts) {
    if (ts <= 0) return '';
    final d = DateTime.fromMillisecondsSinceEpoch(ts * 1000);
    return '${d.day.toString().padLeft(2, '0')}.${d.month.toString().padLeft(2, '0')}.${d.year}';
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final shown = _favs ? MediathekFavs.load() : _items;
    final rows = MediathekLayout.build(shown, kind: _favs ? null : _kind, group: _group);
    final itemCount = rows.where((r) => r.item != null).length;
    return Column(
      children: [
        if (_loading) const LinearProgressIndicator(),
        Wrap(
          alignment: WrapAlignment.end,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            TextButton.icon(
              key: const Key('mt-program'),
              icon: const Icon(Icons.calendar_view_day_outlined),
              label: const Text('Programm'),
              onPressed: () => unawaited(Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const ProgramPage()))),
            ),
            TextButton.icon(
              key: const Key('mt-recommend'),
              icon: const Icon(Icons.thumb_up_outlined),
              label: const Text('Empfehlungen'),
              onPressed: () => unawaited(Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const RecommendPage()))),
            ),
            IconButton(
              key: const Key('mt-favs'),
              tooltip: _favs ? 'Suche anzeigen' : 'Merkliste anzeigen',
              icon: Icon(_favs ? Icons.star : Icons.star_border),
              onPressed: () => setState(() => _favs = !_favs),
            ),
          ],
        ),
        Expanded(
          child: Column(
            children: [
          if (!_favs)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
              child: TextField(contextMenuBuilder: federContextMenu, 
                key: const Key('mt-search'),
                controller: _text,
                decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Titel oder Sendung suchen', isDense: true),
                textInputAction: TextInputAction.search,
                onChanged: (_) => _queued(),
                onSubmitted: (_) => unawaited(_load(reset: true)),
              ),
            ),
          if (!_favs)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Wrap(
                spacing: 8,
                children: [
                  ActionChip(key: const Key('mt-channel'), avatar: const Icon(Icons.tv, size: 16), label: Text(_channel == null ? 'Alle Sender' : MediathekApi.channelLabel(_channel!)), onPressed: _pickChannel),
                  ActionChip(key: const Key('mt-minutes'), avatar: const Icon(Icons.timer_outlined, size: 16), label: Text(_minMinutes == 0 ? 'Jede Länge' : 'ab $_minMinutes Min'), onPressed: _pickMinutes),
                  PopupMenuButton<MediathekGroup>(
                    key: const Key('mt-group'),
                    tooltip: 'Ordnung',
                    onSelected: (g) => setState(() => _group = g),
                    itemBuilder: (_) => [for (final g in MediathekGroup.values) CheckedPopupMenuItem(value: g, checked: _group == g, child: Text(g.label))],
                    child: Chip(avatar: const Icon(Icons.sort, size: 16), label: Text(_group.label)),
                  ),
                ],
              ),
            ),
          if (!_favs)
            SizedBox(
              height: 44,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                children: [
                  for (final k in [null, ...MediathekKind.values.where((k) => k != MediathekKind.other)])
                    Padding(
                      padding: const EdgeInsets.only(right: 8, top: 4),
                      child: ChoiceChip(
                        key: Key('mt-kind-${k?.name ?? 'all'}'),
                        label: Text(k?.label ?? 'Alle Arten'),
                        selected: _kind == k,
                        onSelected: (_) {
                          setState(() {
                            _kind = k;
                            _fillTries = 0;
                          });
                          _fillForKind();
                        },
                      ),
                    ),
                ],
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 6, 12, 2),
            child: Text(
              _favs
                  ? '${shown.length} gemerkt. '
                  : 'Beiträge der öffentlich-rechtlichen Sender, gefunden über die Community-Suche MediathekViewWeb (kein Angebot der Sender). Nur Streaming; Altersfreigaben der Sender-Apps gelten hier nicht. '
                      'Die „Art“ (Spielfilm, Serie, Doku …) wird nur aus Länge und Titelwörtern geschätzt und kann danebenliegen. '
                      'Wertungen (★) stammen von TMDB und brauchen den TMDB-Schlüssel aus „Kino“; dafür wird der Titel dorthin geschickt. '
                      'This product uses the TMDB API but is not endorsed or certified by TMDB.',
              key: const Key('mt-note'),
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.all(12),
              child: Text(_error!, key: const Key('mt-error'), style: TextStyle(color: cs.error)),
            ),
          Expanded(
            child: itemCount == 0 && !_loading && _error == null && (_favs || _items.length >= _total)
                ? Center(child: Text(_favs ? 'Noch nichts gemerkt. Stern an einem Beitrag antippen.' : 'Nichts gefunden.', key: const Key('mt-empty')))
                : ListView.builder(
                    itemCount: rows.length + (!_favs && _items.length < _total ? 1 : 0),
                    itemBuilder: (context, i) {
                      if (i >= rows.length) {
                        return Padding(
                          padding: const EdgeInsets.all(12),
                          child: OutlinedButton(key: const Key('mt-more'), onPressed: _loading ? null : () => unawaited(_load(reset: false)), child: Text('Mehr laden (${_items.length} von $_total)')),
                        );
                      }
                      final r = rows[i];
                      if (r.item == null) {
                        return Container(
                          width: double.infinity,
                          color: cs.surfaceContainerHighest.withAlpha(120),
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                          child: Text(r.header!, style: Theme.of(context).textTheme.titleSmall),
                        );
                      }
                      return _tile(r.item!);
                    },
                  ),
          ),
            ],
          ),
        ),
      ],
    );
  }

  Future<void> _saveTap(MediathekItem i) async {
    final e = saver.entryFor(i.id);
    final String? err;
    if (e == null || e.state == 'cancelled') {
      final root = lib.rootUri;
      if (root == null) {
        err = 'Erst in „Kino“ einen Bibliotheksordner wählen.';
      } else {
        var dirs = <String>[];
        try {
          dirs = await PdfLabNative.listDirs(root);
        } on Object {
          // ohne Liste: nur Vorschläge
        }
        if (!mounted) return;
        final plan = await showDialog<MediaSavePlan>(useRootNavigator: false, context: context, builder: (_) => SaveDialog(item: i, dirs: dirs));
        err = plan == null ? null : await saver.save(i, plan);
      }
    } else if (e.active) {
      await saver.cancel(i.id);
      err = null;
    } else if (e.state == 'done') {
      err = null;
    } else {
      err = await saver.resume(i.id);
    }
    if (err != null && mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(err)));
  }

  /// Speichern in die Bibliothek: Pfeil = speichern, Kreis = läuft (antippen bricht ab), Haken = fertig,
  /// Kreispfeil = unterbrochen oder fehlgeschlagen (antippen setzt fort).
  Widget _saveButton(MediathekItem i) {
    final e = saver.entryFor(i.id);
    if (e == null || e.state == 'cancelled') {
      return IconButton(key: Key('mt-save-${i.id}'), tooltip: 'In Bibliothek speichern', icon: const Icon(Icons.download_outlined), onPressed: () => unawaited(_saveTap(i)));
    }
    if (e.active) {
      return IconButton(
        key: Key('mt-save-${i.id}'),
        tooltip: e.state == 'paused' ? 'Wartet auf erlaubtes Netz (antippen = abbrechen)' : 'Wird gespeichert (antippen = abbrechen)',
        icon: SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5, value: e.fraction)),
        onPressed: () => unawaited(_saveTap(i)),
      );
    }
    if (e.state == 'done') {
      return IconButton(key: Key('mt-save-${i.id}'), tooltip: 'In der Bibliothek gespeichert', icon: const Icon(Icons.download_done), onPressed: null);
    }
    return IconButton(key: Key('mt-save-${i.id}'), tooltip: e.state == 'error' ? 'Fehlgeschlagen: ${e.message} (antippen = erneut)' : 'Unterbrochen (antippen = fortsetzen)', icon: const Icon(Icons.refresh), onPressed: () => unawaited(_saveTap(i)));
  }

  Widget _tile(MediathekItem i) {
    final p = lib.progressOf(i.toFile());
    final frac = p.durMs > 0 ? (p.posMs / p.durMs).clamp(0.0, 1.0) : 0.0;
    return Column(
      key: Key('mt-item-${i.id}'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ListTile(
          onTap: () => unawaited(_play(i)),
          leading: _Thumb(item: i, watched: p.watched),
          title: Text(i.title, maxLines: 2, overflow: TextOverflow.ellipsis),
          subtitle: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text([i.subtitle, if (i.timestamp * 1000 > DateTime.now().millisecondsSinceEpoch) 'TV-Termin ${_date(i.timestamp)}' else _date(i.timestamp)].where((s) => s.isNotEmpty).join(' · ') + (i.description.isEmpty ? '' : '\n${i.description}'), maxLines: 3, overflow: TextOverflow.ellipsis),
              TvRatingLine(item: i),
            ],
          ),
          isThreeLine: i.description.isNotEmpty,
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _saveButton(i),
              IconButton(
                key: Key('mt-star-${i.id}'),
                tooltip: MediathekFavs.contains(i) ? 'Aus Merkliste entfernen' : 'Merken',
                icon: Icon(MediathekFavs.contains(i) ? Icons.star : Icons.star_border),
                onPressed: () => setState(() => MediathekFavs.toggle(i)),
              ),
            ],
          ),
        ),
        if (frac > 0 && !p.watched) LinearProgressIndicator(key: Key('mt-progress-${i.id}'), value: frac, minHeight: 3),
      ],
    );
  }
}

/// Vorschaubild des Beitrags (aus der Beitragsseite); bis es da ist oder wenn es keines gibt, ein Sender-Kürzel.
class _Thumb extends StatefulWidget {
  const _Thumb({required this.item, required this.watched});
  final MediathekItem item;
  final bool watched;

  @override
  State<_Thumb> createState() => _ThumbState();
}

class _ThumbState extends State<_Thumb> {
  String? _url;

  @override
  void initState() {
    super.initState();
    _url = MediathekThumbs.cached(widget.item);
    if (_url == null) unawaited(_find());
  }

  @override
  void didUpdateWidget(_Thumb old) {
    super.didUpdateWidget(old);
    if (old.item.id != widget.item.id) {
      _url = MediathekThumbs.cached(widget.item);
      if (_url == null) unawaited(_find());
    }
  }

  Future<void> _find() async {
    final id = widget.item.id;
    final u = await MediathekThumbs.thumbFor(widget.item);
    if (mounted && u != null && widget.item.id == id) setState(() => _url = u);
  }

  @override
  Widget build(BuildContext context) {
    final badge = _ChannelBadge(channel: widget.item.channel, watched: false);
    return SizedBox(
      width: 80,
      height: 48,
      child: Stack(
        clipBehavior: Clip.none,
        fit: StackFit.expand,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: _url == null
                ? Center(child: badge)
                : Image.network(
                    _url!,
                    key: Key('mt-thumb-${widget.item.id}'),
                    fit: BoxFit.cover,
                    cacheWidth: 240,
                    errorBuilder: (_, _, _) => Center(child: badge),
                    loadingBuilder: (_, child, prog) => prog == null ? child : Center(child: badge),
                  ),
          ),
          if (widget.watched) const Positioned(right: -4, bottom: -4, child: Icon(Icons.check_circle, size: 18, color: Colors.green)),
        ],
      ),
    );
  }
}

/// Rundes Sender-Kürzel als Platzhalter für das Vorschaubild.
class _ChannelBadge extends StatelessWidget {
  const _ChannelBadge({required this.channel, required this.watched});
  final String channel;
  final bool watched;

  @override
  Widget build(BuildContext context) {
    final hue = (channel.codeUnits.fold<int>(7, (a, b) => (a * 31 + b) & 0xFFFF) % 360).toDouble();
    final bg = HSLColor.fromAHSL(1, hue, 0.45, 0.35).toColor();
    final abbr = channel.replaceAll(RegExp(r'[^A-Za-z0-9ÄÖÜäöü]'), '');
    return Stack(
      clipBehavior: Clip.none,
      children: [
        CircleAvatar(
          backgroundColor: bg,
          child: Text(abbr.isEmpty ? '?' : abbr.substring(0, abbr.length.clamp(1, 3)).toUpperCase(), style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600)),
        ),
        if (watched) const Positioned(right: -4, bottom: -4, child: Icon(Icons.check_circle, size: 16, color: Colors.green)),
      ],
    );
  }
}

/// Live-TV: Senderliste, komplett änderbar (hinzufügen, bearbeiten, löschen, Startliste wiederherstellen).
class LivePanel extends StatefulWidget {
  const LivePanel({super.key});

  @override
  State<LivePanel> createState() => _LivePanelState();
}

class _LivePanelState extends State<LivePanel> {
  final _epg = LiveEpgFeed();

  List<String> _names() => [for (final c in LiveTv.all()) c.name];

  @override
  void initState() {
    super.initState();
    _epg.addListener(_epgChanged);
    _epg.start(_names);
    unawaited(_loadLibrary(KinoLibrary.instance));
  }

  @override
  void dispose() {
    _epg.removeListener(_epgChanged);
    _epg.dispose();
    super.dispose();
  }

  void _epgChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _play(LiveChannel c) async {
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => KinoPlayerPage(file: c.toFile(), title: c.name)));
  }

  /// Dialog für neuen oder zu ändernden Sender; [old] == null → neu.
  Future<void> _edit([LiveChannel? old]) async {
    final name = TextEditingController(text: old?.name ?? '');
    final url = TextEditingController(text: old?.url ?? '');
    final ok = await showDialog<bool>(useRootNavigator: false, 
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(old == null ? 'Sender hinzufügen' : 'Sender bearbeiten'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(contextMenuBuilder: federContextMenu, key: const Key('live-name'), controller: name, decoration: const InputDecoration(labelText: 'Name')),
            TextField(contextMenuBuilder: federContextMenu, key: const Key('live-url'), controller: url, keyboardType: TextInputType.url, maxLines: 3, minLines: 1, decoration: const InputDecoration(labelText: 'Stream-Adresse (https://…m3u8)')),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Abbrechen')),
          FilledButton(key: const Key('live-save'), onPressed: () => Navigator.pop(ctx, true), child: const Text('Speichern')),
        ],
      ),
    );
    if (ok != true) return;
    final c = LiveChannel(name.text.trim(), LiveChannel.cleanUrl(url.text));
    if (c.name.isEmpty || !c.valid) {
      if (mounted) ScaffoldMessenger.maybeOf(context)?.showSnackBar(const SnackBar(content: Text('Name und eine https-Adresse sind nötig.')));
      return;
    }
    setState(() => old == null ? LiveTv.add(c) : LiveTv.update(old, c));
    unawaited(_epg.refresh(_names()));
  }

  Future<void> _delete(LiveChannel c) async {
    final ok = await showDialog<bool>(useRootNavigator: false, 
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Sender löschen?'),
        content: Text('„${c.name}“ wird aus der Liste entfernt. Über „Startliste wiederherstellen“ kommt die Standardliste zurück.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Abbrechen')),
          FilledButton(key: const Key('live-delete-confirm'), onPressed: () => Navigator.pop(ctx, true), child: const Text('Löschen')),
        ],
      ),
    );
    if (ok == true) setState(() => LiveTv.remove(c));
  }

  Future<void> _reset() async {
    final ok = await showDialog<bool>(useRootNavigator: false, 
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Startliste wiederherstellen?'),
        content: const Text('Alle Änderungen, eigenen Sender und gelöschten Sender werden durch die Standardliste ersetzt.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Abbrechen')),
          FilledButton(key: const Key('live-reset-confirm'), onPressed: () => Navigator.pop(ctx, true), child: const Text('Wiederherstellen')),
        ],
      ),
    );
    if (ok == true) setState(LiveTv.reset);
  }

  Future<void> _showInfo(LiveChannel c, NowShow n) => showDialog<void>(useRootNavigator: false, 
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(n.title),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('${c.name} · ${n.span}', style: Theme.of(ctx).textTheme.bodySmall),
            if (n.subtitle.isNotEmpty) ...[const SizedBox(height: 8), Text(n.subtitle)],
            if (n.description.isNotEmpty) ...[const SizedBox(height: 8), SelectableText(contextMenuBuilder: federContextMenu, n.description)],
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Schließen')),
        FilledButton(key: const Key('live-info-play'), onPressed: () {
          Navigator.pop(ctx);
          unawaited(_play(c));
        }, child: const Text('Ansehen')),
      ],
    ),
  );

  /// „Jetzt: Titel · 20:15–21:45“ mit Fortschrittsbalken; ohne Programminfo nur die Adresse.
  Widget _nowShow(LiveChannel c) {
    final n = _epg.of(c.name);
    final now = DateTime.now();
    if (n == null || !n.runningAt(now)) {
      return Text(c.url, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11));
    }
    return Column(
      key: Key('live-now-${c.name}'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Jetzt: ${n.title}', maxLines: 2, overflow: TextOverflow.ellipsis),
        if (n.subtitle.isNotEmpty) Text(n.subtitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11)),
        Text(n.span, style: const TextStyle(fontSize: 11)),
        TvRatingLine(item: _asItem(n)),
        const SizedBox(height: 2),
        LinearProgressIndicator(value: n.progress(now), minHeight: 3),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final all = LiveTv.all();
    return Scaffold(
      backgroundColor: Colors.transparent,
      floatingActionButton: FloatingActionButton.extended(key: const Key('live-add'), onPressed: _edit, icon: const Icon(Icons.add), label: const Text('Sender')),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 88),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
            child: Text(
              'Live-Streams der öffentlich-rechtlichen Sender, wie ihre Server sie ausliefern (kein offizielles Angebot für Dritt-Apps; '
              'viele nur aus Deutschland). Die Sender ändern ihre Adressen gelegentlich: Läuft einer nicht, über das Stift-Symbol die '
              'Adresse ändern. Alles ist änderbar und löschbar. Nur Streaming, ohne Aufnahme und ohne Zurückspulen. '
              'Wertungen (★) bei Filmen und Serien stammen von TMDB (Schlüssel aus „Kino“).',
              key: const Key('live-note'),
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
          for (final c in all)
            ListTile(
              key: Key('live-${c.name}'),
              leading: const Icon(Icons.live_tv),
              title: Text(c.name),
              subtitle: _nowShow(c),
              onTap: () => unawaited(_play(c)),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (_epg.of(c.name) case final n? when n.description.isNotEmpty || n.subtitle.isNotEmpty)
                    IconButton(key: Key('live-info-${c.name}'), tooltip: 'Beschreibung der Sendung', icon: const Icon(Icons.info_outline), onPressed: () => unawaited(_showInfo(c, n))),
                  IconButton(key: Key('live-edit-${c.name}'), tooltip: 'Bearbeiten', icon: const Icon(Icons.edit_outlined), onPressed: () => unawaited(_edit(c))),
                  IconButton(key: Key('live-del-${c.name}'), tooltip: 'Löschen', icon: const Icon(Icons.delete_outline), onPressed: () => unawaited(_delete(c))),
                ],
              ),
            ),
          Padding(
            padding: const EdgeInsets.all(12),
            child: Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(key: const Key('live-reset'), icon: const Icon(Icons.restore), label: const Text('Startliste wiederherstellen'), onPressed: _reset),
            ),
          ),
          const ParliamentSection(),
          const SportSection(),
        ],
      ),
    );
  }
}

/// Abfrage vor dem Speichern: Film oder Serie, Ordner in der Bibliothek und Name im Kodi-Schema.
class SaveDialog extends StatefulWidget {
  const SaveDialog({super.key, required this.item, required this.dirs});

  final MediathekItem item;

  /// Vorhandene Ordner der Bibliothek (relative Pfade).
  final List<String> dirs;

  @override
  State<SaveDialog> createState() => _SaveDialogState();
}

class _SaveDialogState extends State<SaveDialog> {
  static const _newFolder = '\u0000neu';
  late final MediaSaveGuess g = MediaSavePlan.guess(widget.item);
  late bool series = g.series;
  late String folder;
  final _newName = TextEditingController();
  late final _title = TextEditingController(text: g.title);
  // Das Sendejahr ist fast nie das Filmjahr; das Jahr kommt aus der Filmdatenbank oder von dir.
  final _year = TextEditingController();
  /// Jahr der Serie (erster Sendestart): gehört in Ordner- und Dateinamen.
  final _seriesYear = TextEditingController();
  List<TmdbHit> _hits = const [];
  List<TmdbHit> _seriesHits = const [];
  var _looking = false;
  String? _lookupNote;
  late final _seriesName = TextEditingController(text: g.seriesName);
  late final _season = TextEditingController(text: '${g.season}');
  late final _episode = TextEditingController(text: '${g.episode}');
  late final _epTitle = TextEditingController(text: g.episodeTitle);

  /// Auswahl: vorhandene Ordner (ohne „Season“-Unterordner, höchstens zwei Ebenen) plus Vorschläge.
  late final List<String> _options = () {
    final l = [
      for (final d in widget.dirs)
        if (d.split('/').length <= 2 && !RegExp(r'(^|/)(season|staffel)\s*\d+$', caseSensitive: false).hasMatch(d)) d,
    ];
    for (final d in const ['Filme', 'Serien']) {
      if (!l.any((x) => x.toLowerCase() == d.toLowerCase())) l.add(d);
    }
    return l;
  }();

  String _defaultFolder() {
    final re = series ? RegExp(r'serie', caseSensitive: false) : RegExp(r'film', caseSensitive: false);
    return _options.firstWhere((d) => re.hasMatch(d), orElse: () => series ? 'Serien' : 'Filme');
  }

  @override
  void initState() {
    super.initState();
    folder = _defaultFolder();
    if (series) {
      unawaited(_lookupSeries());
    } else {
      unawaited(_lookup());
    }
  }

  /// Erst die eigene Bibliothek, dann die Filmdatenbank. Gibt es mehrere
  /// Verfilmungen, wählst du selbst.
  Future<void> _lookupSeries() async {
    if (_seriesYear.text.isNotEmpty) return;
    final lib = KinoLibrary.instance;
    final want = MediaSavePlan.seriesKey(_seriesName.text);
    if (want.isEmpty) return;
    final own = <int>{
      for (final d in widget.dirs)
        if (MediaSavePlan.seriesKey(d.substring(d.lastIndexOf('/') + 1)) == want) ?MediaSavePlan.yearOf(d),
      for (final e in lib.entries)
        if (e.isSeries && (MediaSavePlan.seriesKey(e.title) == want || MediaSavePlan.seriesKey(lib.titleOf(e)) == want)) ?(e.year ?? lib.meta[e.key]?.year),
    };
    if (own.length == 1) {
      setState(() => _seriesYear.text = '${own.first}');
      return;
    }
    if (lib.tmdbKey.trim().isEmpty) return;
    try {
      final hits = (await lib.search(_seriesName.text.trim(), tv: true)).where((h) => h.year != null).take(6).toList();
      if (!mounted) return;
      setState(() {
        _seriesHits = hits;
        final exact = {for (final h in hits) if (MediaSavePlan.seriesKey(h.title) == want) h.year};
        if (_seriesYear.text.isEmpty && exact.length == 1) _seriesYear.text = '${exact.first}';
      });
    } on Object {
      // ohne Netz oder Treffer bleibt das Feld leer und lässt sich selbst füllen
    }
  }

  int? get _yearValue {
    final y = int.tryParse(_year.text.trim());
    return y != null && y >= 1880 && y <= 2100 ? y : null;
  }

  /// Jahr in der Filmdatenbank (TMDB) suchen; bei genau gleichem Titel wird es gleich eingetragen.
  Future<void> _lookup() async {
    final lib = KinoLibrary.instance;
    if (lib.tmdbKey.trim().isEmpty) {
      setState(() => _lookupNote = 'Kein TMDB-Schlüssel in Kino hinterlegt: Jahr bitte selbst eintragen.');
      return;
    }
    final q = MediaSavePlan.searchTitle(_title.text);
    if (q.isEmpty) return;
    setState(() {
      _looking = true;
      _lookupNote = null;
    });
    try {
      final hits = (await lib.search(q, tv: false)).where((h) => h.year != null).take(6).toList();
      if (!mounted) return;
      setState(() {
        _hits = hits;
        _looking = false;
        final exact = hits.where((h) => h.title.toLowerCase() == q.toLowerCase()).toList();
        if (_yearValue == null && exact.isNotEmpty) _year.text = '${exact.first.year}';
        if (hits.isEmpty) _lookupNote = 'Kein Treffer in der Filmdatenbank: Jahr bitte selbst eintragen.';
      });
    } on Object catch (e) {
      if (mounted) {
        setState(() {
          _looking = false;
          _lookupNote = 'Suche nicht möglich ($e). Jahr bitte selbst eintragen.';
        });
      }
    }
  }

  @override
  void dispose() {
    for (final c in [_newName, _title, _year, _seriesYear, _seriesName, _season, _episode, _epTitle]) {
      c.dispose();
    }
    super.dispose();
  }

  String get _folderValue => folder == _newFolder ? _newName.text : folder;

  MediaSavePlan get _plan {
    if (series) {
      return MediaSavePlan.episode(
        folder: _folderValue,
        series: _seriesName.text,
        season: int.tryParse(_season.text.trim()) ?? 1,
        episode: int.tryParse(_episode.text.trim()) ?? 1,
        episodeTitle: _epTitle.text,
        dirs: widget.dirs,
        year: int.tryParse(_seriesYear.text.trim()),
      );
    }
    return MediaSavePlan.film(folder: _folderValue, title: _title.text, year: int.tryParse(_year.text.trim()));
  }

  Widget _field(String label, TextEditingController c, {Key? key, TextInputType? type, String? helper}) => Padding(
    padding: const EdgeInsets.only(top: 8),
    child: TextField(contextMenuBuilder: federContextMenu, key: key, controller: c, keyboardType: type, decoration: InputDecoration(labelText: label, helperText: helper, helperMaxLines: 2, border: const OutlineInputBorder(), isDense: true), onChanged: (_) => setState(() {})),
  );

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return AlertDialog(
      title: const Text('In Bibliothek speichern'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 8,
              children: [
                ChoiceChip(key: const Key('save-film'), label: const Text('Film'), selected: !series, onSelected: (_) {
                  setState(() {
                    series = false;
                    folder = _defaultFolder();
                  });
                  if (_hits.isEmpty && _yearValue == null) unawaited(_lookup());
                }),
                ChoiceChip(key: const Key('save-series'), label: const Text('Serie'), selected: series, onSelected: (_) {
                  setState(() {
                    series = true;
                    folder = _defaultFolder();
                  });
                  unawaited(_lookupSeries());
                }),
              ],
            ),
            const SizedBox(height: 4),
            Text('Art geschätzt – bitte prüfen.', style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              key: ValueKey('save-folder-$series'),
              initialValue: _options.contains(folder) ? folder : _options.first,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Ordner in der Bibliothek', border: OutlineInputBorder(), isDense: true),
              items: [
                for (final d in _options) DropdownMenuItem(value: d, child: Text(widget.dirs.contains(d) ? d : '$d (wird angelegt)')),
                const DropdownMenuItem(value: _newFolder, child: Text('Neuer Ordner …')),
              ],
              onChanged: (v) => setState(() => folder = v ?? folder),
            ),
            if (folder == _newFolder) _field('Name des neuen Ordners', _newName, key: const Key('save-newfolder')),
            if (!series) ...[
              _field('Titel', _title, key: const Key('save-title')),
              _field('Jahr', _year, key: const Key('save-year'), type: TextInputType.number, helper: 'Produktionsjahr. Ohne Jahr erkennt die Bibliothek keinen Film, deshalb ist es Pflicht.'),
              Row(
                children: [
                  TextButton.icon(key: const Key('save-lookup'), onPressed: _looking ? null : _lookup, icon: _looking ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.search), label: const Text('Jahr suchen')),
                ],
              ),
              if (_lookupNote != null) Text(_lookupNote!, style: TextStyle(fontSize: 12, color: cs.error)),
              if (_hits.isNotEmpty)
                Wrap(
                  spacing: 6,
                  children: [
                    for (final h in _hits)
                      ActionChip(
                        key: Key('save-hit-${h.id}'),
                        label: Text('${h.title} (${h.year})'),
                        onPressed: () => setState(() {
                          _year.text = '${h.year}';
                          _title.text = h.title;
                        }),
                      ),
                  ],
                ),
            ] else ...[
              _field('Jahr der Serie (wenn bekannt)', _seriesYear, key: const Key('save-series-year'), type: TextInputType.number, helper: 'Jahr des ersten Sendestarts, nicht der Staffel.'),
              if (_seriesHits.isNotEmpty)
                Wrap(
                  spacing: 6,
                  children: [
                    for (final h in _seriesHits)
                      ActionChip(label: Text('${h.title} (${h.year})'), onPressed: () => setState(() => _seriesYear.text = '${h.year}')),
                  ],
                ),
              _field('Serienname', _seriesName, key: const Key('save-series-name')),
              Row(
                children: [
                  Expanded(child: _field('Staffel', _season, key: const Key('save-season'), type: TextInputType.number)),
                  const SizedBox(width: 8),
                  Expanded(child: _field('Folge', _episode, key: const Key('save-episode'), type: TextInputType.number)),
                ],
              ),
              _field('Folgentitel', _epTitle, key: const Key('save-eptitle'), helper: g.numbered ? null : 'Keine Folgennummer gefunden: Staffel = Sendejahr, Folge = Monat und Tag der Sendung. Bitte anpassen, wenn du es genauer weißt.'),
            ],
            const SizedBox(height: 12),
            Text('Wird gespeichert als:', style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
            SelectableText(contextMenuBuilder: federContextMenu, _plan.path, key: const Key('save-preview')),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Abbrechen')),
        FilledButton(key: const Key('save-go'), onPressed: (_folderValue.trim().isEmpty && folder == _newFolder) || (!series && _yearValue == null) ? null : () => Navigator.pop(context, _plan), child: const Text('Speichern')),
      ],
    );
  }
}
