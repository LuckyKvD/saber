import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/games/game_sync.dart';
import 'package:saber/data/games/saved_games.dart';

SavedGame g(String id, int ms, {String name = 'Partie'}) => SavedGame(id: id, game: 'ludo', name: name)..updated = DateTime.fromMillisecondsSinceEpoch(ms);

void main() {
  test('neuerer Stand je Partie gewinnt', () {
    final r = GameSync.merge([g('a', 100, name: 'alt')], {}, [(games: [g('a', 200, name: 'neu'), g('b', 50)], del: <String, int>{})]);
    expect(r.games.map((e) => e.id), ['a', 'b']);
    expect(r.games.first.name, 'neu');
  });

  test('Löschung jünger als Stand entfernt die Partie, ältere nicht', () {
    final r = GameSync.merge([g('a', 100), g('b', 300)], {}, [(games: <SavedGame>[], del: {'a': 200, 'b': 200})]);
    expect(r.games.map((e) => e.id), ['b']);
    expect(r.del['a'], 200);
  });

  test('Datei: Hin- und Rückweg, kaputt und neuere Version', () {
    final text = GameSync.encode([g('a', 100)], {'x': 5});
    final p = GameSync.tryParse(text)!;
    expect(p.games.single.id, 'a');
    expect(p.del['x'], 5);
    expect(GameSync.tryParse('kein json'), isNull);
    expect(GameSync.tryParse('{"v":99,"games":[]}'), isNull);
  });
}
