import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:saber/components/trophy_painter.dart';
import 'package:saber/data/games/game_awards.dart';
import 'package:saber/data/games/game_stats.dart';
import 'package:saber/data/games/game_trophies.dart';
import 'package:saber/data/move/achievements.dart';
import 'package:saber/pages/games/game_shelf.dart';
import 'package:saber/pages/move/trophy_shelf.dart';

void main() {
  test('Jeder Spielpokal kennt sein Spiel', () {
    expect(gameNameOf('g_sol_first'), 'Solitär');
    expect(gameNameOf('walk'), isNull);
  });

  test('Jedes Spiel hat mindestens acht Erfolge, alle Kennungen sind eindeutig', () {
    expect(gameTrophies.length, 12);
    expect(gameTrophies.values.every((l) => l.length >= 8), isTrue);
    final ids = [for (final l in gameTrophies.values) for (final t in l) t.trophy.id];
    expect(ids.toSet().length, ids.length);
    expect(ids.any(Trophy.all.containsKey), isFalse);
  });

  test('Ohne Partien gibt es nichts, ein Sieg auf Schwer bringt die passenden Pokale', () {
    expect(GameAwards.fresh(GameStats(), {}), isEmpty);
    final s = GameStats()..duelDone('schach3', true);
    expect(GameAwards.fresh(s, {}).map((t) => t.trophy.id), containsAll(['g_schach_first', 'g_schach_mid', 'g_schach_hard']));
    expect(GameAwards.fresh(s, {'g_schach_first': const GameAward(1)}).map((t) => t.trophy.id), isNot(contains('g_schach_first')));
  });

  test('Zusammenführen: der früheste Zeitpunkt zählt, Kaputtes wird ignoriert', () {
    final a = GameAwards.parse('{"g_mau_first":[20,"Musterstadt",false],"x":"kaputt"}');
    final b = GameAwards.parse('{"g_mau_first":[10,null,true]}');
    final m = GameAwards.merge([a, b]);
    expect(m.keys, ['g_mau_first']);
    expect((m['g_mau_first']!.at, m['g_mau_first']!.earlier), (10, true));
    expect(GameAwards.parse('nichts'), isEmpty);
    expect(gameShelfEntries(m).single.trophy.title, 'Mau!');
  });

  test('Die Übersicht der Gesundheitspokale ist vollständig', () {
    final ids = {for (final g in healthCatalogue) for (final i in g.items) i.trophy.id};
    expect(ids, Trophy.all.keys.toSet()..remove('dabei'));
  });

  testWidgets('Jeder Spielpokal lässt sich zeichnen (Musterbild unter build/summary)', (t) async {
    await t.runAsync(() async {
      final all = [for (final l in gameTrophies.values) ...l];
      const cell = 80.0, columns = 10;
      final rows = (all.length / columns).ceil();
      final recorder = ui.PictureRecorder();
      final canvas = ui.Canvas(recorder);
      canvas.drawRect(ui.Rect.fromLTWH(0, 0, cell * columns, cell * rows), ui.Paint()..color = const ui.Color(0xFFFFFFFF));
      for (final (i, g) in all.indexed) {
        canvas
          ..save()
          ..translate((i % columns) * cell + 6, (i ~/ columns) * cell + 6);
        TrophyPainter(g.trophy.tier, g.trophy.shape).paint(canvas, const ui.Size(68, 68));
        canvas.restore();
      }
      final image = await recorder.endRecording().toImage((cell * columns).round(), (cell * rows).round());
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      Directory('build/summary').createSync(recursive: true);
      File('build/summary/games.png').writeAsBytesSync(png!.buffer.asUint8List());
    });
    expect(File('build/summary/games.png').existsSync(), isTrue);
  });
}
