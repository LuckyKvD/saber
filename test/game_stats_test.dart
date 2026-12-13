import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/games/game_stats.dart';

void main() {
  test('Leere und kaputte Eingaben ergeben leere Werte', () {
    for (final s in [null, '', '   ', 'kein json', '[1,2]', '{"s1": 5, "mau": "x"}']) {
      final g = GameStats.parse(s);
      expect(g.sol1.won, 0);
      expect(g.sol3.bestSeconds, isNull);
      expect(g.mau.streak, 0);
    }
  });

  test('Solitär: Bestwerte gelten je Modus, nur Verbesserungen zählen', () {
    final g = GameStats();
    g.solStarted(1);
    final a = g.solWon(1, seconds: 300, moves: 120);
    expect(a.newBestTime && a.newBestMoves, isTrue);
    final b = g.solWon(1, seconds: 400, moves: 90);
    expect(b.newBestTime, isFalse);
    expect(b.newBestMoves, isTrue);
    expect(g.sol1.bestSeconds, 300);
    expect(g.sol1.bestMoves, 90);
    expect(g.sol1.won, 2);
    expect(g.sol3.won, 0);
    g.solWon(3, seconds: 999, moves: 500);
    expect(g.sol3.bestSeconds, 999);
  });

  test('Mau-Mau: Serie wächst bei Siegen und endet bei einer Niederlage', () {
    final g = GameStats();
    g.mauStarted();
    expect(g.mauWon(12), isTrue);
    expect(g.mauWon(15), isFalse);
    expect(g.mau.streak, 2);
    g.mauLost();
    expect(g.mau.streak, 0);
    expect(g.mau.bestStreak, 2);
    expect(g.mau.fewestTurns, 12);
  });

  test('Speichern und Laden erhält alle Werte', () {
    final g = GameStats()
      ..solStarted(3)
      ..solWon(3, seconds: 61, moves: 77)
      ..mauStarted()
      ..mauWon(9);
    final back = GameStats.parse(g.toJson());
    expect(back.sol3.bestSeconds, 61);
    expect(back.sol3.bestMoves, 77);
    expect(back.sol3.played, 1);
    expect(back.mau.fewestTurns, 9);
    expect(back.mau.bestStreak, 1);
  });

  test('Zeit wird als Minuten und Sekunden gezeigt', () {
    expect(GameStats.formatSeconds(5), '0:05 min');
    expect(GameStats.formatSeconds(125), '2:05 min');
  });
}
