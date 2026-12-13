import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'dart:ui' as ui;

import 'package:saber/components/canvas/tape_geometry.dart';
import 'package:saber/data/image_library.dart';
import 'package:saber/data/note_cover.dart';
import 'package:saber/data/flavor_config.dart';
import 'package:saber/data/routes.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/pages/games/chess_page.dart';
import 'package:saber/pages/games/dame_page.dart';
import 'package:saber/pages/games/games_page.dart';
import 'package:saber/pages/games/maumau_page.dart';
import 'package:saber/pages/games/win_celebration.dart';
import 'package:saber/pages/games/solitaer_page.dart';
import 'package:saber/pages/home/home.dart';

int sq(String s) => 'abcdefgh'.indexOf(s[0]) + (int.parse(s[1]) - 1) * 8;

void main() {
  setUpAll(FlavorConfig.setupFromEnvironment);

  test('Leiste hat den Reiter „Spiele“ vor den Einstellungen', () {
    final labels = HomeRoutes.routes.map((r) => r.destination.label).toList();
    expect(labels, contains('Spiele'));
    expect(labels.indexOf('Spiele'), labels.length - 2);
    expect(HomePage.subpages.indexOf(HomePage.gamesSubpage), HomePage.subpages.length - 2);
    expect(HomePage.subpages.length, HomeRoutes.routes.length);
  });

  test('Klebeband und Notizbuch: Bildmuster liegt über den festen Mustern', () {
    expect(tapePatternNames.length, tapePatternCount);
    expect(tapePatternOrder.toSet().length, tapePatternCount);
    expect(tapeImagePattern(5), greaterThan(tapePatternCount));
    expect(NoteCover.motifNames[NoteCover.customMotif], 'Eigenes Bild');
  });

  test('Klebeband mit unbekanntem Bild lässt sich malen, ohne Fehler', () {
    final rec = ui.PictureRecorder();
    final canvas = ui.Canvas(rec);
    paintTapePattern(canvas, tapeImagePattern(123456), 100, 20);
    rec.endRecording().dispose();
  });

  test('Einband speichert die Bildnummer', () {
    const c = NoteCover(color: 1, motif: 7, image: 42);
    expect(c.copyWith(material: 2).image, 42);
    expect(c == const NoteCover(color: 1, motif: 7, image: 43), isFalse);
  });

  test('Bildersammlung: hinzufügen, umbenennen, löschen, Namen und Nummern', () async {
    final store = _MemStore();
    final lib = ImageLibrary(store: store);
    await lib.load();
    expect(lib.items, isEmpty);
    final id = await lib.add('Mein Bild: 1/2', Uint8List.fromList([1, 2, 3]));
    expect(lib.has(id), isTrue);
    expect(lib.items.single.name, 'Mein Bild_ 1_2');
    expect(store.files.keys.single, '$id Mein Bild_ 1_2.img');
    await lib.rename(id, 'Spaghetti');
    expect(store.files.keys.single, '$id Spaghetti.img');
    expect(lib.nameOf(id), 'Spaghetti');
    final id2 = await lib.add('Zweites', Uint8List.fromList([9]));
    expect(id2, isNot(id));
    expect(lib.items.map((e) => e.name), ['Spaghetti', 'Zweites']);
    // Zweites Gerät liest dieselbe Ablage.
    final other = ImageLibrary(store: store);
    await other.load();
    expect(other.items.length, 2);
    await lib.remove(id);
    expect(store.files.length, 1);
    await expectLater(lib.add('x', Uint8List(0)), throwsFormatException);
    await expectLater(lib.add('x', Uint8List(ImageLibrary.maxBytes + 1)), throwsFormatException);
  });

  test('Dateiname der Sammlung wird gelesen', () {
    expect(ImageLibrary.parseFile('123 Name mit Leerzeichen.img')!.id, 123);
    expect(ImageLibrary.parseFile('123 Name mit Leerzeichen.img')!.name, 'Name mit Leerzeichen');
    expect(ImageLibrary.parseFile('index.json'), isNull);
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

  testWidgets('Mau-Mau: drei Gegner mit Fantasienamen, dein Name, fünf Karten', (t) async {
    tester(t);
    stows.maumauName.value = 'Testerin';
    await t.pumpWidget(const MaterialApp(home: MauMauPage(seed: 3, aiDelay: Duration.zero)));
    await t.pump();
    for (var p = 1; p < 4; p++) {
      expect(find.byKey(Key('maumau-opp-$p')), findsOneWidget);
    }
    expect(find.text('Testerin · 5 Karten'), findsOneWidget);
    expect(find.byKey(const Key('maumau-status')), findsOneWidget);
    var found = 0;
    for (final n in maumauFantasyNames) {
      if (find.text(n).evaluate().isNotEmpty) found++;
    }
    expect(found, 3);
  });

  testWidgets('Mau-Mau: Regeln per Fragezeichen und als Seitenfeld auf breiten Bildschirmen', (t) async {
    tester(t);
    await t.pumpWidget(const MaterialApp(home: MauMauPage(seed: 3, aiDelay: Duration.zero)));
    await t.pump();
    expect(find.byKey(const Key('maumau-rules-panel')), findsNothing);
    // Handy-Breite: kein Regelfeld, nur das Fragezeichen.
    expect(find.byKey(const Key('maumau-rules-compact')), findsNothing);
    await t.tap(find.byKey(const Key('maumau-rules-btn')));
    await t.pumpAndSettle();
    expect(find.textContaining('7 – Doppelt ziehen'), findsOneWidget);
    expect(find.textContaining('Bube – Wünschen'), findsOneWidget);
    await t.tap(find.text('Schließen'));
    await t.pumpAndSettle();
    t.view.physicalSize = const Size(600 * 3, 2400);
    await t.pumpAndSettle();
    expect(find.byKey(const Key('maumau-rules-compact')), findsOneWidget);
    t.view.physicalSize = const Size(1000 * 3, 2400);
    await t.pumpAndSettle();
    expect(find.byKey(const Key('maumau-rules-panel')), findsOneWidget);
    expect(find.textContaining('8 – Aussetzen'), findsOneWidget);
  });

  testWidgets('Gewinn-Bildschirm zeigt Konfetti und liefert die Wahl', (t) async {
    tester(t);
    bool? result;
    await t.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (c) => TextButton(
            key: const Key('open-win'),
            onPressed: () async => result = await showWinCelebration(c, title: 'Gewonnen!', badge: 'Neue Bestzeit!', lines: const ['Zeile'], againKey: const Key('win-again')),
            child: const Text('go'),
          ),
        ),
      ),
    );
    await t.tap(find.byKey(const Key('open-win')));
    await t.pump(const Duration(milliseconds: 600));
    expect(find.byKey(const Key('win-confetti')), findsOneWidget);
    expect(find.text('Gewonnen!'), findsOneWidget);
    expect(find.text('Neue Bestzeit!'), findsOneWidget);
    await t.pump(const Duration(seconds: 5));
    await t.tap(find.byKey(const Key('win-again')));
    await t.pumpAndSettle();
    expect(result, isTrue);
  });

  testWidgets('Bestenliste öffnet sich aus der Spiele-Auswahl', (t) async {
    tester(t);
    stows.gameStats.value = '';
    await t.pumpWidget(const MaterialApp(home: GamesPage()));
    await t.tap(find.byKey(const Key('games-stats')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('game-stats-dialog')), findsOneWidget);
    expect(find.textContaining('Solitär, 3 Karten ziehen'), findsOneWidget);
    expect(find.textContaining('Schnellster Sieg: –'), findsOneWidget);
  });

  testWidgets('Spiele-Auswahl zeigt Mau-Mau', (t) async {
    tester(t);
    await t.pumpWidget(const MaterialApp(home: GamesPage()));
    expect(find.byKey(const Key('game-maumau')), findsOneWidget);
  });

  testWidgets('Solitär: Tipp zeigt eine Meldung', (t) async {
    tester(t);
    await t.pumpWidget(const MaterialApp(home: SolitaerPage(seed: 7)));
    await t.pump();
    await t.tap(find.byKey(const Key('solitaer-hint')));
    await t.pump();
    expect(find.byType(SnackBar), findsOneWidget);
  });

  testWidgets('Schach: Zug per Antippen, Computer antwortet, Zug zurück', (t) async {
    tester(t);
    await t.pumpWidget(MaterialApp(home: ChessPage(ai: (fen, level) async => 'e7e5')));
    await t.pump();
    await t.tap(find.byKey(const Key('sq-12')));
    await t.pump();
    expect(find.byKey(const Key('dot-28')), findsOneWidget);
    await t.tap(find.byKey(const Key('sq-28')));
    await t.pumpAndSettle();
    expect(find.text('Letzter Zug: e7–e5'), findsOneWidget);
    await t.tap(find.byKey(const Key('chess-undo')));
    await t.pumpAndSettle();
    expect(find.text('Weiß beginnt.'), findsOneWidget);
  });

  testWidgets('Schach: Zug per Ziehen mit dem Finger', (t) async {
    tester(t);
    await t.pumpWidget(MaterialApp(home: ChessPage(ai: (fen, level) async => null)));
    await t.pump();
    final g = await t.startGesture(t.getCenter(find.byKey(const Key('sq-12'))));
    await g.moveTo(t.getCenter(find.byKey(const Key('sq-28'))), timeStamp: const Duration(milliseconds: 50));
    await g.moveTo(t.getCenter(find.byKey(const Key('sq-28'))) + const Offset(1, 1), timeStamp: const Duration(milliseconds: 100));
    await g.up();
    await t.pumpAndSettle();
    expect(find.text('Letzter Zug: e2–e4'), findsOneWidget);
  });

  testWidgets('Schach: Matt wird erkannt und eingetragen', (t) async {
    tester(t);
    await t.pumpWidget(MaterialApp(home: ChessPage(fen: '6k1/5ppp/8/8/8/8/8/R3K3 w - - 0 1', ai: (fen, level) async => null)));
    await t.pump();
    await t.tap(find.byKey(const Key('sq-0')));
    await t.pump();
    await t.tap(find.byKey(const Key('sq-56')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 600));
    expect(find.text('Gewonnen!'), findsOneWidget);
  });

  testWidgets('Dame: Zug per Antippen, Computer antwortet', (t) async {
    tester(t);
    await t.pumpWidget(MaterialApp(home: DamePage(ai: (b, side, level) async => [sq('b6'), sq('a5')])));
    await t.pump();
    // c3 (18) → d4 (27)
    await t.tap(find.byKey(const Key('sq-18')));
    await t.pump();
    expect(find.byKey(const Key('dot-27')), findsOneWidget);
    await t.tap(find.byKey(const Key('sq-27')));
    await t.pumpAndSettle();
    expect(find.text('Du bist dran.'), findsOneWidget);
    expect(find.byKey(const Key('dame-undo')), findsOneWidget);
  });

  testWidgets('Spiele-Auswahl zeigt Schach und Dame', (t) async {
    tester(t);
    await t.pumpWidget(const MaterialApp(home: GamesPage()));
    expect(find.byKey(const Key('game-schach')), findsOneWidget);
    expect(find.byKey(const Key('game-dame')), findsOneWidget);
  });
}

class _MemStore implements ImageStore {
  final files = <String, Uint8List>{};

  @override
  Future<List<String>> list() async => files.keys.toList();

  @override
  Future<Uint8List?> read(String file) async => files[file];

  @override
  Future<void> write(String file, Uint8List bytes) async => files[file] = bytes;

  @override
  Future<void> delete(String file) async => files.remove(file);
}

void tester(WidgetTester t) {
  t.view.physicalSize = const Size(412 * 3, 2400);
  t.view.devicePixelRatio = 3;
  addTearDown(t.view.reset);

}
