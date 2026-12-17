import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/settings/restart_tile.dart';
import 'package:saber/data/app_restart.dart';

void main() {
  tearDown(() {});

  test('saveAll ruft alle Speicher-Aufgaben auf und sammelt Fehlschläge', () async {
    var ran = 0;
    Future<String?> ok() async {
      ran++;
      return null;
    }

    Future<String?> bad() async {
      ran++;
      return 'notiz-a';
    }

    Future<String?> boom() async => throw StateError('x');

    AppRestart.addSaver(ok);
    AppRestart.addSaver(bad);
    AppRestart.addSaver(boom);
    addTearDown(() {
      AppRestart.removeSaver(ok);
      AppRestart.removeSaver(bad);
      AppRestart.removeSaver(boom);
    });
    final failed = await AppRestart.saveAll();
    expect(ran, 2);
    expect(failed, ['notiz-a', 'unbekannt']);
  });

  testWidgets('Neustart fragt nach, speichert und meldet, wenn der Neustart nicht geht', (tester) async {
    var saved = 0;
    Future<String?> saver() async {
      saved++;
      return null;
    }

    AppRestart.addSaver(saver);
    addTearDown(() => AppRestart.removeSaver(saver));
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: RestartSettingsTile())));
    await tester.tap(find.byKey(const Key('settings-restart')));
    await tester.pumpAndSettle();
    expect(find.text('Feder neu starten?'), findsOneWidget);
    expect(saved, 0); // erst nach der Bestätigung
    await tester.tap(find.byKey(const Key('restart-confirm')));
    await tester.pumpAndSettle();
    expect(saved, 1);
    expect(find.text('Neustart ist auf diesem Gerät nicht möglich.'), findsOneWidget);
  });

  testWidgets('Abbrechen speichert nichts', (tester) async {
    var saved = 0;
    Future<String?> saver() async {
      saved++;
      return null;
    }

    AppRestart.addSaver(saver);
    addTearDown(() => AppRestart.removeSaver(saver));
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: RestartSettingsTile())));
    await tester.tap(find.byKey(const Key('settings-restart')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Abbrechen'));
    await tester.pumpAndSettle();
    expect(saved, 0);
  });
}
