import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';

import 'package:flutter_test/flutter_test.dart';
import 'package:saber/components/trophy_painter.dart';
import 'package:saber/components/trophy_share.dart';
import 'package:saber/data/day_log.dart';
import 'package:saber/data/flavor_config.dart';
import 'package:saber/data/move/achievements.dart';
import 'package:saber/data/move/move_repo.dart';
import 'package:saber/data/move/move_state.dart';

import 'move_sync_test.dart' show MemExchange, MemStore;

void main() {
  setUpAll(FlavorConfig.setup);

  Future<MoveRepo> repo(Map<(DateTime, String), Object> values) async {
    final r = MoveRepo(store: MemStore(), exchange: MemExchange({}), device: () => 'aaaa');
    await r.load();
    await r.setAll({for (final e in values.entries) '${MoveState.dayPrefix}${e.key.$1.toIso8601String().substring(0, 10)}/${e.key.$2}/aaaa/app': e.value});
    return r;
  }

  // Ein Sonntag.
  final sunday = DateTime(2030, 6, 16);
  DateTime ago(int n) => DateTime(sunday.year, sunday.month, sunday.day - n);
  List<String> ids(MoveRepo r, DateTime day, {bool read = false, bool film = false}) => [for (final t in trophiesFor(r.state, day, read: read, film: film)) t.id];

  test('Schritte: Marken, Rekord und Wochensumme', () async {
    final r = await repo({for (var i = 1; i <= 20; i++) (ago(i), 'steps'): 9000, (sunday, 'steps'): 21000});
    expect(ids(r, sunday), containsAll(['hike', 'record']));
    expect(ids(r, sunday), isNot(contains('ten')));
    final week = await repo({for (var i = 0; i < 7; i++) (ago(i), 'steps'): 10000});
    expect(ids(week, sunday), contains('week70'));
    expect(ids(week, ago(1)), isNot(contains('week70')));
  });

  test('Training, Schlaf und Kultur', () async {
    final r = await repo({
      for (final n in [6, 3, 0]) (ago(n), 'sport'): [[600, 660, n == 0 ? 9000 : 3000, 'Radfahren']],
      for (var i = 0; i < 5; i++) (ago(i), 'sleep'): 450,
    });
    expect(ids(r, sunday, read: true, film: true), containsAll(['sweat', 'round', 'hattrick', 'active', 'sleep', 'sleep5', 'culture']));
    expect(ids(r, ago(3)), isNot(contains('active')));
  });

  test('Verrückte und seltene: Schnapszahl, Palindrom, Marathon', () async {
    final r = await repo({(sunday, 'steps'): 7777, (sunday, 'sport'): [[360, 620, 43000, 'Laufen']]});
    expect(ids(r, sunday), containsAll(['pal', 'schnaps', 'early', 'long', 'km42']));
    expect(DayLog(trophies: const ['walk', 'k15', 'k30']).awarded.map((t) => t.id), ['k30']);
  });

  test('Höhere Stufe verdrängt die niedrigere', () {
    expect(DayLog(trophies: const ['walk', 'ten', 'hike']).awarded.map((t) => t.id), ['hike']);
  });

  testWidgets('Bild zum Teilen ist ein PNG im Format 4:5', (t) async {
    await t.runAsync(() async {
      // Echte Schrift für das Musterbild, sofern der Rechner sie hat.
      final font = File('/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf');
      if (font.existsSync()) {
        await (FontLoader('Muster')..addFont(Future.value(ByteData.sublistView(font.readAsBytesSync())))).load();
      }
      final png = await trophyImage(Trophy.all['hike']!, sunday, fontFamily: 'Muster');
      final codec = await ui.instantiateImageCodec(Uint8List.fromList(png));
      final image = (await codec.getNextFrame()).image;
      expect((image.width, image.height), (1080, 1350));
      Directory('build/summary').createSync(recursive: true);
      File('build/summary/share.png').writeAsBytesSync(png);
    });
  });

  testWidgets('Jeder Pokal lässt sich zeichnen (Musterblatt unter build/summary)', (t) async {
    await t.runAsync(() async {
      const cell = 120.0, columns = 7;
      final all = Trophy.all.values.toList();
      final rows = (all.length / columns).ceil();
      final recorder = ui.PictureRecorder();
      final canvas = ui.Canvas(recorder);
      canvas.drawRect(ui.Rect.fromLTWH(0, 0, cell * columns, cell * rows + 60), ui.Paint()..color = const ui.Color(0xFFFFFFFF));
      for (final (i, trophy) in all.indexed) {
        canvas
          ..save()
          ..translate((i % columns) * cell + 10, (i ~/ columns) * cell + 10);
        TrophyPainter(trophy.tier, trophy.shape).paint(canvas, const ui.Size(100, 100));
        canvas.restore();
        // Darunter in klein, so wie in der Tageszeile.
        canvas
          ..save()
          ..translate(10.0 + i * 24, cell * rows + 20);
        TrophyPainter(trophy.tier, trophy.shape).paint(canvas, const ui.Size(20, 20));
        canvas.restore();
      }
      final image = await recorder.endRecording().toImage((cell * columns).round(), (cell * rows + 60).round());
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      Directory('build/summary').createSync(recursive: true);
      File('build/summary/trophies.png').writeAsBytesSync(png!.buffer.asUint8List());
    });
    expect(File('build/summary/trophies.png').existsSync(), isTrue);
  });
}
