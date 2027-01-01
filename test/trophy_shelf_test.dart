import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/day_log.dart';
import 'package:saber/pages/move/trophy_shelf.dart';

void main() {
  test('Ort wird gespeichert, die früheste Feststellung gewinnt', () {
    final a = DayLog(trophies: ['goal'], places: {'goal': ('Musterstadt', 20)});
    final b = DayLog(trophies: ['goal', 'sleep'], places: {'goal': ('Beispieldorf', 10)});
    expect(DayLog.fromJson(a.merge(b).toJson()).places['goal'], ('Beispieldorf', 10));
    expect(b.merge(a).places['goal'], ('Beispieldorf', 10));
  });

  test('Ortsname nur, wenn die Position vom selben Tag ist', () {
    final day = DateTime(2030, 6, 16);
    final home = '{"p":"Musterstadt","t":${DateTime(2030, 6, 16, 8).millisecondsSinceEpoch}}';
    expect(DayLogs.placeFrom(home, day), 'Musterstadt');
    expect(DayLogs.placeFrom(home, DateTime(2030, 6, 17)), isNull);
    expect(DayLogs.placeFrom('', day), isNull);
  });

  final logs = {
    DateTime(2030, 5, 30): DayLog(trophies: ['goal', 'sleep', 'dabei']),
    DateTime(2030, 6, 16): DayLog(trophies: ['hike', 'streak7', 'weekend', 'bp', 'culture'], places: {'hike': ('Musterstadt', 1)}),
  };

  test('Regal: neueste zuerst, Ort ersatzweise aus dem Tagebuch', () {
    final list = shelfEntries(logs, {DateTime(2030, 5, 30): 'Beispieldorf'});
    expect(list.first.trophy.id, 'hike');
    expect(list.first.place, 'Musterstadt');
    expect(list.last.place, 'Beispieldorf');
    expect(list.map((e) => e.trophy.id), isNot(contains('dabei')));
  });

  testWidgets('Regal zeigt Monate und Schildchen (Musterbild unter build/summary)', (t) async {
    // Echte Schrift für das Musterbild, sofern der Rechner sie hat.
    await t.runAsync(() async {
      final font = File('/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf');
      if (font.existsSync()) {
        await (FontLoader('Muster')..addFont(Future.value(ByteData.sublistView(font.readAsBytesSync())))).load();
      }
    });
    t.view.physicalSize = const Size(412 * 2, 780 * 2);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    final boundary = GlobalKey();
    await t.pumpWidget(
      RepaintBoundary(
        key: boundary,
        child: MaterialApp(
          theme: ThemeData(fontFamily: 'Muster'),
          home: TrophyShelfPage(load: () async => shelfEntries(logs, {DateTime(2030, 5, 30): 'Beispieldorf'})),
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('Juni 2030'), findsOneWidget);
    expect(find.text('Mai 2030'), findsOneWidget);
    expect(find.byKey(const Key('shelf-16.6-hike')), findsOneWidget);
    expect(find.text('📍 Musterstadt'), findsOneWidget);
    await t.runAsync(() async {
      final image = await (boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary).toImage(pixelRatio: 2);
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      Directory('build/summary').createSync(recursive: true);
      File('build/summary/shelf.png').writeAsBytesSync(png!.buffer.asUint8List());
    });
  });

  testWidgets('Regal und Übersicht zeigen, wie oft ein Pokal erreicht wurde', (t) async {
    final twice = {
      DateTime(2030, 5, 30): DayLog(trophies: ['goal']),
      DateTime(2030, 6, 16): DayLog(trophies: ['goal']),
    };
    await t.pumpWidget(MaterialApp(home: TrophyShelfPage(load: () async => shelfEntries(twice))));
    await t.pumpAndSettle();
    expect(find.text('2× erreicht'), findsNWidgets(2));
    await t.tap(find.text('Alle Erfolge'));
    await t.pumpAndSettle();
    expect(t.widget<Text>(find.byKey(const Key('catalogue-count-goal'))).data, '2×');
    expect(t.widget<Text>(find.byKey(const Key('catalogue-count-walk'))).data, '0×');
  });
}
