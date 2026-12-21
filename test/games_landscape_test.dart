import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/flavor_config.dart';
import 'package:saber/pages/games/skat_page.dart';
import 'package:saber/pages/games/solitaer_page.dart';

void main() {
  setUpAll(FlavorConfig.setupFromEnvironment);

  test('Solitär: Hochformat bestimmt die Breite, Querformat die Höhe', () {
    // Tablet hochkant: unverändert Breite / 7
    expect(solitaerCardWidth(800, 1200), closeTo((800 - 48) / 7, 0.001));
    // Tablet quer: Höhe begrenzt, Karte deutlich kleiner als die Breite hergäbe
    final land = solitaerCardWidth(1280, 700);
    expect(land, lessThan((1280 - 48) / 7));
    expect(land * 1.4, lessThanOrEqualTo(700 * 0.24 + 0.01));
    // ungültige Höhe: nur Breite
    expect(solitaerCardWidth(800, double.infinity), closeTo((800 - 48) / 7, 0.001));
  });

  test('Skat: Kartenbreite wird nach oben begrenzt, bleibt aber lesbar', () {
    expect(skatClampCard(110, 200), 110);
    expect(skatClampCard(110, 70), 70);
    expect(skatClampCard(110, 10), 36);
    expect(skatClampCard(30, 10), 30);
    expect(skatClampCard(110, double.infinity), 110);
  });

  testWidgets('Solitär im Querformat: Tisch baut ohne Überlauf, Stapel steht mittig', (t) async {
    await t.binding.setSurfaceSize(const Size(1280, 640));
    addTearDown(() => t.binding.setSurfaceSize(null));
    await t.pumpWidget(const MaterialApp(home: SolitaerPage(seed: 7)));
    await t.pump();
    expect(t.takeException(), isNull);
    final stock = t.getRect(find.byKey(const Key('solitaer-stock')));
    expect(stock.height, lessThan(640 * 0.3));
    final col0 = t.getRect(find.byKey(const Key('solitaer-0-0')));
    expect(col0.left, greaterThan(100));
  });
}

