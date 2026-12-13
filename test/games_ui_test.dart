import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'dart:ui' as ui;

import 'package:saber/components/canvas/tape_geometry.dart';
import 'package:saber/data/custom_images.dart';
import 'package:saber/data/note_cover.dart';
import 'package:saber/data/flavor_config.dart';
import 'package:saber/data/routes.dart';
import 'package:saber/pages/games/games_page.dart';
import 'package:saber/pages/games/solitaer_page.dart';
import 'package:saber/pages/home/home.dart';

void main() {
  setUpAll(FlavorConfig.setupFromEnvironment);

  test('Leiste hat den Reiter „Spiele“ vor den Einstellungen', () {
    final labels = HomeRoutes.routes.map((r) => r.destination.label).toList();
    expect(labels, contains('Spiele'));
    expect(labels.indexOf('Spiele'), labels.length - 2);
    expect(HomePage.subpages.indexOf(HomePage.gamesSubpage), HomePage.subpages.length - 2);
    expect(HomePage.subpages.length, HomeRoutes.routes.length);
  });

  test('Eigene Bilder: speichern, ersetzen, entfernen, Größenbegrenzung', () async {
    final dir = await Directory.systemTemp.createTemp('feder_img');
    addTearDown(() => dir.delete(recursive: true));
    final c = CustomImages.instance..useDirectory(dir);
    await c.load();
    expect(c.has(ImageSlot.cardBack), isFalse);
    await c.set(ImageSlot.cardBack, Uint8List.fromList([1, 2, 3]));
    expect(c.has(ImageSlot.cardBack), isTrue);
    expect(c.provider(ImageSlot.cardBack), isNotNull);
    await c.set(ImageSlot.cardBack, Uint8List.fromList([4, 5]));
    expect(c.file(ImageSlot.cardBack)!.readAsBytesSync(), [4, 5]);
    await expectLater(c.set(ImageSlot.wallpaper, Uint8List(0)), throwsFormatException);
    await expectLater(c.set(ImageSlot.wallpaper, Uint8List(CustomImages.maxBytes + 1)), throwsFormatException);
    await c.clear(ImageSlot.cardBack);
    expect(c.has(ImageSlot.cardBack), isFalse);
    // Neu laden findet nichts mehr.
    c.useDirectory(dir);
    await c.load();
    expect(c.has(ImageSlot.cardBack), isFalse);
  });

  test('Klebeband und Notizbuch: Muster „Eigenes Bild“ ist vollständig eingetragen', () {
    expect(tapePatternNames.length, tapePatternCount);
    expect(tapePatternOrder.toSet().length, tapePatternCount);
    expect(tapePatternOrder, contains(customTapePattern));
    expect(NoteCover.motifNames[NoteCover.customMotif], 'Eigenes Bild');
  });

  test('Eigenes Klebeband ohne Bild lässt sich malen, ohne Fehler', () {
    final rec = ui.PictureRecorder();
    final canvas = ui.Canvas(rec);
    paintTapePattern(canvas, customTapePattern, 100, 20);
    rec.endRecording().dispose();
  });

  testWidgets('Spiele-Auswahl öffnet Solitär', (t) async {
    tester(t);
    await t.pumpWidget(const MaterialApp(home: GamesPage()));
    await t.tap(find.byKey(const Key('game-solitaer')));
    await t.pumpAndSettle();
    expect(find.byType(SolitaerPage), findsOneWidget);
  });

  testWidgets('Solitär: Stapel ziehen und zurücknehmen', (t) async {
    tester(t);
    await t.pumpWidget(const MaterialApp(home: SolitaerPage(seed: 7)));
    await t.pump();
    expect(find.text('Solitär · 0 Züge'), findsOneWidget);
    await t.tap(find.byKey(const Key('solitaer-stock')));
    await t.pump();
    expect(find.text('Solitär · 1 Züge'), findsOneWidget);
    await t.tap(find.byKey(const Key('solitaer-undo')));
    await t.pump();
    expect(find.text('Solitär · 0 Züge'), findsOneWidget);
  });

  testWidgets('Solitär: Tipp zeigt eine Meldung', (t) async {
    tester(t);
    await t.pumpWidget(const MaterialApp(home: SolitaerPage(seed: 7)));
    await t.pump();
    await t.tap(find.byKey(const Key('solitaer-hint')));
    await t.pump();
    expect(find.byType(SnackBar), findsOneWidget);
  });
}

void tester(WidgetTester t) {
  t.view.physicalSize = const Size(412 * 3, 2400);
  t.view.devicePixelRatio = 3;
  addTearDown(t.view.reset);
}
