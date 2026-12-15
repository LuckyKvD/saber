import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/flavor_config.dart';
import 'package:saber/data/games/computer_names.dart';
import 'package:saber/data/games/game_stats.dart';
import 'package:saber/data/games/saved_games.dart';
import 'package:saber/data/games/schebulon.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/pages/games/schebulon_page.dart';

void phone(WidgetTester t) {
  t.view.physicalSize = const Size(412 * 3, 2400);
  t.view.devicePixelRatio = 3;
  addTearDown(t.view.reset);
}

/// Spielt eine ganze Partie nur mit der Computerlogik.
Schebulon playAll(int players, int level, int seed) {
  final g = Schebulon([for (var i = 0; i < players; i++) 'P$i'], seed: seed, level: level);
  var guard = 0;
  while (!g.over && guard++ < 1000) {
    g.roll();
    while (g.rollsLeft > 0) {
      final h = g.aiHold();
      if (h.every((e) => e)) break;
      g.held = h;
      if (!g.canRoll) break;
      g.roll();
    }
    g.choose(g.aiChoose());
  }
  return g;
}

void main() {
  setUpAll(FlavorConfig.setupFromEnvironment);
  setUp(() => stows.savedGames.value = '');

  group('Punkte', () {
    test('Obere Felder zählen nur die jeweilige Augenzahl', () {
      expect(Schebulon.scoreFor(0, [1, 1, 2, 3, 1]), 3);
      expect(Schebulon.scoreFor(5, [6, 6, 2, 3, 6]), 18);
      expect(Schebulon.scoreFor(2, [1, 2, 4, 5, 6]), 0);
    });

    test('Päsche, Full House und Schebulon', () {
      expect(Schebulon.scoreFor(6, [3, 3, 3, 1, 2]), 12);
      expect(Schebulon.scoreFor(6, [3, 3, 1, 1, 2]), 0);
      expect(Schebulon.scoreFor(7, [4, 4, 4, 4, 2]), 18);
      expect(Schebulon.scoreFor(7, [4, 4, 4, 1, 2]), 0);
      expect(Schebulon.scoreFor(8, [2, 2, 5, 5, 5]), 25);
      expect(Schebulon.scoreFor(8, [3, 3, 3, 3, 3]), 0);
      expect(Schebulon.scoreFor(11, [3, 3, 3, 3, 3]), 50);
      expect(Schebulon.scoreFor(11, [3, 3, 3, 3, 4]), 0);
      expect(Schebulon.scoreFor(6, [3, 3, 3, 3, 3]), 15);
    });

    test('Straßen', () {
      expect(Schebulon.scoreFor(9, [1, 2, 3, 4, 6]), 30);
      expect(Schebulon.scoreFor(9, [2, 3, 3, 4, 5]), 30);
      expect(Schebulon.scoreFor(9, [1, 2, 3, 5, 6]), 0);
      expect(Schebulon.scoreFor(10, [2, 3, 4, 5, 6]), 40);
      expect(Schebulon.scoreFor(10, [1, 2, 3, 4, 4]), 0);
      expect(Schebulon.scoreFor(12, [1, 2, 3, 4, 4]), 14);
    });

    test('Bonus ab 63 in den oberen Feldern', () {
      final g = Schebulon(['A', 'B'], seed: 1);
      for (var c = 0; c < 6; c++) {
        g.scores[0][c] = (c + 1) * 3; // 3+6+9+12+15+18 = 63
        g.scores[1][c] = (c + 1) * 3 - 1;
      }
      expect(g.upper(0), 63);
      expect(g.bonus(0), 35);
      expect(g.total(0), 98);
      expect(g.bonus(1), 0);
    });
  });

  group('Ablauf', () {
    test('Drei Würfe, Halten wirkt, Eintragen gibt das Wort weiter', () {
      final g = Schebulon(['A', 'B'], seed: 4);
      expect(g.canHold, isFalse);
      g.roll();
      expect(g.rollsLeft, 2);
      g.toggleHold(0);
      g.toggleHold(1);
      final keep = [g.dice[0], g.dice[1]];
      g.roll();
      expect([g.dice[0], g.dice[1]], keep);
      g.roll();
      expect(g.rollsLeft, 0);
      expect(g.canRoll, isFalse);
      final p = g.potential(12);
      g.choose(12);
      expect(g.scores[0][12], p);
      expect(g.turn, 1);
      expect(g.rollsLeft, 3);
      expect(g.rolled, isFalse);
      expect(g.held.any((h) => h), isFalse);
    });

    test('Ohne Wurf oder in ein belegtes Feld wird nichts eingetragen', () {
      final g = Schebulon(['A'], seed: 1);
      g.choose(0);
      expect(g.scores[0][0], isNull);
      g.roll();
      g.choose(0);
      g.roll();
      g.choose(0);
      expect(g.scores[0].where((v) => v != null).length, 1);
    });

    test('Speicherstand: Roundtrip und kaputte Daten', () {
      final g = Schebulon(['A', 'B'], seed: 2, level: 3);
      g.roll();
      g.toggleHold(2);
      g.choose(3);
      final back = Schebulon.fromJson(g.toJson())!;
      expect(back.names, g.names);
      expect(back.scores, g.scores);
      expect(back.turn, g.turn);
      expect(back.level, 3);
      expect(Schebulon.fromJson({'n': <String>[]}), isNull);
      expect(Schebulon.fromJson({...g.toJson(), 'd': [1, 2]}), isNull);
    });
  });

  group('Computer', () {
    test('Eine ganze Partie läuft auf allen Stufen mit gültigen Punkten zu Ende', () {
      for (var level = 1; level <= 3; level++) {
        final g = playAll(2, level, 10 + level);
        expect(g.over, isTrue, reason: 'Stufe $level');
        for (var p = 0; p < 2; p++) {
          expect(g.scores[p].every((v) => v != null && v >= 0), isTrue);
          expect(g.total(p), inInclusiveRange(0, 375));
        }
        expect(g.winners, isNotEmpty);
      }
    });

    test('Schwere Stufe spielt im Mittel besser als die leichte', () {
      num mean(int level) {
        var sum = 0;
        for (var seed = 1; seed <= 12; seed++) {
          sum += playAll(1, level, seed).total(0);
        }
        return sum / 12;
      }

      expect(mean(3), greaterThan(mean(1)));
    });

    test('Fantasienamen: höchstens 14 Zeichen, eindeutig, werden als Computername erkannt', () {
      expect(ComputerNames.schebulon.toSet().length, ComputerNames.schebulon.length);
      for (final n in ComputerNames.schebulon) {
        expect(n.length, lessThanOrEqualTo(14), reason: n);
        expect(ComputerNames.isComputerName(n), isTrue);
      }
      final taken = <String>{};
      for (var i = 0; i < 6; i++) {
        expect(taken.add(ComputerNames.schebulonName(taken)), isTrue);
      }
    });

    test('Bestenliste zählt Siege der Menschen', () {
      final s = GameStats()..schebulonDone(humans: ['Anna'], winners: ['Anna'], level: 2);
      s.schebulonDone(humans: ['Anna'], winners: ['Cleo'], level: 2);
      final r = s.schebulonPlayers().single;
      expect(r.key, 'Anna');
      expect(r.value.won, 1);
      expect(r.value.played, 2);
      expect(s.duel('schebulon2').won, 1);
      expect(s.duel('schebulon2').lost, 1);
    });
  });

  group('Oberfläche', () {
    SchebulonPage page() => const SchebulonPage(seed: 5, resumeLast: false, aiDelay: Duration.zero, rollTime: Duration.zero);

    testWidgets('Würfeln, Würfel behalten, Feld eintragen, Computer zieht und gibt zurück', (t) async {
      phone(t);
      await t.pumpWidget(MaterialApp(home: page()));
      await t.pumpAndSettle();
      expect(find.text('Spieler 1: Tippe auf „Würfeln“.'), findsOneWidget);
      await t.tap(find.byKey(const Key('sb-roll')));
      await t.pumpAndSettle();
      expect(t.widget<Text>(find.byKey(const Key('sb-status'))).data, contains('noch 2 Wurf'));
      await t.tap(find.byKey(const Key('sb-die-0')));
      await t.pump();
      expect(find.text('behalten'), findsOneWidget);
      await t.tap(find.byKey(const Key('sb-cell-0')));
      await t.pump();
      expect(find.textContaining('Eintragen: Einser'), findsOneWidget);
      await t.tap(find.byKey(const Key('sb-commit')));
      await t.pumpAndSettle();
      final saved = SavedGames.last('schebulon')!;
      final back = Schebulon.fromJson(Map<String, dynamic>.from(saved.extra!['g'] as Map))!;
      expect(back.scores[0][0], isNotNull);
      // Der Computer hat seinen ganzen Zug gespielt, der Mensch ist wieder dran.
      expect(back.scores[1].where((v) => v != null).length, 1);
      expect(back.turn, 0);
      expect(find.text('Spieler 1: Tippe auf „Würfeln“.'), findsOneWidget);
    });

    testWidgets('Behaltene Würfel lassen sich in der Ablage frei umlegen', (t) async {
      phone(t);
      await t.pumpWidget(MaterialApp(home: page()));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('sb-roll')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('sb-die-0')));
      await t.pumpAndSettle();
      final p0 = t.getTopLeft(find.byKey(const Key('sb-pos-0')));
      final slot3 = t.getCenter(find.byKey(const Key('sb-slot-3')));
      final g = await t.startGesture(t.getCenter(find.byKey(const Key('sb-die-0'))));
      await g.moveTo(t.getCenter(find.byKey(const Key('sb-die-0'))) + const Offset(10, 0));
      await g.moveTo(slot3);
      await g.up();
      await t.pumpAndSettle();
      final p1 = t.getTopLeft(find.byKey(const Key('sb-pos-0')));
      expect(p1, isNot(p0));
      // Immer noch behalten.
      expect(find.text('behalten'), findsOneWidget);
    });

    testWidgets('Wischen durch die Tischmitte würfelt, Würfelsatz je Platz am Tisch', (t) async {
      phone(t);
      await t.pumpWidget(MaterialApp(home: page()));
      await t.pumpAndSettle();
      // Zwei Plätze: Spieler 1 unten am Zug, der Computer sitzt gegenüber mit seinem eigenen Satz.
      expect(find.byKey(const Key('sb-rest-1-0')), findsOneWidget);
      expect(find.byKey(const Key('sb-rest-1-4')), findsOneWidget);
      final from = t.getCenter(find.byKey(const Key('sb-tray')));
      final g = await t.startGesture(from);
      await t.pump(const Duration(milliseconds: 16));
      for (var k = 1; k <= 6; k++) {
        await g.moveTo(from + Offset(0, -40.0 * k), timeStamp: Duration(milliseconds: 16 * (k + 1)));
        await t.pump(const Duration(milliseconds: 16));
      }
      await g.up();
      await t.pumpAndSettle();
      expect(t.widget<Text>(find.byKey(const Key('sb-status'))).data, contains('noch 2 Wurf'));
    });

    testWidgets('Neues Spiel mit vier Plätzen und Regeln im Menü', (t) async {
      phone(t);
      await t.pumpWidget(MaterialApp(home: page()));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('sb-menu')));
      await t.pumpAndSettle();
      await t.tap(find.text('Neues Spiel …'));
      await t.pumpAndSettle();
      await t.tap(find.descendant(of: find.byKey(const Key('sb-seat-2')), matching: find.text('PC')));
      await t.pump();
      await t.tap(find.descendant(of: find.byKey(const Key('sb-seat-3')), matching: find.text('Mensch')));
      await t.pump();
      await t.tap(find.byKey(const Key('new-schebulon-ok')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('sb-total-3')), findsOneWidget);
      await t.tap(find.byKey(const Key('sb-menu')));
      await t.pumpAndSettle();
      await t.tap(find.text('Regeln'));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('rules-sheet')), findsOneWidget);
    });
  });
}
