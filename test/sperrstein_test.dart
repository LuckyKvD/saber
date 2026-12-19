import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/card_images.dart';
import 'package:saber/data/figure_images.dart';
import 'package:saber/data/games/game_stats.dart';
import 'package:saber/data/games/sperrstein.dart';

int at(int x, int y) => sperrBoard.at(x, y);

/// Leeres Brett ohne Sperrsteine, Sitz 0 am Zug.
Sperrstein plain([List<int> seats = const [0, 1]]) {
  final g = Sperrstein(seats, seed: 1, names: ['Anna', 'Ben', 'Cora', 'Dirk']);
  g.barriers.clear();
  g.turn = seats.first;
  return g;
}

class _MemStore implements CardStore {
  final Map<String, Uint8List> files = {};

  @override
  Future<List<String>> list() async => files.keys.toList();

  @override
  Future<Uint8List?> read(String file) async => files[file];

  @override
  Future<void> write(String file, Uint8List bytes) async => files[file] = bytes;

  @override
  Future<void> deleteAll() async => files.clear();
}

void main() {
  group('Brett', () {
    final b = sperrBoard;

    test('96 Felder, alle miteinander verbunden, Nachbarschaft gegenseitig', () {
      expect(b.xy.length, 96);
      for (var n = 0; n < b.xy.length; n++) {
        expect(b.dist[0][n], greaterThanOrEqualTo(0), reason: 'Feld $n unerreichbar');
        for (final m in b.adj[n]) {
          expect(b.adj[m], contains(n));
          final a = b.xy[n], c = b.xy[m];
          expect((a.$1 - c.$1).abs() + (a.$2 - c.$2).abs(), 1);
        }
      }
    });

    test('Ziel nur über das Tor; Startfelder in der untersten Reihe, gleich weit vom Ziel', () {
      expect(b.adj[b.goal], [b.gate]);
      expect(b.xy[b.goal], (5, 12));
      expect(b.xy[b.gate], (5, 11));
      expect(b.start.map((s) => b.xy[s].$2).toSet(), {0});
      expect(b.start.toSet().length, 4);
      expect(b.start.map((s) => b.dist[s][b.goal]).toSet().length, 1);
    });

    test('Ausgangsstellung: neun Sperrsteine, keiner in der untersten Reihe oder im Ziel', () {
      final g = Sperrstein([0, 1, 2, 3], seed: 2);
      expect(g.barriers.length, 9);
      for (final n in g.barriers) {
        expect(b.xy[n].$2, greaterThan(0));
        expect(n, isNot(b.goal));
      }
    });
  });

  group('Zug', () {
    test('Aus dem Haus: ein Schritt setzt auf das Startfeld, mehr Schritte laufen weiter', () {
      final g = plain();
      final start = sperrBoard.start[0];
      expect(g.targets(0, 1), [start]);
      for (var r = 2; r <= 6; r++) {
        final t = g.targets(0, r);
        expect(t, isNotEmpty);
        for (final n in t) {
          final d = sperrBoard.dist[start][n];
          expect(d, lessThanOrEqualTo(r - 1));
          expect((r - 1 - d) % 2, 0, reason: 'Das Brett ist ein Gitter: Umwege kosten immer zwei Schritte');
        }
      }
    });

    test('Sperrsteine darf man nicht überspringen, aber genau auf ihnen landen', () {
      final g = plain();
      g.pos[0][0] = at(4, 0);
      g.barriers.add(at(5, 0));
      g.rollDie(force: 2);
      final t = g.targets(0);
      expect(t, isNot(contains(at(6, 0))), reason: 'dahinter liegt der Sperrstein im Weg');
      expect(t, contains(at(2, 0)));
      expect(t, contains(at(4, 2)));
      expect(g.targets(0, 1), contains(at(5, 0)));
    });

    test('Auf eigener Figur darf man nicht landen, fremde Figuren darf man überspringen', () {
      final g = plain();
      g.pos[0][0] = at(4, 0);
      g.pos[0][1] = at(3, 0);
      g.pos[1][0] = at(5, 0);
      expect(g.targets(0, 1, 0), [at(4, 1), at(5, 0)]..sort(), reason: 'links steht die eigene Figur');
      expect(g.targets(0, 2, 0), contains(at(6, 0)), reason: 'fremde Figur wird übersprungen');
      expect(g.targets(0, 2, 0), contains(at(2, 0)), reason: 'eigene Figur wird übersprungen');
    });

    test('Schlagen schickt die fremde Figur ins Haus, dann ist der Nächste dran', () {
      final g = plain();
      g.pos[0][0] = at(4, 0);
      g.pos[1][2] = at(5, 0);
      g.rollDie(force: 1);
      g.move(0, at(5, 0));
      expect(g.pos[0][0], at(5, 0));
      expect(g.pos[1][2], -1);
      expect(g.note, contains('schlägt'));
      expect(g.turn, 1);
      expect(g.roll, isNull);
    });

    test('Landen auf einem Sperrstein: Stein nehmen und neu setzen', () {
      final g = plain();
      g.pos[0][0] = at(4, 0);
      g.barriers.add(at(5, 0));
      g.rollDie(force: 1);
      g.move(0, at(5, 0));
      expect(g.placing, isTrue);
      expect(g.turn, 0, reason: 'erst setzen, dann ist der Nächste dran');
      expect(g.barriers, isEmpty);
      final spots = g.freeSpots();
      expect(spots, isNot(contains(at(5, 0))), reason: 'da steht die Figur');
      expect(spots, isNot(contains(sperrBoard.goal)));
      expect(spots.any((n) => sperrBoard.xy[n].$2 == 0), isFalse, reason: 'nicht in die unterste Reihe');
      g.place(at(5, 10));
      expect(g.placing, isFalse);
      expect(g.barriers, {at(5, 10)});
      expect(g.turn, 1);
      expect(g.lastPlaced, at(5, 10));
    });

    test('Gesetzte Sperrsteine liegen nie auf Figuren oder Sperrsteinen', () {
      final g = plain();
      g.pos[0][0] = at(5, 4);
      g.pos[1][0] = at(5, 6);
      g.barriers.add(at(5, 8));
      final spots = g.freeSpots();
      expect(spots, isNot(contains(at(5, 4))));
      expect(spots, isNot(contains(at(5, 6))));
      expect(spots, isNot(contains(at(5, 8))));
      expect(spots, contains(at(5, 10)));
    });

    test('Ins Ziel nur mit genauer Zahl, ein Sperrstein vor dem Ziel hält auf', () {
      final g = plain();
      g.pos[0][0] = at(5, 10);
      expect(g.targets(0, 2), contains(sperrBoard.goal));
      expect(g.targets(0, 3), isNot(contains(sperrBoard.goal)));
      g.barriers.add(sperrBoard.gate);
      expect(g.targets(0, 2), isNot(contains(sperrBoard.goal)), reason: 'Sperrstein im Tor');
      expect(g.targets(0, 1), contains(sperrBoard.gate));
      g.barriers.clear();
      g.pos[0][0] = sperrBoard.gate;
      g.rollDie(force: 1);
      g.move(0, sperrBoard.goal);
      expect(g.winner, 0);
      expect(g.over, isTrue);
      expect(g.note, contains('gewonnen'));
    });

    test('Ohne Zugmöglichkeit ist der Nächste dran', () {
      final g = plain();
      g.barriers.add(sperrBoard.start[0]);
      g.rollDie(force: 3);
      expect(g.options, isEmpty);
      g.skip();
      expect(g.turn, 1);
      expect(g.roll, isNull);
    });

    test('Optionen: Figuren im Haus zählen alle mit', () {
      final g = plain();
      g.rollDie(force: 4);
      expect(g.options, [0, 1, 2, 3]);
    });
  });

  group('Speichern', () {
    test('Stand mit Wurf und Setzphase überlebt Speichern und Laden', () {
      final g = plain([0, 1, 3]);
      g.level = 3;
      g.pos[0][0] = at(4, 0);
      g.barriers.add(at(5, 0));
      g.rollDie(force: 1);
      final back = Sperrstein.fromJson(g.toJson())!;
      expect(back.seats, [0, 1, 3]);
      expect(back.roll, 1);
      expect(back.options, g.options);
      expect(back.barriers, g.barriers);
      expect(back.level, 3);
      back.move(0, at(5, 0));
      final again = Sperrstein.fromJson(back.toJson())!;
      expect(again.placing, isTrue);
      expect(again.options, isEmpty);
      expect(again.turn, 0);
    });

    test('Kaputte Daten ergeben null', () {
      expect(Sperrstein.fromJson({}), isNull);
      final j = plain().toJson();
      j['p'] = [
        [999, -1, -1, -1],
        [-1, -1, -1, -1],
        [-1, -1, -1, -1],
        [-1, -1, -1, -1],
      ];
      expect(Sperrstein.fromJson(j), isNull);
      final k = plain().toJson()..['b'] = [5000];
      expect(Sperrstein.fromJson(k), isNull);
    });
  });

  group('Computer', () {
    for (final levels in const [
      [1, 1, 1, 1],
      [2, 2, 2, 2],
      [3, 3, 3, 3],
      [1, 2, 3, 3],
    ]) {
      test('Vier Computer spielen zu Ende (Stufen $levels)', () {
        for (var seed = 1; seed <= 3; seed++) {
          final g = Sperrstein([0, 1, 2, 3], seed: seed * 7);
          var steps = 0;
          while (!g.over && steps < 20000) {
            steps++;
            g.level = levels[g.turn];
            if (g.placing) {
              final spot = g.aiPlace();
              expect(g.freeSpots(), contains(spot));
              g.place(spot);
              continue;
            }
            g.rollDie();
            if (g.options.isEmpty) {
              g.skip();
              continue;
            }
            final m = g.aiMove();
            expect(g.options, contains(m.$1));
            expect(g.targets(m.$1), contains(m.$2));
            g.move(m.$1, m.$2);
            // Eigene Figuren stehen nie auf demselben Feld.
            for (final s in g.seats) {
              final on = [for (final p in g.pos[s]) if (p >= 0) p];
              expect(on.toSet().length, on.length);
            }
          }
          expect(g.over, isTrue, reason: 'Seed $seed ohne Ende nach $steps Schritten');
          expect(g.barriers.length, 9, reason: 'Sperrsteine gehen nie verloren');
          expect(g.barriers.every((n) => sperrBoard.xy[n].$2 > 0 && n != sperrBoard.goal), isTrue);
        }
      });
    }

    test('Der Computer nimmt ein erreichbares Ziel immer', () {
      final g = plain()..level = 1;
      g.pos[0][0] = at(5, 10);
      g.pos[0][1] = at(4, 0);
      g.rollDie(force: 2);
      expect(g.aiMove(), (0, sperrBoard.goal));
    });

    test('Der Computer setzt den Sperrstein vor die vorderste gegnerische Figur', () {
      final g = plain()..level = 3;
      g.pos[1][0] = at(5, 8);
      final spot = g.aiPlace();
      final d = sperrBoard.dist;
      expect(d[at(5, 8)][spot], greaterThanOrEqualTo(1));
      expect(d[at(5, 8)][spot] + d[spot][sperrBoard.goal], d[at(5, 8)][sperrBoard.goal], reason: 'Der Stein liegt auf dem kürzesten Weg des Gegners');
    });
  });

  group('Statistik und Bilder', () {
    test('Sperrstein-Statistik: Menschen und Computerstufe', () {
      final s = GameStats();
      s.sperrDone(humans: ['Anna', 'Ben'], winner: 'Anna', level: 2);
      s.sperrDone(humans: ['Anna', 'Ben'], winner: 'Anna', level: 2);
      s.sperrDone(humans: ['Anna', 'Ben'], winner: null, level: 2);
      s.sperrDone(humans: ['Anna'], winner: 'Anna');
      expect(s.duel('sperr2').won, 2);
      expect(s.duel('sperr2').lost, 1);
      final p = s.sperrPlayers();
      expect(p.first.key, 'Anna');
      expect(p.first.value.won, 3);
      expect(p.first.value.played, 4);
      final back = GameStats.parse(s.toJson());
      expect(back.sperrPlayers().length, 2);
      expect(s.ludoPlayers(), isEmpty, reason: 'getrennt von Ludo');
    });

    test('Das Bild sperr_stein wird erkannt und reicht für einen Import', () async {
      expect(FigureImages.nameFromEntry('Figuren/Sperr_Stein.PNG'), 'sperr_stein');
      expect(FigureImages.nameFromEntry('sperr_blume.png'), isNull);
      final store = _MemStore();
      final f = FigureImages(store: store);
      final png = Uint8List.fromList([137, 80, 78, 71, 13, 10, 26, 10, 0]);
      final a = Archive()..addFile(ArchiveFile('sperr_stein.png', png.length, png));
      await f.importZip(Uint8List.fromList(ZipEncoder().encode(a)));
      expect(f.sperr, 1);
      expect(f.hasFile('sperr_stein'), isTrue);
      expect(store.files.keys, contains('sperr_stein.img'));
    });
  });
}
