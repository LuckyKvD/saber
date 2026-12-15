import 'dart:convert';
import 'dart:math';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/flavor_config.dart';
import 'package:saber/data/games/cards.dart';
import 'package:saber/data/games/klondike.dart';
import 'package:saber/data/games/maumau.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/pages/games/maumau_page.dart';
import 'package:saber/pages/games/solitaer_page.dart';

void phone(WidgetTester t) {
  t.view.physicalSize = const Size(412 * 3, 2400);
  t.view.devicePixelRatio = 3;
  addTearDown(t.view.reset);
}

void main() {
  setUpAll(FlavorConfig.setupFromEnvironment);
  setUp(() {
    stows.solitaerSave.value = '';
    stows.maumauSave.value = '';
    stows.maumauName.value = 'Kay';
  });

  group('Klondike-Speicherstand', () {
    test('Roundtrip erhält Karten, Zähler und Zurücknehmen', () {
      final g = Klondike.deal(Random(7));
      g.draw();
      g.draw();
      final back = Klondike.fromJson(jsonDecode(jsonEncode(g.toJson())) as Map<String, dynamic>)!;
      expect(back.moves, g.moves);
      expect(back.drawCount, g.drawCount);
      expect(back.canUndo, isTrue);
      expect(back.stock.map((k) => k.card).toList(), g.stock.map((k) => k.card).toList());
      expect(back.waste.map((k) => k.card).toList(), g.waste.map((k) => k.card).toList());
      for (var i = 0; i < 7; i++) {
        expect(back.tableau[i].map((k) => '${k.card}${k.up}').toList(), g.tableau[i].map((k) => '${k.card}${k.up}').toList());
      }
      back.undo();
      expect(back.moves, 1);
    });

    test('Drei-Karten-Spiel bleibt Drei-Karten-Spiel', () {
      final g = Klondike.deal(Random(2), drawCount: 3);
      expect(Klondike.fromJson(g.toJson())!.drawCount, 3);
    });

    test('Kaputte oder unvollständige Daten ergeben null', () {
      final j = Klondike.deal(Random(1)).toJson();
      expect(Klondike.fromJson({...j, 's': const []}), isNull);
      expect(Klondike.fromJson({'d': 1}), isNull);
      expect(Klondike.fromJson({...j, 't': const []}), isNull);
    });
  });

  group('Mau-Mau-Speicherstand', () {
    test('Roundtrip erhält Hände, Stapel und Zustand', () {
      final g = MauMau.deal(Random(3), ['Kay', 'Anna', 'Ben', 'Cleo']);
      final c = g.playable(0);
      if (c.isNotEmpty) g.play(c.first, wishSuit: Suit.hearts);
      final back = MauMau.fromJson(jsonDecode(jsonEncode(g.toJson())) as Map<String, dynamic>, Random())!;
      expect(back.names, g.names);
      expect(back.current, g.current);
      expect(back.hands.map((h) => h.length).toList(), g.hands.map((h) => h.length).toList());
      expect(back.stock, g.stock);
      expect(back.discard, g.discard);
      expect(back.wish, g.wish);
      expect(back.pendingDraw, g.pendingDraw);
    });

    test('Falsche Kartenzahl ergibt null', () {
      final g = MauMau.deal(Random(3), ['A', 'B', 'C', 'D']);
      final j = g.toJson();
      expect(MauMau.fromJson({...j, 's': const []}, Random()), isNull);
    });
  });

  testWidgets('Solitär: unterbrochene Partie wird beim Zurückkehren fortgesetzt', (t) async {
    phone(t);
    final g = Klondike.deal(Random(7));
    g.draw();
    stows.solitaerSave.value = jsonEncode({'g': g.toJson(), 'sec': 5, 'c': true});
    await t.pumpWidget(const MaterialApp(home: SolitaerPage()));
    await t.pump();
    expect(find.text('Solitär · 1 Züge'), findsOneWidget);
    await t.tap(find.byKey(const Key('solitaer-stock')));
    await t.pump();
    expect(find.text('Solitär · 2 Züge'), findsOneWidget);
    // Seite verlassen: Stand muss gesichert sein.
    await t.pumpWidget(const MaterialApp(home: SizedBox()));
    final saved = Klondike.fromJson(Map<String, dynamic>.from((jsonDecode(stows.solitaerSave.value) as Map)['g'] as Map))!;
    expect(saved.moves, 2);
    // Erneut öffnen: weiter mit 2 Zügen, kein neues Spiel.
    await t.pumpWidget(const MaterialApp(home: SolitaerPage()));
    await t.pump();
    expect(find.text('Solitär · 2 Züge'), findsOneWidget);
  });

  testWidgets('Solitär: Menü „Neues Spiel“ beginnt wirklich neu', (t) async {
    phone(t);
    final g = Klondike.deal(Random(7));
    g.draw();
    stows.solitaerSave.value = jsonEncode({'g': g.toJson(), 'sec': 5, 'c': true});
    await t.pumpWidget(const MaterialApp(home: SolitaerPage()));
    await t.pump();
    await t.tap(find.byKey(const Key('solitaer-menu')));
    await t.pumpAndSettle();
    await t.tap(find.text('Neues Spiel'));
    await t.pumpAndSettle();
    expect(find.text('Solitär · 0 Züge'), findsOneWidget);
  });

  testWidgets('Mau-Mau: Partie wird beim Verlassen gesichert und fortgesetzt', (t) async {
    phone(t);
    final g = MauMau.deal(Random(3), ['Kay', 'Anna', 'Ben', 'Cleo']);
    stows.maumauSave.value = jsonEncode({'g': g.toJson(), 'turns': 4, 'c': true});
    await t.pumpWidget(const MaterialApp(home: MauMauPage(aiDelay: Duration.zero)));
    await t.pump();
    await t.pumpWidget(const MaterialApp(home: SizedBox()));
    final j = jsonDecode(stows.maumauSave.value) as Map<String, dynamic>;
    final back = MauMau.fromJson(Map<String, dynamic>.from(j['g'] as Map), Random())!;
    expect(back.discard.last, g.discard.last);
    expect(back.hands[0], g.hands[0]);
    expect(j['turns'], 4);
  });
}
