import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/flavor_config.dart';
import 'package:saber/data/kino/mediathek.dart';
import 'package:saber/data/kino/recommend.dart';
import 'package:saber/data/kino/tmdb.dart';
import 'package:saber/data/kino/tv_ratings.dart';
import 'package:saber/pages/kino/recommend_page.dart';

MediathekItem film(String id, String title) =>
    MediathekItem(id: id, channel: 'ZDF', topic: 'Spielfilm', title: title, duration: 95 * 60, url: 'https://example.org/$id.mp4');

TvRatings ratings() => TvRatings(
  search: (title, {required bool tv}) async => [
    TmdbHit(id: 1, isTv: tv, title: title, year: 2001, posterPath: null, overview: '', rating: title == 'Der Mord' ? 6 : 8, votes: 50, genreIds: title == 'Der Mord' ? const [80] : const [35]),
  ],
);

const owned = [
  OwnedTitle(title: 'Alter Krimi', genres: ['Krimi'], favorite: true),
  OwnedTitle(title: 'Schlechte Posse', genres: ['Komödie'], myRating: 2),
];

void main() {
  setUpAll(FlavorConfig.setupFromEnvironment);

  test('Geschmack: Favoriten heben, schlecht Bewertetes senkt', () {
    final t = Recommender.taste(owned);
    expect(t['Krimi'], 1);
    expect(t['Komödie'], lessThan(0));
  });

  test('Vorschläge: ohne Doppelte, ohne eigene Titel und Hörfassungen', () {
    final c = Recommender.candidates(
      [film('a', 'Der Mord'), film('b', 'Der Mord (Audiodeskription)'), film('c', 'Der Mord'), film('d', 'Alter Krimi')],
      owned: {'Alter Krimi'},
    );
    expect([for (final (i, _) in c) i.id], ['a']);
  });

  testWidgets('Seite: das Lieblingsgenre steht vor der höheren Wertung', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: RecommendPage(
        tmdbKey: 'test',
        owned: owned,
        ratings: ratings(),
        searcher: ({String text = '', int minMinutes = 0, int offset = 0}) async =>
            MediathekResult([film('a', 'Die Posse'), film('b', 'Der Mord')], 2),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.textContaining('passt: Krimi'), findsOneWidget);
    expect(tester.getCenter(find.byKey(const Key('rec-b'))).dy, lessThan(tester.getCenter(find.byKey(const Key('rec-a'))).dy));
  });
}
