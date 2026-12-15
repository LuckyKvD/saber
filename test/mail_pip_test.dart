import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/mail_pip.dart';
import 'package:saber/components/navbar/nav_mail_button.dart';
import 'package:saber/data/kino/kino_player_service.dart';
import 'package:saber/data/mail/mail_badge.dart';

void main() {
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
    expect(after.dy - before.dy, greaterThan(5));

    await tester.tap(find.byKey(const Key('mailpip-close')));
    await tester.pump();
    expect(find.byKey(const Key('mailpip-window')), findsNothing);
    expect(MailPip.isOpen, isFalse);
  });

  testWidgets('Leistenknopf: unsichtbar ohne Postfach, mit Zahl, öffnet das Fenster', (tester) async {
    await tester.binding.setSurfaceSize(const Size(900, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: kinoNavigatorKey,
        home: const Scaffold(body: Align(alignment: Alignment.topRight, child: NavMailButton())),
      ),
    );
    expect(find.byKey(const Key('nav-mail')), findsNothing);
    MailBadge.unread.value = 3;
    await tester.pump();
    expect(find.byKey(const Key('nav-mail')), findsOneWidget);
    expect(find.text('3'), findsOneWidget);
    await tester.tap(find.byKey(const Key('nav-mail')));
    await tester.pump();
    expect(MailPip.isOpen, isTrue);
    await tester.tap(find.byKey(const Key('nav-mail')));
    await tester.pump();
    expect(MailPip.isOpen, isFalse);
  });
}
