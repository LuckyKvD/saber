import 'dart:async';

import 'package:saber/data/kino/mediathek.dart';
import 'package:saber/data/kino/mediathek_kind.dart';
import 'package:saber/data/kino/tmdb.dart';

/// Was bei TMDB zu einem Beitrag gesucht wird.
typedef RatingQuery = ({String title, bool tv});

/// Wertung eines Films oder einer Serie.
typedef TvRating = ({double rating, int votes, bool tv, List<int> genres});

/// Wertungen zu Filmen und Serien aus Mediathek und Live-TV. Eine falsche Wertung wäre schlechter als
/// keine: Es zählt nur ein Treffer mit gleichem Titel und genug Stimmen.
class TvRatings {
  TvRatings({this.search});

  static final instance = TvRatings();

  static const minVotes = 10;

  /// Für Tests: ersetzt die Netzabfrage.
  Future<List<TmdbHit>> Function(String title, {required bool tv})? search;

  final _known = <String, TvRating?>{};
  final _running = <String, Future<TvRating?>>{};
  final _waiting = <Completer<void>>[];
  var _active = 0;

  /// Titel ohne Zusätze wie „(2019)“, „(S02/E03)“ oder „Spielfilm:“.
  static String clean(String s) => s
      .replaceAll(RegExp(r'\([^)]*\)|\[[^\]]*\]'), ' ')
      .replaceFirst(RegExp(r'^\s*(spielfilm|fernsehfilm|film)\s*[:\-–|]\s*', caseSensitive: false), '')
      .split('|')
      .first
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();

  static String _norm(String s) => s.toLowerCase().replaceAll(RegExp(r'[^a-z0-9äöüß]+'), '');

  /// Nur Spielfilme (nach Titel) und Serien (nach Name der Sendung); alles andere bekommt keine Wertung.
  static RatingQuery? queryFor(MediathekItem i) {
    final (raw, tv) = switch (MediathekKind.of(i)) {
      MediathekKind.film => (i.title, false),
      MediathekKind.series => (i.topic.isEmpty ? i.title : i.topic, true),
      _ => ('', false),
    };
    final title = clean(raw);
    return title.length < 2 ? null : (title: title, tv: tv);
  }

  /// Treffer mit gleichem Titel und den meisten Stimmen.
  static TvRating? pick(List<TmdbHit> hits, RatingQuery q) {
    final t = _norm(q.title);
    TmdbHit? best;
    for (final h in hits) {
      if (_norm(h.title) != t || h.votes < minVotes || h.rating <= 0) continue;
      if (best == null || h.votes > best.votes) best = h;
    }
    return best == null ? null : (rating: best.rating, votes: best.votes, tv: q.tv, genres: best.genreIds);
  }

  /// Wertung zu [q] mit dem TMDB-Schlüssel [key]; merkt sich das Ergebnis bis zum Neustart.
  Future<TvRating?> lookup(RatingQuery q, String key) {
    final id = '${q.tv}:${_norm(q.title)}';
    if (_known.containsKey(id)) return Future.value(_known[id]);
    if (search == null && key.trim().isEmpty) return Future.value();
    return _running[id] ??= _fetch(id, q, key);
  }

  Future<TvRating?> _fetch(String id, RatingQuery q, String key) async {
    // Höchstens drei Abfragen zugleich.
    while (_active >= 3) {
      final turn = Completer<void>();
      _waiting.add(turn);
      await turn.future;
    }
    _active++;
    try {
      final hits = await (search?.call(q.title, tv: q.tv) ?? Tmdb(key).search(q.title, tv: q.tv));
      return _known[id] = pick(hits, q);
    } on Object {
      // Ohne Netz oder bei abgelehntem Schlüssel bleibt die Zeile ohne Wertung; später erneut.
      return null;
    } finally {
      _active--;
      if (_waiting.isNotEmpty) _waiting.removeAt(0).complete();
      unawaited(_running.remove(id));
    }
  }

  static String label(TvRating r) => '★ ${r.rating.toStringAsFixed(1).replaceAll('.', ',')} TMDB${r.tv ? ' (Serie)' : ''}';
}
