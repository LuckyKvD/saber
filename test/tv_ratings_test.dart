import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/kino/mediathek.dart';
import 'package:saber/data/kino/tmdb.dart';
import 'package:saber/data/kino/tv_ratings.dart';

TmdbHit hit(String title, {double rating = 7.2, int votes = 100}) =>
    TmdbHit(id: 1, isTv: false, title: title, year: 2001, posterPath: null, overview: '', rating: rating, votes: votes);

void main() {
  test('Suchbegriff: Zusätze fallen weg, Nachrichten werden nicht gesucht', () {
    expect(TvRatings.clean('Spielfilm: Der Leuchtturm (2019)'), 'Der Leuchtturm');
    const film = MediathekItem(id: 'a', channel: 'ZDF', topic: 'Spielfilm', title: 'Der Leuchtturm (2019)', duration: 95 * 60);
    expect(TvRatings.queryFor(film), (title: 'Der Leuchtturm', tv: false));
    const news = MediathekItem(id: 'b', channel: 'ARD', topic: 'tagesschau', title: 'tagesschau 20:00 Uhr', duration: 900);
    expect(TvRatings.queryFor(news), isNull);
  });

  test('Wertung nur bei gleichem Titel und genug Stimmen', () {
    const q = (title: 'Der Leuchtturm', tv: false);
    expect(TvRatings.pick([hit('Der Turm')], q), isNull);
    expect(TvRatings.pick([hit('Der Leuchtturm', votes: 3)], q), isNull);
    final r = TvRatings.pick([hit('Der Leuchtturm', rating: 5, votes: 20), hit('Der Leuchtturm')], q)!;
    expect(r.votes, 100);
    expect(TvRatings.label(r), '★ 7,2 TMDB');
  });

  test('Dieselbe Sendung wird nur einmal gefragt', () async {
    var calls = 0;
    final ratings = TvRatings(
      search: (title, {required bool tv}) async {
        calls++;
        return [hit('Der Leuchtturm')];
      },
    );
    const q = (title: 'Der Leuchtturm', tv: false);
    final both = await Future.wait([ratings.lookup(q, ''), ratings.lookup(q, '')]);
    expect(both.map((r) => r?.rating), [7.2, 7.2]);
    await ratings.lookup(q, '');
    expect(calls, 1);
  });
}
