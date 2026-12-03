import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/kino/kino_library.dart';
import 'package:saber/data/kino/kino_parse.dart';
import 'package:saber/data/kino/tmdb.dart';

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
  });

  test('TMDB: bester Treffer nach Titel und Jahr', () {
    const a = TmdbHit(id: 1, isTv: false, title: 'Anon', year: 2018, posterPath: null, overview: '');
    const b = TmdbHit(id: 2, isTv: false, title: 'Anon', year: 1999, posterPath: null, overview: '');
    expect(Tmdb.best([b, a], 'Anon', 2018)!.id, 1);
    expect(Tmdb.best([b, a], 'Anon', null)!.id, 2);
    expect(Tmdb.best(const [], 'x', 2000), isNull);
  });
}
