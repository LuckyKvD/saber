import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/settings/settings_search.dart';
import 'package:saber/components/settings/settings_subtitle.dart';

void main() {
  test('Suche: Umlaute und Schreibweisen', () {
    expect(SettingsSearch.matches('Größe des Drachen', 'groesse'), isTrue);
    expect(SettingsSearch.matches('Größe des Drachen', 'grosse'), isTrue);
    expect(SettingsSearch.matches('Mobile Daten erlauben', 'mobil daten'), isTrue);
    expect(SettingsSearch.matches('Mobile Daten erlauben', 'roaming'), isFalse);
    expect(SettingsSearch.matches('irgendwas', '  '), isTrue);
  });

  testWidgets('Suche: zeigt nur passende Einträge und ihre Abschnitte', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: SettingsSearchBody(
              children: [
                SettingsSubtitle(subtitle: 'Sicherheit'),
                const ListTile(title: Text('App-Sperre'), subtitle: Text('Fingerabdruck beim Start')),
                SettingsSubtitle(subtitle: 'Wetter'),
                const ListTile(title: Text('Wetter anzeigen'), subtitle: Text('Standort per GPS')),
                const ListTile(title: Text('Einheit')),
              ],
            ),
          ),
        ),
      ),
    );
    expect(find.text('App-Sperre'), findsOneWidget);
    expect(find.text('Einheit'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('settings-search')), 'standort');
    await tester.pump();
    expect(find.text('App-Sperre'), findsNothing);
    expect(find.text('Sicherheit'), findsNothing);
    expect(find.text('Wetter anzeigen'), findsOneWidget);
    expect(find.text('Wetter'), findsOneWidget);
    expect(find.text('Einheit'), findsNothing);

    // Passt der Abschnittsname, kommt der ganze Abschnitt.
    await tester.enterText(find.byKey(const Key('settings-search')), 'sicherheit');
    await tester.pump();
    expect(find.text('App-Sperre'), findsOneWidget);
    expect(find.text('Wetter anzeigen'), findsNothing);

    await tester.enterText(find.byKey(const Key('settings-search')), 'gibtesnicht');
    await tester.pump();
    expect(find.byKey(const Key('settings-search-empty')), findsOneWidget);

    await tester.tap(find.byKey(const Key('settings-search-clear')));
    await tester.pump();
    expect(find.text('App-Sperre'), findsOneWidget);
    expect(find.text('Einheit'), findsOneWidget);
  });

  testWidgets('Menü: Status bleibt, ein Tipp öffnet den Abschnitt, Suche findet alles', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: SettingsSearchBody(
              menu: true,
              status: const [ListTile(title: Text('Abgleich'))],
              children: [
                SettingsSubtitle(subtitle: 'Sicherheit'),
                const ListTile(title: Text('App-Sperre')),
                SettingsSubtitle(subtitle: 'Wetter'),
                const ListTile(title: Text('Einheit')),
              ],
            ),
          ),
        ),
      ),
    );
    expect(find.text('Abgleich'), findsOneWidget);
    expect(find.text('Sicherheit'), findsOneWidget);
    expect(find.text('App-Sperre'), findsNothing);

    await tester.tap(find.byKey(const Key('settings-menu-Sicherheit')));
    await tester.pumpAndSettle();
    expect(find.text('Abgleich'), findsOneWidget);
    expect(find.text('App-Sperre'), findsOneWidget);
    expect(find.text('Einheit'), findsNothing);

    await tester.tap(find.byKey(const Key('settings-menu-back')));
    await tester.pumpAndSettle();
    expect(find.text('App-Sperre'), findsNothing);

    await tester.enterText(find.byKey(const Key('settings-search')), 'einheit');
    await tester.pump();
    expect(find.text('Einheit'), findsOneWidget);
    expect(find.text('Abgleich'), findsOneWidget);
  });
}
