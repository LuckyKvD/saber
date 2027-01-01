import 'dart:math' as math;

import 'package:saber/data/kino/mediathek.dart';
import 'package:saber/data/kino/mediathek_kind.dart';
import 'package:saber/data/kino/tv_ratings.dart';

/// Ein Titel der eigenen Sammlung, soweit er etwas über den Geschmack sagt.
class OwnedTitle {
  const OwnedTitle({required this.title, required this.genres, this.favorite = false, this.myRating = 0, this.watched = false});

  final String title;
  final List<String> genres;
  final bool favorite, watched;

  /// Eigene Bewertung in halben Sternen (1–10), 0 = keine.
  final int myRating;

  /// Wie stark der Titel zählt; schlecht bewertete ziehen ihre Genres nach unten.
  double get weight => 0.25 + (favorite ? 3 : 0) + (watched ? 1 : 0) + (myRating > 0 ? (myRating - 6) / 2 : 0);
}

/// Vorschlag mit dem, was für ihn spricht.
class Recommendation {
  const Recommendation({required this.item, required this.rating, required this.genres, required this.matching, required this.score});

  final MediathekItem item;
  final TvRating rating;

  /// Alle Genres und die davon, die zum Geschmack passen.
  final List<String> genres, matching;
  final double score;
}

/// Empfehlungen aus der Mediathek, vollständig auf dem Gerät berechnet.
abstract class Recommender {
  /// Genre-Nummern von TMDB mit ihren deutschen Namen (Film und Serie).
  static const genreNames = {
    28: 'Action', 12: 'Abenteuer', 16: 'Animation', 35: 'Komödie', 80: 'Krimi', 99: 'Dokumentarfilm', 18: 'Drama',
    10751: 'Familie', 14: 'Fantasy', 36: 'Historie', 27: 'Horror', 10402: 'Musik', 9648: 'Mystery', 10749: 'Liebesfilm',
    878: 'Science Fiction', 10770: 'TV-Film', 53: 'Thriller', 10752: 'Kriegsfilm', 37: 'Western', 10759: 'Action & Adventure',
    10762: 'Kids', 10763: 'News', 10764: 'Reality', 10765: 'Sci-Fi & Fantasy', 10766: 'Soap', 10767: 'Talk', 10768: 'War & Politics',
  };

  /// Fassungen für Hören und Sehen sind derselbe Film.
  static final _variant = RegExp(r'audiodeskription|gebärdensprache|hörfassung|originalversion|\bomu\b|\btrailer\b', caseSensitive: false);

  static String _norm(String s) => s.toLowerCase().replaceAll(RegExp(r'[^a-z0-9äöüß]+'), '');

  /// Vorlieben je Genre, -1 (ungeliebt) bis 1 (Liebling).
  static Map<String, double> taste(Iterable<OwnedTitle> owned) {
    final sum = <String, double>{};
    for (final o in owned) {
      for (final g in o.genres) {
        sum[g] = (sum[g] ?? 0) + o.weight;
      }
    }
    if (sum.isEmpty) return const {};
    final top = sum.values.fold<double>(1, (a, b) => math.max(a, b.abs()));
    return {for (final e in sum.entries) e.key: (e.value / top).clamp(-1.0, 1.0)};
  }

  /// Nur Filme und Serien, jeder Titel einmal, nichts aus der eigenen Sammlung und nichts Gesehenes.
  static List<(MediathekItem, RatingQuery)> candidates(
    Iterable<MediathekItem> items, {
    required Set<String> owned,
    bool Function(MediathekItem)? seen,
  }) {
    final have = {for (final t in owned) _norm(t)};
    final done = <String>{};
    final out = <(MediathekItem, RatingQuery)>[];
    for (final i in items) {
      if (_variant.hasMatch('${i.title} ${i.topic}')) continue;
      final kind = MediathekKind.of(i);
      if (kind != MediathekKind.film && kind != MediathekKind.series) continue;
      final q = TvRatings.queryFor(i);
      if (q == null) continue;
      final key = _norm(q.title);
      if (have.contains(key) || (seen?.call(i) ?? false) || !done.add(key)) continue;
      out.add((i, q));
    }
    return out;
  }

  /// Bewertet nach Vorliebe (bis ±6 Punkte) und TMDB-Wertung; die besten zuerst.
  static List<Recommendation> rank(Iterable<(MediathekItem, TvRating)> rated, Map<String, double> taste, {int max = 25}) {
    final out = <Recommendation>[];
    for (final (item, r) in rated) {
      final genres = [for (final id in r.genres) ?genreNames[id]];
      final likes = genres.isEmpty ? 0.0 : genres.fold<double>(0, (a, g) => a + (taste[g] ?? 0)) / genres.length;
      out.add(Recommendation(
        item: item,
        rating: r,
        genres: genres,
        matching: [for (final g in genres) if ((taste[g] ?? 0) >= 0.25) g],
        score: r.rating + 6 * likes,
      ));
    }
    out.sort((a, b) => b.score.compareTo(a.score));
    return out.take(max).toList();
  }

  /// Auftrag an die KI: nur Genres, Lieblingstitel und die Vorschläge.
  static String aiRequest(Map<String, double> taste, List<String> favorites, List<Recommendation> list) {
    final liked = taste.entries.where((e) => e.value >= 0.25).toList()..sort((a, b) => b.value.compareTo(a.value));
    return [
      'Lieblingsgenres: ${liked.isEmpty ? 'unbekannt' : liked.take(6).map((e) => e.key).join(', ')}',
      'Lieblingstitel: ${favorites.isEmpty ? 'unbekannt' : favorites.take(10).join('; ')}',
      'Vorschläge:',
      for (final r in list) '- ${r.item.title} (${r.genres.join(', ')}; TMDB ${r.rating.rating.toStringAsFixed(1)})',
    ].join('\n');
  }

  static const aiSystem =
      'Du empfiehlst Filme und Serien. Wähle aus den Vorschlägen höchstens fünf, die am besten passen, und begründe jede Wahl in einem kurzen Satz. '
      'Erfinde nichts dazu und empfiehl keine Titel, die nicht in der Liste stehen. Antworte auf Deutsch, ohne Einleitung.';
}
