import 'dart:convert';

import 'package:http/http.dart' as http;

/// Treffer der TMDB-Suche (Film oder Serie).
class TmdbHit {
  const TmdbHit({required this.id, required this.isTv, required this.title, required this.year, required this.posterPath, required this.overview, this.rating = 0, this.votes = 0, this.genreIds = const []});

  final int id;
  final bool isTv;
  final String title;
  final int? year;
  final String? posterPath;
  final String overview;

  /// Wertung von 0 bis 10 und Zahl der Stimmen.
  final double rating;
  final int votes;

  /// Genre-Nummern, wie die Suche sie liefert.
  final List<int> genreIds;
}

/// Gespeicherte Metadaten eines Films oder einer Serie.
class KinoMeta {
  const KinoMeta({
    required this.tmdbId,
    required this.isTv,
    required this.title,
    this.originalTitle = '',
    this.year,
    this.overview = '',
    this.genres = const [],
    this.runtime = 0,
    this.rating = 0,
    this.posterPath,
    this.seasons = 0,
    this.countries = const [],
  });

  final int tmdbId;
  final bool isTv;
  final String title;
  final String originalTitle;
  final int? year;
  final String overview;
  final List<String> genres;
  final int runtime;
  final double rating;
  final String? posterPath;
  final int seasons;

  /// Produktionsländer (deutsche Namen von TMDB), das erste zählt als Herkunftsland.
  final List<String> countries;

  Map<String, Object?> toJson() => {
    'id': tmdbId,
    'tv': isTv,
    'title': title,
    'orig': originalTitle,
    'year': year,
    'overview': overview,
    'genres': genres,
    'runtime': runtime,
    'rating': rating,
    'poster': posterPath,
    'seasons': seasons,
    'countries': countries,
  };

  static KinoMeta fromJson(Map<String, Object?> j) => KinoMeta(
    tmdbId: (j['id']! as num).toInt(),
    isTv: (j['tv'] as bool?) ?? false,
    title: (j['title'] as String?) ?? '',
    originalTitle: (j['orig'] as String?) ?? '',
    year: (j['year'] as num?)?.toInt(),
    overview: (j['overview'] as String?) ?? '',
    genres: [for (final g in (j['genres'] as List?) ?? const []) g as String],
    runtime: ((j['runtime'] as num?) ?? 0).toInt(),
    rating: ((j['rating'] as num?) ?? 0).toDouble(),
    posterPath: j['poster'] as String?,
    seasons: ((j['seasons'] as num?) ?? 0).toInt(),
    countries: [for (final c in (j['countries'] as List?) ?? const []) c as String],
  );
}

/// Schmaler TMDB-Client (API v3). Ein Schlüssel mit mehr als 40 Zeichen gilt als
/// v4-Zugriffstoken (Bearer), sonst als v3-Schlüssel (`api_key`).
class Tmdb {
  Tmdb(this.key, {http.Client? client}) : _client = client ?? http.Client();

  final String key;
  final http.Client _client;

  static const _host = 'api.themoviedb.org';
  static const imageBase = 'https://image.tmdb.org/t/p/w342';

  bool get _bearer => key.trim().length > 40;

  Future<Map<String, Object?>> _get(String path, [Map<String, String> q = const {}]) async {
    final params = {...q, 'language': 'de-DE', if (!_bearer) 'api_key': key.trim()};
    final r = await _client
        .get(
          Uri.https(_host, '/3/$path', params),
          headers: _bearer ? {'Authorization': 'Bearer ${key.trim()}'} : const {},
        )
        .timeout(const Duration(seconds: 20));
    if (r.statusCode == 401) throw const TmdbException('TMDB: Schlüssel ungültig (401).');
    if (r.statusCode == 429) throw const TmdbException('TMDB: zu viele Anfragen (429), später erneut.');
    if (r.statusCode != 200) throw TmdbException('TMDB: Fehler ${r.statusCode}.');
    return (jsonDecode(utf8.decode(r.bodyBytes)) as Map).cast<String, Object?>();
  }

  static int? _year(Object? date) {
    final s = date as String?;
    if (s == null || s.length < 4) return null;
    return int.tryParse(s.substring(0, 4));
  }

  Future<List<TmdbHit>> search(String title, {int? year, required bool tv}) async {
    final j = await _get('search/${tv ? 'tv' : 'movie'}', {'query': title});
    return [
      for (final e in (j['results'] as List? ?? const []))
        TmdbHit(
          id: ((e as Map)['id'] as num).toInt(),
          isTv: tv,
          title: ((tv ? e['name'] : e['title']) as String?) ?? '',
          year: _year(tv ? e['first_air_date'] : e['release_date']),
          posterPath: e['poster_path'] as String?,
          overview: (e['overview'] as String?) ?? '',
          rating: ((e['vote_average'] as num?) ?? 0).toDouble(),
          votes: ((e['vote_count'] as num?) ?? 0).toInt(),
          genreIds: [for (final g in (e['genre_ids'] as List? ?? const [])) (g as num).toInt()],
        ),
    ];
  }

  /// Bester Treffer: Titel gleich und Jahr passt (±1), sonst erster mit passendem Jahr, sonst erster.
  static TmdbHit? best(List<TmdbHit> hits, String title, int? year) {
    if (hits.isEmpty) return null;
    final t = title.toLowerCase();
    bool yearOk(TmdbHit h) => year == null || h.year == null || (h.year! - year).abs() <= 1;
    for (final h in hits) {
      if (h.title.toLowerCase() == t && yearOk(h)) return h;
    }
    for (final h in hits) {
      if (yearOk(h) && year != null && h.year != null) return h;
    }
    return hits.first;
  }

  /// Produktionsländer aus der Detailantwort; bei Serien notfalls die Ursprungsländer (Codes).
  static List<String> countriesFrom(Map<String, Object?> j) {
    final out = <String>[
      for (final c in (j['production_countries'] as List? ?? const []))
        if (c is Map && ((c['name'] as String?) ?? (c['iso_3166_1'] as String?) ?? '').isNotEmpty) ((c['name'] as String?) ?? c['iso_3166_1'] as String),
    ];
    if (out.isEmpty) {
      for (final c in (j['origin_country'] as List? ?? const [])) {
        if (c is String && c.isNotEmpty) out.add(c);
      }
    }
    return out;
  }

  Future<KinoMeta> details(int id, {required bool tv}) async {
    final j = await _get('${tv ? 'tv' : 'movie'}/$id');
    return KinoMeta(
      tmdbId: id,
      isTv: tv,
      title: ((tv ? j['name'] : j['title']) as String?) ?? '',
      originalTitle: ((tv ? j['original_name'] : j['original_title']) as String?) ?? '',
      year: _year(tv ? j['first_air_date'] : j['release_date']),
      overview: (j['overview'] as String?) ?? '',
      genres: [for (final g in (j['genres'] as List? ?? const [])) (g as Map)['name'] as String],
      runtime: tv
          ? (((j['episode_run_time'] as List?)?.isNotEmpty ?? false) ? ((j['episode_run_time'] as List).first as num).toInt() : 0)
          : ((j['runtime'] as num?) ?? 0).toInt(),
      rating: ((j['vote_average'] as num?) ?? 0).toDouble(),
      posterPath: j['poster_path'] as String?,
      seasons: tv ? ((j['number_of_seasons'] as num?) ?? 0).toInt() : 0,
      countries: countriesFrom(j),
    );
  }

  Future<List<int>?> poster(String path) async {
    final r = await _client.get(Uri.parse('$imageBase$path')).timeout(const Duration(seconds: 30));
    return r.statusCode == 200 ? r.bodyBytes : null;
  }
}

class TmdbException implements Exception {
  const TmdbException(this.message);
  final String message;
  @override
  String toString() => message;
}
