import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/flavor_config.dart';
import 'package:saber/data/games/game_stats.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/pages/games/skat_page.dart';

void phone(WidgetTester t) {
  t.view.physicalSize = const Size(412 * 3, 2400);
  t.view.devicePixelRatio = 3;
  addTearDown(t.view.reset);
}

bool has(String key) => find.byKey(Key(key)).evaluate().isNotEmpty;

void main() {
  setUpAll(FlavorConfig.setupFromEnvironment);
  setUp(() {
    stows.skatSave.value = '';
    stows.gameStats.value = '';
    stows.maumauName.value = 'Testerin';
  });

  testWidgets('Skat: zwei Gegner, zehn Karten, Status und Spielliste', (t) async {
    phone(t);
    await t.pumpWidget(const MaterialApp(home: SkatPage(seed: 5, aiDelay: Duration.zero)));
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    expect(find.byKey(const Key('skat-opp-1')), findsOneWidget);
    expect(find.byKey(const Key('skat-opp-2')), findsOneWidget);
    expect(find.byKey(const Key('skat-status')), findsOneWidget);
    expect(find.byKey(const Key('skat-series')), findsOneWidget);
    var cards = 0;
    for (final e in find.byWidgetPredicate((w) => w.key.toString().contains('skat-card-')).evaluate()) {
      if (e.widget.key.toString().contains('skat-card-')) cards++;
    }
    expect(cards, 10);
  });

  testWidgets('Skat: Regeln per Fragezeichen', (t) async {
    phone(t);
    await t.pumpWidget(const MaterialApp(home: SkatPage(seed: 5, aiDelay: Duration.zero)));
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    await t.tap(find.byKey(const Key('skat-rules-btn')));
    await t.pumpAndSettle();
    expect(find.textContaining('Wertung (Turnier)'), findsOneWidget);
  });

  testWidgets('Skat: ein ganzes Spiel, der Mensch passt immer bzw. spielt die erste erlaubte Karte', (t) async {
    phone(t);
    await t.pumpWidget(const MaterialApp(home: SkatPage(seed: 11, aiDelay: Duration.zero)));
    var done = false;
    for (var i = 0; i < 1500 && !done; i++) {
      await t.pump(const Duration(milliseconds: 20));
      if (has('skat-result') || has('skat-again') || has('skat-next')) {
        done = true;
        break;
      }
      if (has('skat-forced-pass')) {
        await t.tap(find.byKey(const Key('skat-forced-pass')));
        continue;
      }
      if (has('skat-pass')) {
        await t.tap(find.byKey(const Key('skat-pass')));
        continue;
      }
      if (has('skat-take')) {
        await t.tap(find.byKey(const Key('skat-take')));
        continue;
      }
      if (find.text('Du bist dran.').evaluate().isNotEmpty) {
        final cards = find.byWidgetPredicate((w) => w.key.toString().contains('skat-card-')).evaluate().map((e) => e.widget.key!).toList();
        for (final k in cards) {
          await t.tap(find.byKey(k), warnIfMissed: false);
          await t.pump();
          if (find.text('Du bist dran.').evaluate().isEmpty) break;
        }
      }
    }
    expect(done, isTrue, reason: 'Das Spiel kam nicht zu Ende');
    final s = GameStats.parse(stows.gameStats.value).skat;
    expect(s.games, 1);
    await t.pump(const Duration(seconds: 7));
  });
}
