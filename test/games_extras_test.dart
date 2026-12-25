import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/flavor_config.dart';
import 'package:saber/data/games/game_apps.dart';
import 'package:saber/data/games/game_stats.dart';
import 'package:saber/data/games/ludo.dart';
import 'package:saber/data/games/saved_games.dart';
import 'package:saber/data/launcher/launcher_api.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/pages/games/duel_common.dart';
import 'package:saber/pages/games/games_page.dart';
import 'package:saber/pages/games/ludo_page.dart';
import 'package:saber/pages/games/win_celebration.dart';

void tester(WidgetTester t) {
  t.view.physicalSize = const Size(412 * 3, 2400);
  t.view.devicePixelRatio = 3;
  addTearDown(t.view.reset);
}

LauncherApp app(String p, String label) => LauncherApp(package: p, cls: 'Main', label: label, profile: 0, work: false);

void main() {
  setUpAll(FlavorConfig.setupFromEnvironment);

  group('Spiele-Regal (Logik)', () {
    test('parse/encode, add ohne Doppelte, remove', () {
      expect(GameApps.parse(''), isEmpty);
      expect(GameApps.parse('kaputt'), isEmpty);
      final l = GameApps.add(['a'], ['b', 'a', 'c']);
      expect(l, ['a', 'b', 'c']);
      expect(GameApps.parse(GameApps.encode(l)), l);
      expect(GameApps.remove(l, 'b'), ['a', 'c']);
    });

    test('move wie ReorderableListView', () {
      expect(GameApps.move(['a', 'b', 'c'], 0, 3), ['b', 'c', 'a']);
      expect(GameApps.move(['a', 'b', 'c'], 2, 0), ['c', 'a', 'b']);
      expect(GameApps.move(['a', 'b', 'c'], 1, 2), ['a', 'b', 'c']);
      expect(GameApps.move(['a'], 5, 0), ['a']);
    });
  });

  group('Ludo: Stärke und Bestenliste', () {
    Ludo setup(int level, int seed) {
      final g = Ludo([0, 1], seed: seed)..level = level;
      g.pos[0][0] = 5;
      g.pos[0][1] = 20;
      g.pos[1][0] = 38; // steht auf Feld 8 der Schleife
      g.rollDie(force: 3);
      return g;
    }

    test('Schwer schlägt immer, wenn es geht', () {
      for (var seed = 0; seed < 30; seed++) {
        final g = setup(3, seed);
        expect(g.aiChoose(g.options), 0, reason: 'seed $seed');
      }
    });

    test('Leicht wählt oft anders', () {
      var other = 0;
      for (var seed = 0; seed < 60; seed++) {
        final g = setup(1, seed);
        if (g.aiChoose(g.options) != 0) other++;
      }
      expect(other, greaterThan(5));
    });

    test('Stufe wird gespeichert und geladen', () {
      final g = Ludo([0, 1], seed: 1)..level = 3;
      expect(Ludo.fromJson(g.toJson())!.level, 3);
      final j = g.toJson()..remove('lv');
      expect(Ludo.fromJson(j)!.level, 2);
    });

    test('Statistik: Menschen und Computerstufe', () {
      final s = GameStats();
      s.ludoDone(humans: ['Anna', 'Ben'], winner: 'Anna', level: 2);
      s.ludoDone(humans: ['Anna', 'Ben'], winner: 'Anna', level: 2);
      s.ludoDone(humans: ['Anna', 'Ben'], winner: null, level: 2);
      s.ludoDone(humans: ['Anna'], winner: 'Anna');
      expect(s.duel('ludo2').won, 2);
      expect(s.duel('ludo2').lost, 1);
      final p = s.ludoPlayers();
      expect(p.first.key, 'Anna');
      expect(p.first.value.won, 3);
      expect(p.first.value.played, 4);
      expect(p.first.value.bestStreak, 2);
      final back = GameStats.parse(s.toJson());
      expect(back.ludoPlayers().length, 2);
      expect(back.duel('ludo2').won, 2);
    });

    test('Nur 30 Spielernamen bleiben', () {
      final s = GameStats();
      for (var i = 0; i < 40; i++) {
        s.ludoDone(humans: ['P$i'], winner: 'P$i');
      }
      expect(s.ludoPlayers().length, 30);
    });
  });

  group('Oberfläche', () {
    setUp(() {
      stows.savedGames.value = '';
      stows.gameStats.value = '';
      stows.gameApps.value = '';
      LauncherApi.apps.value = const [];
    });
    tearDown(() {
      stows.gameApps.value = '';
      LauncherApi.apps.value = const [];
    });

    testWidgets('Regal zeigt gewählte Apps in gespeicherter Reihenfolge', (t) async {
      tester(t);
      LauncherApi.apps.value = [app('a.emu', 'Emu A'), app('b.game', 'Spiel B'), app('c.other', 'Andere')];
      stows.gameApps.value = GameApps.encode(['b.game', 'a.emu']);
      await t.pumpWidget(const MaterialApp(home: GamesPage()));
      await t.pumpAndSettle();
      final b = t.getTopLeft(find.byKey(const Key('game-app-b.game')));
      final a = t.getTopLeft(find.byKey(const Key('game-app-a.emu')));
      expect(b.dx, lessThan(a.dx));
      expect(find.byKey(const Key('game-app-c.other')), findsNothing);
    });

    testWidgets('App-Regal steht unten fest, ohne zu scrollen erreichbar', (t) async {
      tester(t);
      await t.pumpWidget(const MaterialApp(home: GamesPage()));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('game-apps-add')).hitTestable(), findsOneWidget);
      final before = t.getTopLeft(find.byKey(const Key('game-apps-add')));
      await t.drag(find.byKey(const Key('game-solitaer')), const Offset(0, -200));
      await t.pumpAndSettle();
      expect(t.getTopLeft(find.byKey(const Key('game-apps-add'))), before);
    });

    testWidgets('Apps hinzufügen, anordnen und entfernen', (t) async {
      tester(t);
      LauncherApi.apps.value = [app('a.emu', 'Emu A'), app('b.game', 'Spiel B'), app('c.other', 'Andere')];
      await t.pumpWidget(const MaterialApp(home: GamesPage()));
      await t.pumpAndSettle();
      expect(find.textContaining('Noch nichts hier'), findsOneWidget);
      await t.ensureVisible(find.byKey(const Key('game-apps-add')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('game-apps-add')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('game-pick-b.game')));
      await t.pump();
      await t.tap(find.byKey(const Key('game-pick-a.emu')));
      await t.pump();
      await t.tap(find.byKey(const Key('game-app-picker-ok')));
      await t.pumpAndSettle();
      expect(GameApps.parse(stows.gameApps.value).toSet(), {'a.emu', 'b.game'});
      expect(find.byKey(const Key('game-app-a.emu')), findsOneWidget);

      await t.ensureVisible(find.byKey(const Key('game-apps-arrange')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('game-apps-arrange')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('game-apps-reorder')), findsOneWidget);
      await t.ensureVisible(find.byKey(const Key('game-app-remove-a.emu')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('game-app-remove-a.emu')));
      await t.pumpAndSettle();
      expect(GameApps.parse(stows.gameApps.value), ['b.game']);
    });

    testWidgets('Regal: langes Drücken öffnet das Menü, „Verschieben“ und Zielplatz antippen', (t) async {
      tester(t);
      LauncherApi.apps.value = [app('a.emu', 'Emu A'), app('b.game', 'Spiel B')];
      stows.gameApps.value = GameApps.encode(['a.emu', 'b.game']);
      await t.pumpWidget(const MaterialApp(home: GamesPage()));
      await t.pumpAndSettle();
      final first = find.byKey(const Key('game-app-a.emu'));
      await t.ensureVisible(first);
      await t.pumpAndSettle();
      await t.longPress(first);
      await t.pumpAndSettle();
      expect(find.byKey(const Key('app-favorite-toggle')), findsOneWidget);
      expect(find.byKey(const Key('app-icon-change')), findsNothing);
      await t.tap(find.byKey(const Key('app-move')));
      await t.pumpAndSettle();
      await t.ensureVisible(find.byKey(const Key('game-app-b.game')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('game-app-b.game')));
      await t.pumpAndSettle();
      expect(GameApps.parse(stows.gameApps.value), ['b.game', 'a.emu']);
    });

    testWidgets('Fehlende App fällt aus dem Regal, bleibt aber gespeichert', (t) async {
      tester(t);
      LauncherApi.apps.value = [app('b.game', 'Spiel B')];
      stows.gameApps.value = GameApps.encode(['weg.app', 'b.game']);
      await t.pumpWidget(const MaterialApp(home: GamesPage()));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('game-app-b.game')), findsOneWidget);
      expect(GameApps.parse(stows.gameApps.value), ['weg.app', 'b.game']);
    });

    testWidgets('Gewinn-Bildschirm hat Feuerwerk und Strahlen', (t) async {
      tester(t);
      await t.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (c) => TextButton(key: const Key('open'), onPressed: () => showWinCelebration(c, title: 'Anna gewinnt!', lines: const ['x'], againKey: const Key('again')), child: const Text('go')),
          ),
        ),
      );
      await t.tap(find.byKey(const Key('open')));
      await t.pump(const Duration(milliseconds: 1500));
      expect(find.byKey(const Key('win-fireworks')), findsOneWidget);
      expect(find.byKey(const Key('win-rays')), findsOneWidget);
      await t.pump(const Duration(seconds: 6));
      await t.tap(find.byKey(const Key('again')));
      await t.pumpAndSettle();
    });

    testWidgets('Menschen-Sieg zeigt den Gewinn-Bildschirm', (t) async {
      tester(t);
      await t.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (c) => TextButton(key: const Key('open'), onPressed: () => showHumanEnd(c, title: 'Weiß gewinnt!', reason: 'Matt', againKey: const Key('again'), celebrate: true), child: const Text('go')),
          ),
        ),
      );
      await t.tap(find.byKey(const Key('open')));
      await t.pump(const Duration(milliseconds: 600));
      expect(find.byKey(const Key('win-confetti')), findsOneWidget);
      await t.pump(const Duration(seconds: 7));
      await t.tap(find.byKey(const Key('again')));
      await t.pumpAndSettle();
    });

    testWidgets('Ludo: Stufe im Neues-Spiel-Dialog landet in der Partie', (t) async {
      tester(t);
      await t.pumpWidget(const MaterialApp(home: LudoPage(seed: 3, aiDelay: Duration.zero, rollTime: Duration.zero)));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('ludo-menu')));
      await t.pumpAndSettle();
      await t.tap(find.text('Neues Spiel …'));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('ludo-level-3')));
      await t.pump();
      await t.tap(find.byKey(const Key('new-ludo-ok')));
      await t.pumpAndSettle();
      await t.pumpWidget(const SizedBox());
      final saved = SavedGames.last('ludo')!;
      expect((saved.extra!['g'] as Map)['lv'], 3);
    });

    testWidgets('Bestenliste zeigt Ludo-Spieler', (t) async {
      tester(t);
      final s = GameStats()..ludoDone(humans: ['Anna'], winner: 'Anna', level: 3);
      stows.gameStats.value = s.toJson();
      await t.pumpWidget(const MaterialApp(home: GamesPage()));
      await t.tap(find.byKey(const Key('games-stats')));
      await t.pumpAndSettle();
      await t.scrollUntilVisible(find.textContaining('Anna: 1 Siege aus 1 Partien'), 300, scrollable: find.descendant(of: find.byKey(const Key('game-stats-dialog')), matching: find.byType(Scrollable)).first);
      expect(find.textContaining('Anna: 1 Siege aus 1 Partien'), findsOneWidget);
    });
  });
}
