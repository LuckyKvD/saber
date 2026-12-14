import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/flavor_config.dart';
import 'package:saber/data/games/saved_games.dart';
import 'package:saber/data/prefs.dart';

void main() {
  setUpAll(FlavorConfig.setupFromEnvironment);
  setUp(() => stows.savedGames.value = '');

  test('Partien merken, Letzte finden, Reihenfolge, Löschen', () {
    expect(SavedGames.all(), isEmpty);
    expect(SavedGames.last('schach'), isNull);
    SavedGames.upsert(SavedGame(id: 'a', game: 'schach', name: 'Eins', moves: ['e2e4']));
    SavedGames.upsert(SavedGame(id: 'b', game: 'dame', name: 'Zwei', mode: 'table', p1: 'Anna', p2: 'Ben'));
    expect(SavedGames.all().length, 2);
    expect(SavedGames.all(game: 'schach').single.name, 'Eins');
    expect(SavedGames.last('schach')!.id, 'a');
    expect(SavedGames.last('dame')!.p2, 'Ben');
    // Ändern ersetzt den Eintrag, legt keinen zweiten an.
    final a = SavedGames.byId('a')!..moves = ['e2e4', 'e7e5'];
    SavedGames.upsert(a);
    expect(SavedGames.all().length, 2);
    expect(SavedGames.byId('a')!.moves.length, 2);
    SavedGames.remove('a');
    expect(SavedGames.byId('a'), isNull);
    expect(SavedGames.last('schach'), isNull);
  });

  test('Kaputte Daten und Zusatzstand (Ludo) bleiben ungefährlich', () {
    stows.savedGames.value = '{kaputt';
    expect(SavedGames.all(), isEmpty);
    SavedGames.upsert(SavedGame(id: 'l', game: 'ludo', name: 'Ludo', extra: {'pos': [1, 2, 3]}, result: 'Anna gewinnt'));
    final l = SavedGames.last('ludo')!;
    expect(l.extra!['pos'], [1, 2, 3]);
    expect(l.finished, isTrue);
  });

  test('Mehr als 40 Partien: die ältesten fallen weg', () {
    for (var i = 0; i < 45; i++) {
      SavedGames.upsert(SavedGame(id: 'g$i', game: 'dame', name: 'P$i'));
    }
    expect(SavedGames.all().length, SavedGames.maxGames);
    expect(SavedGames.byId('g44'), isNotNull);
    expect(SavedGames.byId('g0'), isNull);
  });
}
