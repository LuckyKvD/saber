import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/games/game_voice.dart';
import 'package:saber/data/games/skat.dart';

void main() {
  group('Ramsch: Vorhand wird immer gefragt', () {
    SkatGame fresh() => SkatGame.deal(Random(3), ['A B', 'C D', 'E F'], dealer: 2, ramschEnabled: true);

    test('beide passen sofort: erst fragt das Spiel Vorhand, kein sofortiger Ramsch', () {
      final g = fresh();
      g.passCall();
      g.passCall();
      expect(g.phase, SkatPhase.bidding);
      expect(g.forced, isTrue);
      expect(g.ramsch, isFalse);
      expect(g.actor, g.forehand);
    });

    test('Vorhand passt: jetzt Ramsch', () {
      final g = fresh();
      g.passCall();
      g.passCall();
      g.forcedPass();
      expect(g.ramsch, isTrue);
      expect(g.passedOut, isFalse);
      expect(g.phase, SkatPhase.play);
      expect(g.forced, isFalse);
    });

    test('Vorhand spielt mit 18: normales Spiel statt Ramsch', () {
      final g = fresh();
      g.passCall();
      g.passCall();
      g.forcedPlay();
      expect(g.ramsch, isFalse);
      expect(g.declarer, g.forehand);
      expect(g.bid, 18);
    });

    test('ohne Ramsch bleibt Einpassen', () {
      final g = SkatGame.deal(Random(3), ['A', 'B', 'C'], dealer: 2);
      g.passCall();
      g.passCall();
      g.forcedPass();
      expect(g.passedOut, isTrue);
      expect(g.ramsch, isFalse);
    });

    test('gespeicherter Stand mit offener Frage bleibt erhalten', () {
      final g = fresh();
      g.passCall();
      g.passCall();
      final back = SkatGame.fromJson(g.toJson())!;
      expect(back.forced, isTrue);
      expect(back.ramschEnabled, isTrue);
      back.forcedPass();
      expect(back.ramsch, isTrue);
    });
  });

  group('Sprachausgabe', () {
    const names = ['Anna Muster', 'Bert', 'Cora'];

    test('Zeilen werden zu gesprochenen Sätzen', () {
      expect(GameVoice.skatLine('Bert: 18', names), 'Bert sagt 18');
      expect(GameVoice.skatLine('Anna Muster: 24', names), 'Anna sagt 24');
      expect(GameVoice.skatLine('Cora: ja', names), 'Cora: Ja');
      expect(GameVoice.skatLine('Cora: weg', names), 'Cora passt');
      expect(GameVoice.skatLine('Bert: Kontra!', names), 'Bert: Kontra!');
      expect(GameVoice.skatLine('Bert spielt Grand', names), 'Bert spielt Grand');
      expect(GameVoice.skatLine('Spiel beendet', names), isNull);
    });

    test('alle Reizwerte werden angesagt, nicht nur 18 bis 24', () {
      for (final v in [18, 20, 22, 23, 24, 27, 30, 33, 35, 36, 40, 44, 45, 48, 50, 59, 60]) {
        expect(GameVoice.skatLine('Bert: $v', names), 'Bert sagt $v');
      }
    });

    test('Sitz des Sprechers aus der Zeile', () {
      expect(GameVoice.skatSeat('Bert: 20', names), 1);
      expect(GameVoice.skatSeat('Anna Muster spielt mit 18', names), 0);
      expect(GameVoice.skatSeat('Eingepasst', names), -1);
    });

    test('Sprüche: nie bei Chance 0, immer bei 1, unbekanntes Ereignis nichts', () {
      expect(GameVoice.skatQuip('grand', Random(1), chance: 0), isNull);
      expect(GameVoice.skatQuip('grand', Random(1), chance: 1), isNotNull);
      expect(GameVoice.skatQuip('gibtsnicht', Random(1), chance: 1), isNull);
    });

    test('speak ruft die Synthese mit Tonhöhe je Sitz, Fehler sind egal', () async {
      final calls = <Map<String, Object?>>[];
      GameVoice.invoke = (m, a) async {
        calls.add({'m': m, ...a});
        return true;
      };
      await GameVoice.speak('Hallo', seat: 1);
      await GameVoice.speak('  ');
      expect(calls.length, 1);
      expect(calls.single['pitch'], GameVoice.pitches[1]);
      GameVoice.invoke = (m, a) async => throw PlatformException(code: 'x');
      await GameVoice.speak('Hallo');
    });
  });
}

class PlatformException implements Exception {
  PlatformException({required this.code});
  final String code;
}
