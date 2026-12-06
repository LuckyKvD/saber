import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/kino/kino_library.dart';
import 'package:saber/data/kino/kino_parse.dart';
import 'package:saber/data/kino/kino_player_service.dart';
import 'package:saber/data/kino/tmdb.dart';
import 'package:saber/data/kino/trakt.dart';
import 'package:saber/pages/kino/kino_menu.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('Film: Name (Jahr).mp4', () {
    final n = parseKinoPath('Filme/American Beauty (1999).mp4');
    expect(n.kind, KinoKind.movie);
    expect(n.title, 'American Beauty');
    expect(n.year, 1999);
  });

  test('Film mit Gedankenstrich im Titel', () {
    final n = parseKinoPath('Filme/Amore mio – Niemand ist wie Du (2026).mp4');
    expect(n.kind, KinoKind.movie);
    expect(n.title, 'Amore mio – Niemand ist wie Du');
    expect(n.year, 2026);
  });

  test('Film mit Satzzeichen und Apostroph', () {
    final n = parseKinoPath("Filme/Assassin's Creed (2016).mp4");
    expect(n.title, "Assassin's Creed");
    final a = parseKinoPath('Filme/Aufgelegt! (2000).mp4');
    expect(a.title, 'Aufgelegt!');
  });

  test('Serienfolge nach Kodi-Muster', () {
    final n = parseKinoPath('Serien/Victoria (2016)/Season 01/Victoria (2016) – S01E04 – Ein Prinz wie ein Uhrwerk.mp4');
    expect(n.kind, KinoKind.episode);
    expect(n.title, 'Victoria');
    expect(n.year, 2016);
    expect(n.season, 1);
    expect(n.episode, 4);
    expect(n.episodeTitle, 'Ein Prinz wie ein Uhrwerk');
  });

  test('Serienfolge ohne Serienname im Dateinamen nimmt den Ordner', () {
    final n = parseKinoPath('Serien/Victoria (2016)/Season 02/S02E10.mp4');
    expect(n.title, 'Victoria');
    expect(n.season, 2);
    expect(n.episode, 10);
  });

  test('Ohne Jahr und ohne Folge bleibt unbekannt', () {
    expect(parseKinoPath('Filme/Urlaub.mp4').kind, KinoKind.unknown);
  });

  test('Einträge: Folgen gruppieren, Doppelte nehmen die größere Datei', () {
    KinoFile f(String rel, int size) => KinoFile(rel: rel, uri: 'content://x/$rel', size: size, modified: 1);
    final lib = KinoLibrary.instance;
    lib.files = [
      f('Serien/V (2016)/Season 01/V (2016) – S01E02 – B.mp4', 1),
      f('Serien/V (2016)/Season 01/V (2016) – S01E01 – A.mp4', 1),
      f('Filme/X (2000).mp4', 10),
      f('SaveTV/X (2000).mp4', 20),
    ];
    final e = lib.entries;
    expect(e.length, 2);
    final series = e.firstWhere((x) => x.isSeries);
    expect(series.seasons[1]!.map((x) => x.name.episode), [1, 2]);
    final movie = e.firstWhere((x) => !x.isSeries);
    expect(movie.files.single.rel, 'SaveTV/X (2000).mp4');
  });

  test('Fortschritt: fast zu Ende gilt als gesehen', () {
    expect(KinoProgress.isDone(7000000, 7200000), isTrue);
    expect(KinoProgress.isDone(1000000, 7200000), isFalse);
    expect(KinoProgress.isDone(0, 0), isFalse);
    // kurzes eigenes Video (2 Min.): mitten drin nicht fertig, am Ende schon
    expect(KinoProgress.isDone(30000, 120000), isFalse);
    expect(KinoProgress.isDone(118000, 120000), isTrue);
    // 40-Min.-Folge: die letzten 3 Minuten zählen als Abspann
    expect(KinoProgress.isDone(2300000, 2400000), isTrue);
  });

  test('TMDB: bester Treffer nach Titel und Jahr', () {
    const a = TmdbHit(id: 1, isTv: false, title: 'Anon', year: 2018, posterPath: null, overview: '');
    const b = TmdbHit(id: 2, isTv: false, title: 'Anon', year: 1999, posterPath: null, overview: '');
    expect(Tmdb.best([b, a], 'Anon', 2018)!.id, 1);
    expect(Tmdb.best([b, a], 'Anon', null)!.id, 2);
    expect(Tmdb.best(const [], 'x', 2000), isNull);
  });

  KinoFile kf(String rel, {int size = 1, int mod = 1}) => KinoFile(rel: rel, uri: 'content://x/$rel', size: size, modified: mod);

  test('Eigene Filme: ohne „Name (Jahr)“ automatisch, Umsortieren hat Vorrang', () {
    final lib = KinoLibrary.instance;
    lib.categoryOverride.clear();
    lib.customTitle.clear();
    lib.files = [kf('SaveTV/0815.mp4'), kf('Filme/X (2000).mp4'), kf('Serien/V (2016)/Season 01/V (2016) – S01E01 – A.mp4')];
    KinoEntry find(String t) => lib.entries.firstWhere((e) => e.title == t);
    expect(lib.category(find('0815')), KinoCat.eigene);
    expect(lib.category(find('X')), KinoCat.film);
    expect(lib.category(find('V')), KinoCat.serie);
    lib.categoryOverride[find('0815').key] = KinoCat.film;
    lib.categoryOverride[find('X').key] = KinoCat.eigene;
    expect(lib.inCategory(KinoCat.eigene).map((e) => e.title), ['X']);
    expect(lib.inCategory(KinoCat.film).map((e) => e.title), ['0815']);
    lib.customTitle[find('X').key] = 'Urlaub 2019';
    expect(lib.titleOf(find('X')), 'Urlaub 2019');
    lib.categoryOverride.clear();
    lib.customTitle.clear();
  });

  test('Angefangen: Film mit Position, Serie mit nächster Folge, Fertige nicht', () {
    final lib = KinoLibrary.instance;
    lib.progress.clear();
    lib.files = [
      kf('Filme/A (2000).mp4'),
      kf('Filme/B (2001).mp4'),
      kf('S/V (2016)/Season 01/V (2016) – S01E01 – a.mp4'),
      kf('S/V (2016)/Season 01/V (2016) – S01E02 – b.mp4'),
      kf('S/V (2016)/Season 01/V (2016) – S01E03 – c.mp4'),
    ];
    lib.progress['Filme/A (2000).mp4'] = const KinoProgress(posMs: 60000, durMs: 600000, ts: 5);
    lib.progress['Filme/B (2001).mp4'] = const KinoProgress(watched: true, ts: 6);
    lib.progress['S/V (2016)/Season 01/V (2016) – S01E01 – a.mp4'] = const KinoProgress(watched: true, ts: 9);
    final s = lib.started;
    expect(s.map((x) => x.entry.title), ['V', 'A']);
    expect(s.first.file.name.episode, 2);
    expect(s.first.posMs, 0);
    expect(s.last.fraction, closeTo(0.1, 0.001));
    lib.progress['S/V (2016)/Season 01/V (2016) – S01E02 – b.mp4'] = const KinoProgress(posMs: 1000, durMs: 100000, ts: 10);
    expect(lib.started.first.file.name.episode, 2);
    expect(lib.started.first.posMs, 1000);
    lib.progress.clear();
    expect(lib.started, isEmpty);
  });

  test('Trakt: JSON für Film und Folge über TMDB-Nummern', () {
    final at = DateTime.utc(2026, 12, 4, 20, 15);
    final m = Trakt.movieBody(603, at);
    expect(((m['movies']! as List).single as Map)['ids'], {'tmdb': 603});
    expect(((m['movies']! as List).single as Map)['watched_at'], '2026-12-04T20:15:00.000Z');
    final e = Trakt.episodeBody(1399, 2, 5, at);
    final show = (e['shows']! as List).single as Map;
    expect(show['ids'], {'tmdb': 1399});
    final season = (show['seasons']! as List).single as Map;
    expect(season['number'], 2);
    expect(((season['episodes']! as List).single as Map)['number'], 5);
  });

  test('Mini-Player: Größen wechseln, nächste Folge aus der Warteschlange', () {
    final svc = KinoPlayerService.instance;
    expect(svc.active, isFalse);
    expect(svc.miniWidth, 240);
    svc.cycleMiniSize();
    expect(svc.miniWidth, 340);
    svc.cycleMiniSize();
    expect(svc.miniWidth, 460);
    svc.cycleMiniSize();
    expect(svc.miniWidth, 240);
    final a = kf('S/V (2016)/Season 01/V (2016) – S01E01 – a.mp4');
    final b = kf('S/V (2016)/Season 01/V (2016) – S01E02 – b.mp4');
    svc.queue = [a, b];
    svc.file = a;
    expect(svc.nextFile!.rel, b.rel);
    svc.file = b;
    expect(svc.nextFile, isNull);
    svc.file = null;
    svc.queue = const [];
  });

  test('Trakt: PKCE-Challenge nach RFC 7636 und Verifier-Form', () {
    expect(Trakt.challenge('dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk'), 'E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM');
    final v = Trakt.newVerifier();
    expect(v.length, inInclusiveRange(43, 128));
    expect(RegExp(r'^[A-Za-z0-9\-._~]+$').hasMatch(v), isTrue);
  });

  test('Eigene Bewertung und Genres: Sortierung, Zählung, Gruppe, Sterne', () {
    final lib = KinoLibrary.instance;
    lib.progress.clear();
    lib.myRating.clear();
    lib.customGenres.clear();
    lib.files = [kf('Filme/A (2000).mp4'), kf('Filme/B (2001).mp4'), kf('Filme/C (2002).mp4')];
    final es = {for (final e in lib.entries) e.title: e};
    final a = es['A']!, b = es['B']!, c = es['C']!;
    lib.meta[a.key] = const KinoMeta(tmdbId: 1, isTv: false, title: 'A', genres: ['Komödie', 'Drama']);
    lib.meta[b.key] = const KinoMeta(tmdbId: 2, isTv: false, title: 'B', genres: ['Action']);
    expect(lib.genresOf(c), isEmpty);
    expect(lib.mainGenre(c), KinoLibrary.noGenre);
    expect(lib.mainGenre(a), 'Komödie');
    expect(lib.genreCounts(lib.entries), {'Action': 1, 'Drama': 1, 'Komödie': 1});
    expect(lib.sorted(lib.entries, KinoSort.genre).map((x) => x.title), ['B', 'A', 'C']);
    lib.myRating[a.key] = 7;
    lib.myRating[c.key] = 9;
    expect(lib.sorted(lib.entries, KinoSort.myRating).map((x) => x.title), ['C', 'A', 'B']);
    lib.customGenres[c.key] = ['Action'];
    expect(lib.genreCounts(lib.entries)['Action'], 2);
    expect(lib.sorted(lib.entries, KinoSort.genre).map((x) => x.title), ['B', 'C', 'A']);
    expect(KinoStars.label(9), '4,5');
    expect(KinoStars.label(10), '5');
    expect(KinoStars.iconFor(9, 5), Icons.star_half);
    expect(KinoStars.iconFor(9, 4), Icons.star);
    expect(KinoStars.iconFor(0, 1), Icons.star_border);
    lib.myRating.clear();
    lib.customGenres.clear();
    lib.meta.clear();
  });

  test('Fortschrittsbalken: Film, Serie, fertig; Land: Sortierung, Zählung, JSON', () {
    final lib = KinoLibrary.instance;
    lib.progress.clear();
    lib.meta.clear();
    lib.files = [
      kf('Filme/A (2000).mp4'),
      kf('Filme/B (2001).mp4'),
      kf('Serien/V (2016)/Season 01/V (2016) – S01E01 – x.mp4'),
      kf('Serien/V (2016)/Season 01/V (2016) – S01E02 – x.mp4'),
      kf('Serien/V (2016)/Season 01/V (2016) – S01E03 – x.mp4'),
      kf('Serien/V (2016)/Season 01/V (2016) – S01E04 – x.mp4'),
    ];
    final film = lib.entries.firstWhere((e) => e.title == 'A');
    final b = lib.entries.firstWhere((e) => e.title == 'B');
    final serie = lib.entries.firstWhere((e) => e.isSeries);
    expect(lib.progressFraction(film), isNull);
    lib.progress[film.files.first.rel] = const KinoProgress(posMs: 30, durMs: 120, ts: 1);
    expect(lib.progressFraction(film), 0.25);
    lib.progress[film.files.first.rel] = const KinoProgress(watched: true, ts: 2);
    expect(lib.progressFraction(film), isNull);
    expect(lib.progressFraction(serie), isNull);
    lib.progress[serie.files[0].rel] = const KinoProgress(watched: true, ts: 1);
    lib.progress[serie.files[1].rel] = const KinoProgress(posMs: 50, durMs: 100, ts: 2);
    expect(lib.progressFraction(serie), closeTo(1.5 / 4, 1e-9));
    expect(lib.progressLabel(serie), '1 von 4 Folgen · 38 %');
    lib.progress[film.files.first.rel] = const KinoProgress(posMs: 30 * 60000, durMs: 90 * 60000, ts: 3);
    expect(lib.progressLabel(film), '30 von 90 Min. · 33 %');
    lib.progress[film.files.first.rel] = const KinoProgress(watched: true, ts: 2);

    lib.meta[film.key] = const KinoMeta(tmdbId: 1, isTv: false, title: 'A', countries: ['Frankreich', 'Italien']);
    lib.meta[b.key] = const KinoMeta(tmdbId: 2, isTv: false, title: 'B', countries: ['Deutschland']);
    expect(lib.mainCountry(film), 'Frankreich');
    expect(lib.mainCountry(serie), KinoLibrary.noCountry);
    expect(lib.countryCounts(lib.entries), {'Deutschland': 1, 'Frankreich': 1, 'Italien': 1});
    expect(lib.sorted(lib.entries, KinoSort.country).map((x) => x.title).take(2), ['B', 'A']);
    final back = KinoMeta.fromJson(lib.meta[film.key]!.toJson());
    expect(back.countries, ['Frankreich', 'Italien']);
    expect(Tmdb.countriesFrom({'production_countries': [{'iso_3166_1': 'DE', 'name': 'Deutschland'}]}), ['Deutschland']);
    expect(Tmdb.countriesFrom({'production_countries': [], 'origin_country': ['US']}), ['US']);
    lib.progress.clear();
    lib.meta.clear();
  });
}
