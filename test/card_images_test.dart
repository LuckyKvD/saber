import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/card_images.dart';
import 'package:saber/data/flavor_config.dart';
import 'package:saber/data/games/cards.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/pages/games/card_widgets.dart';
import 'package:saber/pages/games/games_page.dart';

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

List<String> fullSet({String folder = '', String ext = 'webp'}) => [
  for (final s in CardImages.suitNames)
    for (var r = 1; r <= 13; r++) '$folder${s}_${r.toString().padLeft(2, '0')}.$ext',
  for (final s in CardImages.suitNames) '${folder}back_$s.$ext',
  for (final s in CardImages.suitNames) '${folder}joker_$s.$ext',
];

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
    CardImages.instance.useStore(store);
    stows.cardStyle.value = 0;
    stows.cardBackSuit.value = 1;
    stows.cardBackImage.value = 0;
  });

  test('Dateinamen aus dem ZIP', () {
    expect(CardImages.nameFromEntry('karten/Kreuz_02.WEBP'), 'kreuz_02');
    expect(CardImages.nameFromEntry(r'a\b\herz_13.png'), 'herz_13');
    expect(CardImages.nameFromEntry('back_pik.jpg'), 'back_pik');
    expect(CardImages.nameFromEntry('herz_14.webp'), isNull);
    expect(CardImages.nameFromEntry('herz_00.webp'), isNull);
    expect(CardImages.nameFromEntry('foo_01.webp'), isNull);
    expect(CardImages.nameFromEntry('kreuz_02.txt'), isNull);
  });

  test('Dateiname einer Karte', () {
    expect(CardImages.faceName(const PlayingCard(Suit.hearts, 1)), 'herz_01');
    expect(CardImages.faceName(const PlayingCard(Suit.clubs, 12)), 'kreuz_12');
    expect(CardImages.faceName(const PlayingCard(Suit.diamonds, 7)), 'karo_07');
    expect(CardImages.faceName(const PlayingCard(Suit.spades, 10)), 'pik_10');
    expect(CardImages.backName(1), 'back_pik');
  });

  test('Voller Satz wird eingelesen und abgelegt', () async {
    final r = await CardImages.instance.importZip(zipOf(fullSet(folder: 'karten/')));
    expect(r.cards, 52);
    expect(r.backs, 4);
    expect(CardImages.instance.complete, isTrue);
    expect(CardImages.instance.hasBack(3), isTrue);
    expect(store.files.length, 60);
    expect(store.files.keys, contains('herz_01.img'));
    expect(CardImages.instance.face(const PlayingCard(Suit.hearts, 1)), isNotNull);
  });

  test('Unvollständiger Satz wird abgelehnt und lässt Vorhandenes in Ruhe', () async {
    await CardImages.instance.importZip(zipOf(fullSet()));
    expect(store.files.length, 60);
    final names = fullSet()..removeRange(0, 3);
    expect(() => CardImages.instance.importZip(zipOf(names)), throwsA(isA<FormatException>()));
    expect(store.files.length, 60);
    expect(() => CardImages.instance.importZip(Uint8List.fromList([1, 2, 3])), throwsA(isA<FormatException>()));
  });

  test('Satz löschen', () async {
    await CardImages.instance.importZip(zipOf(fullSet()));
    await CardImages.instance.removeAll();
    expect(CardImages.instance.faces, 0);
    expect(store.files, isEmpty);
  });

  testWidgets('Bildkarten erscheinen nur bei Stil 1', (t) async {
    tester(t);
    await t.runAsync(() => CardImages.instance.importZip(zipOf(fullSet())));
    const card = PlayingCard(Suit.hearts, 12);
    await t.pumpWidget(const MaterialApp(home: Scaffold(body: Row(children: [CardFace(card, width: 80)]))));
    expect(find.descendant(of: find.byType(CardFace), matching: find.byType(Image)), findsNothing);
    stows.cardStyle.value = 1;
    await t.pump();
    expect(find.descendant(of: find.byType(CardFace), matching: find.byType(Image)), findsOneWidget);
    stows.cardStyle.value = 0;
    await t.pump();
    expect(find.descendant(of: find.byType(CardFace), matching: find.byType(Image)), findsNothing);
  });

  testWidgets('Rückseite aus dem Satz, Bildersammlung hat Vorrang', (t) async {
    tester(t);
    await t.runAsync(() => CardImages.instance.importZip(zipOf(fullSet())));
    stows.cardStyle.value = 1;
    await t.pumpWidget(const MaterialApp(home: Scaffold(body: Row(children: [CardBack(width: 80)]))));
    expect(find.descendant(of: find.byType(CardBack), matching: find.byType(Image)), findsOneWidget);
    stows.cardBackImage.value = 5;
    await t.pump();
    expect(find.descendant(of: find.byType(CardBack), matching: find.byType(Image)), findsNothing);
    stows.cardBackImage.value = 0;
  });

  testWidgets('Karten-Dialog: ohne Satz kein Umschalten, mit Satz Rückseite wählbar', (t) async {
    tester(t);
    await t.pumpWidget(const MaterialApp(home: GamesPage()));
    await t.tap(find.byKey(const Key('games-cards')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('card-style-dialog')), findsOneWidget);
    expect(find.textContaining('Noch kein Kartensatz'), findsOneWidget);
    expect(find.byKey(const Key('card-back-0')), findsNothing);
    await t.runAsync(() => CardImages.instance.importZip(zipOf(fullSet())));
    await t.pump();
    expect(find.textContaining('Kartensatz da: 52 Karten, 4 Rückseiten'), findsOneWidget);
    await t.tap(find.byKey(const Key('card-back-2')));
    await t.pump();
    expect(stows.cardBackSuit.value, 2);
    await t.tap(find.text('Bildkarten'));
    await t.pump();
    expect(stows.cardStyle.value, 1);
  });
}
