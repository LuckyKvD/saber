import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:saber/components/launcher/favorites_sheet.dart';
import 'package:saber/data/flavor_config.dart';
import 'package:saber/data/launcher/launcher_api.dart';

void main() {
  setUpAll(FlavorConfig.setup);

  testWidgets('Schnellauswahl: langes Drücken, „Verschieben“, Zielplatz antippen', (tester) async {
    LauncherApi.apps.value = [
      for (final n in ['a', 'b']) LauncherApp.fromMap({'package': 'p.$n', 'class': 'c', 'label': 'App $n', 'profile': 0, 'work': false}),
    ];
    LauncherApi.setFavorites(['p.a', 'p.b']);
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: FavoritesSheet())));
    await tester.longPress(find.byKey(const Key('fav-sheet-p.a')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('app-move')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('fav-sheet-p.b')));
    await tester.pumpAndSettle();
    expect(LauncherApi.favorites.value, ['p.b', 'p.a']);
    LauncherApi.apps.value = const [];
  });

  testWidgets('Schnellauswahl: „Alle Apps“ schließt mit true', (tester) async {
    bool? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(key: const Key('open'), onPressed: () async => result = await showFavoritesSheet(context), child: const Text('x')),
          ),
        ),
      ),
    );
    await tester.tap(find.byKey(const Key('open')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('favorites-sheet')), findsOneWidget);
    await tester.tap(find.byKey(const Key('fav-sheet-all')));
    await tester.pumpAndSettle();
    expect(result, isTrue);
  });
}
