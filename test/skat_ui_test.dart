import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/flavor_config.dart';
import 'package:saber/data/games/game_stats.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/pages/games/game_icons.dart';
import 'package:saber/pages/games/games_page.dart';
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
    stows.skatPlayers.value = '';
    stows.skatKontra.value = false;
    stows.skatBock.value = false;
    stows.skatRamsch.value = false;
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

  testWidgets('Spieleübersicht: acht Kacheln mit eigenem Symbol je Spiel', (t) async {
    phone(t);
    await t.pumpWidget(const MaterialApp(home: GamesPage()));
    await t.pump();
    for (final k in ['solitaer', 'maumau', 'skat', 'schach', 'dame', 'ludo', 'schebulon', 'backgammon']) {
      expect(find.byKey(Key('game-$k')), findsOneWidget, reason: k);
    }
    expect(find.byType(GameIcon), findsNWidgets(GameIconKind.values.length));
  });

  testWidgets('Skat: Regeln per Fragezeichen', (t) async {
    phone(t);
    await t.pumpWidget(const MaterialApp(home: SkatPage(seed: 5, aiDelay: Duration.zero)));
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    await t.tap(find.byKey(const Key('skat-rules-btn')));
    await t.pumpAndSettle();
    expect(find.text('Reihenfolge'), findsOneWidget);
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
          if (find.byKey(k).evaluate().isEmpty) continue;
          // Karten überlappen: nur der linke Teil jeder Karte ist antippbar.
          await t.tapAt(t.getTopLeft(find.byKey(k)) + const Offset(10, 30));
          await t.pump();
          if (find.text('Du bist dran.').evaluate().isEmpty) break;
        }
      }
    }
    final status = find.byKey(const Key('skat-status')).evaluate().isEmpty ? '?' : t.widget<Text>(find.byKey(const Key('skat-status'))).data;
    final log = find.byKey(const Key('skat-log')).evaluate().isEmpty ? '?' : t.widget<Text>(find.byKey(const Key('skat-log'))).data;
    final info = find.byKey(const Key('skat-game-info')).evaluate().isEmpty ? '-' : t.widget<Text>(find.byKey(const Key('skat-game-info'))).data;
    expect(done, isTrue, reason: 'Das Spiel kam nicht zu Ende. Status: $status | Log: $log | Info: $info');
    final s = GameStats.parse(stows.gameStats.value).skat;
    expect(s.games, 1);
    await t.pump(const Duration(seconds: 7));
  });

  testWidgets('Skat: mit Kontra und Re fragt das Spiel vor der ersten Karte', (t) async {
    phone(t);
    stows.skatKontra.value = true;
    await t.pumpWidget(const MaterialApp(home: SkatPage(seed: 11, aiDelay: Duration.zero)));
    var done = false, sawWindow = false, sawGame = false, sawKontra = false;
    for (var i = 0; i < 1500 && !done; i++) {
      await t.pump(const Duration(milliseconds: 20));
      if (has('skat-game-info')) {
        sawGame = true;
        if (t.widget<Text>(find.byKey(const Key('skat-game-info'))).data!.contains('Kontra')) sawKontra = true;
      }
      if (has('skat-result') || has('skat-again') || has('skat-next')) {
        done = true;
        break;
      }
      if (has('skat-kontra')) {
        sawWindow = true;
        await t.tap(find.byKey(const Key('skat-kontra')));
        continue;
      }
      if (has('skat-re-pass')) {
        await t.tap(find.byKey(const Key('skat-re-pass')));
        continue;
      }
      if (has('skat-kontra-pass')) {
        await t.tap(find.byKey(const Key('skat-kontra-pass')));
        continue;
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
          if (find.byKey(k).evaluate().isEmpty) continue;
          await t.tapAt(t.getTopLeft(find.byKey(k)) + const Offset(10, 30));
          await t.pump();
          if (find.text('Du bist dran.').evaluate().isEmpty) break;
        }
      }
    }
    expect(done, isTrue, reason: 'Das Spiel kam nicht zu Ende');
    if (sawGame) {
      expect(sawWindow, isTrue, reason: 'Das Kontra-Fenster fehlte');
      expect(sawKontra, isTrue, reason: 'Kontra stand nicht in der Spielinfo');
    }
    await t.pump(const Duration(seconds: 7));
  });

  testWidgets('Skat: Spieler festlegen, Namen und Bilder-Kreise', (t) async {
    phone(t);
    await t.pumpWidget(const MaterialApp(home: SkatPage(seed: 5, aiDelay: Duration.zero)));
    await t.pump();
    await t.tap(find.byKey(const Key('skat-menu')));
    await t.pumpAndSettle();
    await t.tap(find.text('Spieler festlegen …'));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('skat-players')), findsOneWidget);
    for (var i = 0; i < 3; i++) {
      expect(find.byKey(Key('skat-player-img-$i')), findsOneWidget);
    }
    await t.enterText(find.byKey(const Key('skat-player-name-0')), 'Max');
    await t.enterText(find.byKey(const Key('skat-player-name-1')), 'Oma');
    await t.tap(find.byKey(const Key('skat-players-ok')));
    await t.pumpAndSettle();
    expect(stows.skatPlayers.value, contains('Max'));
    expect(stows.skatPlayers.value, contains('Oma'));
    expect(find.textContaining('Max'), findsWidgets);
  });
}
