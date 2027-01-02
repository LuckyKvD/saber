import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/flavor_config.dart';
import 'package:saber/data/games/saved_games.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/pages/games/offiziersskat_page.dart';

void main() {
  setUpAll(FlavorConfig.setupFromEnvironment);

  testWidgets('Ansagen, ausspielen, Computer antwortet, Partie ist gemerkt', (t) async {
    stows.savedGames.value = '';
    stows.skatVoice.value = false;
    stows.gameSound.value = false;
    t.view.physicalSize = const Size(800, 1300);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(const MaterialApp(home: OffiziersskatPage(seed: 7, resumeLast: false, aiDelay: Duration(milliseconds: 10))));
    await t.pump();
    await t.tap(find.byKey(const Key('offskat-kind-grand')));
    await t.pump();
    expect(find.text('Du bist dran'), findsOneWidget);
    for (var i = 0; i < 8; i++) {
      await t.tap(find.byKey(Key('off-0-$i')), warnIfMissed: false);
      await t.pump();
      if (find.text('Du bist dran').evaluate().isEmpty) break;
    }
    for (var i = 0; i < 10; i++) {
      await t.pump(const Duration(milliseconds: 20));
    }
    expect(SavedGames.all(game: 'offskat'), hasLength(1));
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
  });
}
