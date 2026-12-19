import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/card_images.dart';
import 'package:saber/data/figure_images.dart';
import 'package:saber/data/flavor_config.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/data/games/backgammon.dart';
import 'package:saber/pages/games/backgammon_page.dart';
import 'package:saber/pages/games/chess_page.dart';
import 'package:saber/pages/games/dame_page.dart';
import 'package:saber/pages/games/figure_image.dart';
import 'package:saber/pages/games/games_page.dart';
import 'package:saber/pages/games/ludo_page.dart';

class MemStore implements CardStore {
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

final png = base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==');

Uint8List zipOf(Iterable<String> names) {
  final a = Archive();
  for (final n in names) {
    a.addFile(ArchiveFile(n, png.length, png));
  }
  return Uint8List.fromList(ZipEncoder().encode(a));
}

List<String> ludoSet() => [for (final c in FigureImages.ludoColors) for (var i = 1; i <= 4; i++) 'ludo_${c}_$i.webp'];
List<String> schachSet() => [for (final c in ['w', 's']) for (final t in FigureImages.chessTypes) 'schach_${c}_$t.webp'];
List<String> dameSet() => [for (final c in ['w', 's']) for (final t in ['1', '2', '3', 'dame']) 'dame_${c}_$t.webp'];

List<String> bgSet() => [for (final c in ['w', 's']) for (var i = 1; i <= 6; i++) 'bg_${c}_$i.webp'];

void tester(WidgetTester t) {
  t.view.physicalSize = const Size(412 * 3, 2400);
  t.view.devicePixelRatio = 3;
  addTearDown(t.view.reset);
}

void main() {
  setUpAll(FlavorConfig.setupFromEnvironment);

  late MemStore store;
  setUp(() {
    store = MemStore();
    FigureImages.instance.useStore(store);
    stows.figureStyle.value = 0;
    stows.savedGames.value = '';
  });

  test('Namen der Figuren', () {
    expect(FigureImages.ludoName(0, 0), 'ludo_rot_1');
    expect(FigureImages.ludoName(1, 3), 'ludo_blau_4');
    expect(FigureImages.ludoName(2, 1), 'ludo_gelb_2');
    expect(FigureImages.ludoName(3, 2), 'ludo_gruen_3');
    expect(FigureImages.chessName(true, 6), 'schach_w_k');
    expect(FigureImages.chessName(false, 2), 'schach_s_s');
    expect(FigureImages.chessName(true, 1), 'schach_w_b');
    expect(FigureImages.chessName(false, 5), 'schach_s_d');
    expect(FigureImages.chessName(true, 4), 'schach_w_t');
    expect(FigureImages.chessName(true, 3), 'schach_w_l');
    expect(FigureImages.dameName(true, king: true), 'dame_w_dame');
    expect(FigureImages.dameName(false, variant: 4), 'dame_s_2');
  });

  test('Dateinamen aus dem ZIP', () {
    expect(FigureImages.nameFromEntry('x/Ludo_Rot_1.WEBP'), 'ludo_rot_1');
    expect(FigureImages.nameFromEntry('schach_w_k.png'), 'schach_w_k');
    expect(FigureImages.nameFromEntry('dame_s_dame.jpg'), 'dame_s_dame');
    expect(FigureImages.nameFromEntry('ludo_rot_5.webp'), isNull);
    expect(FigureImages.nameFromEntry('schach_x_k.webp'), isNull);
    expect(FigureImages.nameFromEntry('dame_w_4.webp'), isNull);
    expect(FigureImages.nameFromEntry('ludo_rot_1.txt'), isNull);
  });

  test('Voller Satz wird eingelesen', () async {
    final r = await FigureImages.instance.importZip(zipOf([...ludoSet(), ...schachSet(), ...dameSet()]));
    expect((r.ludo, r.schach, r.dame), (16, 12, 8));
    expect(FigureImages.instance.hasLudo && FigureImages.instance.hasSchach && FigureImages.instance.hasDame, isTrue);
    expect(store.files.length, 36);
    expect(store.files.keys, contains('dame_w_dame.img'));
  });

  test('Ein einzelnes Spiel reicht, Halbes nicht', () async {
    await FigureImages.instance.importZip(zipOf(dameSet()));
    expect(FigureImages.instance.hasDame, isTrue);
    expect(FigureImages.instance.hasLudo, isFalse);
    expect(FigureImages.instance.any, isTrue);
    final half = ludoSet()..removeLast();
    expect(() => FigureImages.instance.importZip(zipOf(half)), throwsA(isA<FormatException>()));
    expect(store.files.length, 8);
    expect(() => FigureImages.instance.importZip(Uint8List.fromList([9, 9, 9])), throwsA(isA<FormatException>()));
  });

  test('Satz löschen', () async {
    await FigureImages.instance.importZip(zipOf(ludoSet()));
    await FigureImages.instance.removeAll();
    expect(FigureImages.instance.any, isFalse);
    expect(store.files, isEmpty);
  });

  testWidgets('FigureImage zeigt Bild nur bei Stil 1 und vorhandenem Bild', (t) async {
    tester(t);
    await t.runAsync(() => FigureImages.instance.importZip(zipOf(schachSet())));
    await t.pumpWidget(const MaterialApp(home: Scaffold(body: Row(children: [FigureImage(name: 'schach_w_k', size: 60, fallback: Text('gezeichnet'))]))));
    expect(find.text('gezeichnet'), findsOneWidget);
    stows.figureStyle.value = 1;
    await t.pump();
    expect(find.byKey(const Key('figure-schach_w_k')), findsOneWidget);
    expect(find.text('gezeichnet'), findsNothing);
  });

  testWidgets('FigureImage ohne passendes Bild bleibt gezeichnet', (t) async {
    tester(t);
    await t.runAsync(() => FigureImages.instance.importZip(zipOf(schachSet())));
    stows.figureStyle.value = 1;
    await t.pumpWidget(const MaterialApp(home: Scaffold(body: Row(children: [FigureImage(name: 'ludo_rot_1', size: 60, fallback: Text('gezeichnet'))]))));
    expect(find.text('gezeichnet'), findsOneWidget);
  });

  testWidgets('Ludo zeigt Bildfiguren', (t) async {
    tester(t);
    await t.runAsync(() => FigureImages.instance.importZip(zipOf(ludoSet())));
    stows.figureStyle.value = 1;
    await t.pumpWidget(const MaterialApp(home: LudoPage(seed: 3, aiDelay: Duration.zero, rollTime: Duration.zero)));
    await t.pump();
    expect(find.byKey(const Key('figure-ludo_rot_1')), findsOneWidget);
    expect(find.byKey(const Key('figure-ludo_blau_4')), findsOneWidget);
  });

  testWidgets('Figuren-Dialog zeigt den Stand je Spiel', (t) async {
    tester(t);
    await t.pumpWidget(const MaterialApp(home: GamesPage()));
    await t.tap(find.byKey(const Key('games-figures')));
    await t.pumpAndSettle();
    expect(find.textContaining('Noch kein Figurensatz'), findsOneWidget);
    await t.runAsync(() => FigureImages.instance.importZip(zipOf([...ludoSet(), ...dameSet()])));
    await t.pump();
    expect(find.textContaining('Ludo: komplett'), findsOneWidget);
    expect(find.textContaining('Schach: fehlt'), findsOneWidget);
    expect(find.textContaining('Dame: komplett'), findsOneWidget);
    await t.tap(find.text('Bildfiguren'));
    await t.pump();
    expect(stows.figureStyle.value, 1);
  });

  test('Backgammon-Satz wird erkannt', () async {
    expect(FigureImages.bgName(true, 4), 'bg_w_4');
    expect(FigureImages.bgName(false, 2), 'bg_s_2');
    expect(FigureImages.nameFromEntry('bg_w_7.webp'), isNull);
    final r = await FigureImages.instance.importZip(zipOf(bgSet()));
    expect(r.backgammon, 12);
    expect(FigureImages.instance.hasBg, isTrue);
    expect(FigureImages.instance.any, isTrue);
  });

  testWidgets('Backgammon zeigt Bildfiguren auf den obersten Steinen', (t) async {
    tester(t);
    await t.runAsync(() => FigureImages.instance.importZip(zipOf(bgSet())));
    stows.figureStyle.value = 1;
    final g = Backgammon.start()..setDice(3, 1);
    await t.pumpWidget(MaterialApp(home: BackgammonPage(start: g, resumeLast: false, rng: Random(1), aiDelay: Duration.zero, rollTime: Duration.zero)));
    await t.pump();
    await t.pump();
    // Weiß: Turm auf Punkt 13 (5 Steine), Dauerläufer auf Punkt 8 (3 Steine). Schwarz: Türsteher auf Punkt 1 (2 Steine).
    expect(find.byKey(const Key('figure-bg_w_4')), findsWidgets);
    expect(find.byKey(const Key('figure-bg_w_1')), findsWidgets);
    expect(find.byKey(const Key('figure-bg_s_2')), findsWidgets);
  });

  test('Mehrere ZIPs ergänzen sich', () async {
    await FigureImages.instance.importZip(zipOf(ludoSet()));
    await FigureImages.instance.importZip(zipOf(schachSet()));
    await FigureImages.instance.importZip(zipOf(bgSet()));
    await FigureImages.instance.importZip(zipOf(['hand_oben.webp', 'hand_rechts.webp', 'hand_links.webp', 'hand_unten.webp']));
    final f = FigureImages.instance;
    expect(f.hasLudo && f.hasSchach && f.hasBg && f.hasHands, isTrue);
    expect(f.hasDame, isFalse);
    // Unvollständige Gruppe neben einer vollständigen wird nicht übernommen.
    await f.importZip(zipOf([...dameSet(), ...ludoSet().take(3)]));
    expect(f.hasDame && f.hasLudo, isTrue);
    expect(f.ludo, 16);
  });

  test('Brettbilder werden eingelesen und ergänzen den Rest', () async {
    await FigureImages.instance.importZip(zipOf(dameSet()));
    final r = await FigureImages.instance.importZip(zipOf(['brett_ludo.webp', 'brett_backgammon.webp']));
    expect(FigureImages.instance.boards, 2);
    expect(FigureImages.instance.hasFile('brett_ludo'), isTrue);
    expect(FigureImages.instance.hasDame, isTrue);
    expect(r.skipped, 0);
  });

  test('Sperrstein-Brettbild wird als Brett erkannt', () async {
    final r = await FigureImages.instance.importZip(zipOf(['brett_sperrstein.webp']));
    expect(FigureImages.instance.hasFile('brett_sperrstein'), isTrue);
    expect(FigureImages.instance.boards, greaterThanOrEqualTo(1));
    expect(r.skipped, 0);
  });

  testWidgets('Backgammon zeigt das Bildbrett nur, wenn eingeschaltet und eingelesen', (t) async {
    tester(t);
    await t.runAsync(() => FigureImages.instance.importZip(zipOf(['brett_backgammon.webp'])));
    stows.boardStyle.value = 0;
    final g = Backgammon.start()..setDice(3, 1);
    await t.pumpWidget(MaterialApp(home: BackgammonPage(start: g, resumeLast: false, rng: Random(1), aiDelay: Duration.zero, rollTime: Duration.zero)));
    await t.pump();
    expect(find.byType(BoardSkin), findsNothing);
    stows.boardStyle.value = 1;
    await t.pumpWidget(MaterialApp(home: BackgammonPage(start: Backgammon.start()..setDice(3, 1), resumeLast: false, rng: Random(1), aiDelay: Duration.zero, rollTime: Duration.zero)));
    await t.pump();
    expect(find.byType(BoardSkin), findsOneWidget);
    stows.boardStyle.value = 0;
  });

  testWidgets('Schach und Dame zeigen das Bildbrett nur, wenn eingeschaltet und eingelesen', (t) async {
    tester(t);
    await t.runAsync(() => FigureImages.instance.importZip(zipOf(['brett_schach.webp', 'brett_dame.webp'])));
    stows.boardStyle.value = 0;
    await t.pumpWidget(MaterialApp(home: ChessPage(ai: (fen, level) async => null)));
    await t.pump();
    expect(find.byType(BoardSkin), findsNothing);
    stows.boardStyle.value = 1;
    await t.pumpWidget(MaterialApp(home: ChessPage(ai: (fen, level) async => null)));
    await t.pump();
    expect(find.byType(BoardSkin), findsOneWidget);
    await t.pumpWidget(MaterialApp(home: DamePage(ai: (b, side, level) async => null)));
    await t.pump();
    expect(find.byType(BoardSkin), findsOneWidget);
    stows.boardStyle.value = 0;
  });
}
