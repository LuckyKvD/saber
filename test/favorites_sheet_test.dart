import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:saber/components/launcher/favorites_sheet.dart';

void main() {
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
