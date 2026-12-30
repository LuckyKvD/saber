import 'package:flutter_test/flutter_test.dart';
import 'package:saber/components/wheel_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/dock/button_scale.dart';
import 'package:saber/components/mail_pip.dart';
import 'package:saber/components/pip_windows.dart';
import 'package:saber/data/kino/kino_player_service.dart';
import 'package:saber/data/mail/mail_badge.dart';

void main() {
  pipTests();
  tearDown(() {
    MailPip.close();
    MailBadge.unread.value = null;
  });

  testWidgets('Mail-Fenster öffnen, verkleinern, wiederherstellen, schließen', (tester) async {
    await tester.binding.setSurfaceSize(const Size(900, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: kinoNavigatorKey,
        home: const Scaffold(body: Center(child: Text('Seite darunter'))),
      ),
    );
    expect(MailPip.open(), isTrue);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.byKey(const Key('mailpip-window')), findsOneWidget);
    expect(find.text('Seite darunter'), findsOneWidget);

    await tester.tap(find.byKey(const Key('mailpip-mini')));
    await tester.pump();
    expect(find.byKey(const Key('mailpip-bubble')), findsOneWidget);
    expect(find.byKey(const Key('mailpip-window')), findsNothing);

    await tester.tap(find.byKey(const Key('mailpip-bubble')));
    await tester.pump();
    expect(find.byKey(const Key('mailpip-window')), findsOneWidget);

    // Verschieben am Titel.
    final before = tester.getTopLeft(find.byKey(const Key('mailpip-window')));
    await tester.drag(find.byKey(const Key('mailpip-title')), const Offset(60, 40));
    await tester.pump();
    final after = tester.getTopLeft(find.byKey(const Key('mailpip-window')));
    expect(after.dx - before.dx, greaterThan(20));

    await tester.tap(find.byKey(const Key('mailpip-close')));
    await tester.pump();
    expect(find.byKey(const Key('mailpip-window')), findsNothing);
    expect(MailPip.isOpen, isFalse);
  });
}

void pipTests() {
  tearDown(FederPip.closeAll);

  testWidgets('Datum und Uhrzeit öffnen im schwebenden Fenster, nicht dahinter', (tester) async {
    await tester.binding.setSurfaceSize(const Size(900, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    FederPip.testBuilders = {
      for (final k in PipKind.values)
        k: (_) => Builder(
          builder: (c) => Column(
            children: [
              TextButton(key: const Key('t-date'), onPressed: () => wheelDate(context: c, initialDate: DateTime(2026, 12, 15), firstDate: DateTime(2020), lastDate: DateTime(2030)), child: const Text('Datum')),
              TextButton(key: const Key('t-time'), onPressed: () => wheelTime(context: c, initialTime: const TimeOfDay(hour: 9, minute: 30)), child: const Text('Zeit')),
            ],
          ),
        ),
    };
    addTearDown(() => FederPip.testBuilders = null);
    await tester.pumpWidget(MaterialApp(navigatorKey: kinoNavigatorKey, home: const Scaffold(body: Text('Seite darunter'))));
    FederPip.open(PipKind.tasks);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    for (final key in const ['t-date', 't-time']) {
      await tester.tap(find.byKey(Key(key)));
      await tester.pumpAndSettle();
      final dialog = find.byType(Dialog);
      expect(dialog, findsOneWidget);
      expect(find.descendant(of: find.byKey(Key('${PipKind.tasks.prefix}-window')), matching: dialog), findsOneWidget);
      Navigator.of(tester.element(dialog)).pop();
      await tester.pumpAndSettle();
    }
  });

  testWidgets('Alle Fenster gleichzeitig, Blasen klein, Antippen holt nach vorn', (tester) async {
    await tester.binding.setSurfaceSize(const Size(900, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    FederPip.testBuilders = {for (final k in PipKind.values) k: (_) => Center(child: Text('Inhalt ${k.name}', key: Key('content-${k.name}')))};
    addTearDown(() => FederPip.testBuilders = null);
    await tester.pumpWidget(MaterialApp(navigatorKey: kinoNavigatorKey, home: const Scaffold(body: Text('Seite darunter'))));
    for (final k in PipKind.values) {
      expect(FederPip.open(k), isTrue);
    }
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    for (final k in PipKind.values) {
      expect(find.byKey(Key('${k.prefix}-window')), findsOneWidget);
      expect(find.byKey(Key('content-${k.name}')), findsOneWidget);
    }
    expect(FederPip.openKinds.length, PipKind.values.length);

    // Kalender nach vorn holen: Ein Antippen reicht, sein Inhalt bleibt erhalten.
    expect(FederPip.openKinds.last, PipKind.values.last);
    await tester.tapAt(tester.getTopLeft(find.byKey(const Key('calendarpip-title'))) + const Offset(10, 20));
    await tester.pump();
    expect(FederPip.openKinds.last, PipKind.calendar, reason: 'Reihenfolge ${FederPip.openKinds}, Titel ${tester.getRect(find.byKey(const Key('calendarpip-title')))}');
    expect(find.byKey(const Key('content-calendar')), findsOneWidget);

    // Blase: halb so groß wie vorher (64 → 32).
    FederPip.raise(PipKind.tasks);
    await tester.pump();
    await tester.tap(find.byKey(const Key('taskspip-mini')));
    await tester.pump();
    final bubble = tester.getSize(find.byKey(const Key('taskspip-bubble')));
    expect(bubble, Size(32.0 * federButtonScale(const Size(900, 800)), 32.0 * federButtonScale(const Size(900, 800))));

    await tester.tap(find.byKey(const Key('taskspip-bubble')));
    await tester.pump();
    expect(find.byKey(const Key('taskspip-window')), findsOneWidget);

    FederPip.raise(PipKind.contacts);
    await tester.pump();
    await tester.tap(find.byKey(const Key('contactspip-close')));
    await tester.pump();
    expect(FederPip.isOpen(PipKind.contacts), isFalse);
    expect(FederPip.isOpen(PipKind.mail), isTrue);
  });
}
