import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:saber/components/theming/feder_context_menu.dart';
import 'package:saber/data/ai/ai_client.dart';
import 'package:saber/data/kino/kino_library.dart';
import 'package:saber/data/kino/mediathek.dart';
import 'package:saber/data/kino/recommend.dart';
import 'package:saber/data/kino/tv_ratings.dart';
import 'package:saber/data/kino/xmltv_store.dart';
import 'package:saber/pages/kino/kino_player_page.dart';

/// Empfehlungen aus der Mediathek nach dem eigenen Geschmack.
class RecommendPage extends StatefulWidget {
  const RecommendPage({super.key, this.searcher, this.ratings, this.owned, this.tmdbKey});

  /// Für Tests: ersetzen Netz und Sammlung.
  final Future<MediathekResult> Function({String text, int minMinutes, int offset})? searcher;
  final TvRatings? ratings;
  final List<OwnedTitle>? owned;
  final String? tmdbKey;

  @override
  State<RecommendPage> createState() => _RecommendPageState();
}

class _RecommendPageState extends State<RecommendPage> {
  final lib = KinoLibrary.instance;
  var _list = <Recommendation>[];
  var _taste = <String, double>{};
  var _favorites = <String>[];
  var _loading = true;
  var _asking = false;
  String? _note, _ai;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<MediathekResult> _search({String text = '', int minMinutes = 0, int offset = 0}) =>
      widget.searcher?.call(text: text, minMinutes: minMinutes, offset: offset) ?? MediathekApi.search(text: text, minMinutes: minMinutes, offset: offset);

  /// Was die eigene Sammlung über den Geschmack sagt.
  List<OwnedTitle> _library() => [
    for (final e in lib.entries)
      OwnedTitle(
        title: lib.titleOf(e),
        genres: lib.genresOf(e),
        favorite: lib.favorites.contains(e.key),
        myRating: lib.myRating[e.key] ?? 0,
        watched: e.files.any((f) => lib.progressOf(f).watched),
      ),
  ];

  Future<void> _load() async {
    try {
      if (widget.owned == null) await lib.load();
    } on Object {
      // Ohne Speicher bleibt die Sammlung leer.
    }
    final key = widget.tmdbKey ?? lib.tmdbKey;
    if (key.trim().isEmpty) {
      if (mounted) {
        setState(() {
          _loading = false;
          _note = 'Für Empfehlungen braucht Feder den TMDB-Schlüssel (in „Kino“ hinterlegen).';
        });
      }
      return;
    }
    final owned = widget.owned ?? _library();
    final items = <MediathekItem>[];
    var failed = 0;
    // Lange Sendungen (Filme), dazu eine Suche nach Serienfolgen.
    final queries = [
      for (final offset in const [0, MediathekApi.pageSize, 2 * MediathekApi.pageSize]) () => _search(minMinutes: 70, offset: offset),
      () => _search(text: 'Spielfilm', minMinutes: 60),
      () => _search(text: 'Staffel'),
    ];
    for (final q in queries) {
      try {
        items.addAll((await q()).items);
      } on Object {
        failed++;
      }
    }
    // Spielfilme der nächsten Tage aus der eigenen Programmquelle, falls eine eingetragen ist.
    if (widget.searcher == null) {
      try {
        final store = XmltvStore.instance;
        await store.load();
        final program = await store.program();
        final now = DateTime.now();
        items.insertAll(0, [
          for (final s in program.shows)
            if (s.isFilm && s.start.isAfter(now)) s.toItem(program.nameOf(s.channel)),
        ].take(40));
      } on Object {
        // Dann nur die Mediathek.
      }
    }
    final candidates = Recommender.candidates(
      items,
      owned: {for (final o in owned) o.title},
      seen: widget.owned != null ? null : (i) => lib.progressOf(i.toFile()).watched,
    );
    final ratings = widget.ratings ?? TvRatings.instance;
    final rated = await Future.wait([
      for (final (item, q) in candidates) ratings.lookup(q, key).then((r) => r == null ? null : (item, r)),
    ]);
    if (!mounted) return;
    setState(() {
      _taste = Recommender.taste(owned);
      _favorites = [for (final o in owned) if (o.favorite || o.myRating >= 8) o.title];
      _list = Recommender.rank(rated.nonNulls, _taste);
      _loading = false;
      _note = failed == queries.length
          ? 'Die Mediathek ist gerade nicht erreichbar.'
          : _taste.isEmpty
          ? 'Noch keine Vorlieben bekannt: sortiert nur nach Wertung. Favoriten und eigene Sterne in „Kino“ ändern das.'
          : 'Sortiert nach deinen Genres aus „Kino“ und der TMDB-Wertung, berechnet auf diesem Gerät.';
    });
  }

  Future<void> _askAi() async {
    final provider = AiClient.provider;
    final ok = await showDialog<bool>(
      useRootNavigator: false,
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('KI fragen?'),
        content: Text('An ${provider.label} gehen deine Lieblingsgenres, bis zu zehn Lieblingstitel und diese Vorschläge.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Abbrechen')),
          FilledButton(key: const Key('rec-ai-send'), onPressed: () => Navigator.pop(c, true), child: const Text('Senden')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _asking = true);
    String answer;
    try {
      answer = await AiClient.complete(system: Recommender.aiSystem, user: Recommender.aiRequest(_taste, _favorites, _list), area: AiArea.research);
    } on AiException catch (e) {
      answer = e.message;
    }
    if (mounted) {
      setState(() {
        _asking = false;
        _ai = answer;
      });
    }
  }

  static String _when(int seconds) {
    final d = DateTime.fromMillisecondsSinceEpoch(seconds * 1000);
    String t(int n) => n.toString().padLeft(2, '0');
    return '${const ['Mo', 'Di', 'Mi', 'Do', 'Fr', 'Sa', 'So'][d.weekday - 1]} ${d.day}.${d.month}. ${t(d.hour)}:${t(d.minute)}';
  }

  Future<void> _play(MediathekItem i) async {
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => KinoPlayerPage(file: i.toFile(), title: i.title, overview: i.description)));
  }

  @override
  Widget build(BuildContext context) {
    final small = Theme.of(context).textTheme.bodySmall;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Empfehlungen'),
        actions: [
          if (_list.isNotEmpty && AiClient.configured)
            IconButton(key: const Key('rec-ai'), tooltip: 'KI fragen', icon: const Icon(Icons.auto_awesome), onPressed: _asking ? null : _askAi),
        ],
      ),
      body: Column(
        children: [
          if (_loading || _asking) const LinearProgressIndicator(),
          Expanded(
            child: ListView(
              children: [
                if (_note != null)
                  Padding(
                    padding: const EdgeInsets.all(12),
                    child: Text('$_note\nThis product uses the TMDB API but is not endorsed or certified by TMDB.', key: const Key('rec-note'), style: small),
                  ),
                if (_ai != null)
                  Card(
                    margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                    child: Padding(padding: const EdgeInsets.all(12), child: SelectableText(contextMenuBuilder: federContextMenu, _ai!)),
                  ),
                if (!_loading && _list.isEmpty && (widget.tmdbKey ?? lib.tmdbKey).trim().isNotEmpty)
                  const Padding(padding: EdgeInsets.all(24), child: Center(child: Text('Gerade nichts Passendes gefunden.'))),
                for (final r in _list)
                  ListTile(
                    key: Key('rec-${r.item.id}'),
                    onTap: r.item.playable ? () => unawaited(_play(r.item)) : null,
                    title: Text(r.item.title, maxLines: 2, overflow: TextOverflow.ellipsis),
                    subtitle: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(r.item.playable ? r.item.subtitle : 'Im TV: ${_when(r.item.timestamp)} · ${r.item.channel}', maxLines: 1, overflow: TextOverflow.ellipsis),
                        Text([TvRatings.label(r.rating), if (r.matching.isNotEmpty) 'passt: ${r.matching.join(', ')}' else r.genres.join(', ')].join(' · '), style: small),
                      ],
                    ),
                    trailing: !r.item.playable ? null : IconButton(
                      tooltip: MediathekFavs.contains(r.item) ? 'Aus Merkliste entfernen' : 'Merken',
                      icon: Icon(MediathekFavs.contains(r.item) ? Icons.star : Icons.star_border),
                      onPressed: () => setState(() => MediathekFavs.toggle(r.item)),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
