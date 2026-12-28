import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/flavor_config.dart';
import 'package:saber/data/mail/mail_badge.dart';
import 'package:saber/data/routes.dart';
import 'package:saber/pages/mail/mail_home.dart';
import 'package:saber/pages/organizer/organizer_page.dart';

void main() {
  setUpAll(FlavorConfig.setup);

  testWidgets('Organizer: Zeile schaltet zwischen Kalender, To-Do, Kontakten und E-Mail', (t) async {
    OrganizerPage.last = OrganizerTab.calendar;
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: OrganizerPage(
            builders: {
              OrganizerTab.calendar: (_) => const Text('seite-kalender'),
              OrganizerTab.todo: (_) => const Text('seite-todo'),
              OrganizerTab.contacts: (_) => const Text('seite-kontakte'),
              OrganizerTab.mail: (_) => const Text('seite-mail'),
            },
          ),
        ),
      ),
    );
    expect(find.text('seite-kalender'), findsOneWidget);
    expect(find.text('seite-todo'), findsNothing, reason: 'nicht besuchte Seiten werden nicht gebaut');
    await t.tap(find.byKey(const Key('org-tab-todo')));
    await t.pump();
    expect(find.text('seite-todo'), findsOneWidget);
    await t.tap(find.byKey(const Key('org-tab-contacts')));
    await t.pump();
    expect(find.text('seite-kontakte'), findsOneWidget);
    await t.tap(find.byKey(const Key('org-tab-mail')));
    await t.pump();
    expect(find.text('seite-mail'), findsOneWidget);
    expect(OrganizerPage.last, OrganizerTab.mail, reason: 'merkt sich die Auswahl');
    // Zurück: Kalender bleibt erhalten (nicht neu gebaut).
    await t.tap(find.byKey(const Key('org-tab-calendar')));
    await t.pump();
    expect(find.text('seite-kalender', skipOffstage: false), findsOneWidget);
  });

  testWidgets('Organizer: Platzhalter für E-Mail und rote Zahl', (t) async {
    OrganizerPage.last = OrganizerTab.mail;
    MailBadge.unread.value = 3;
    addTearDown(() => MailBadge.unread.value = null);
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: OrganizerPage(builders: {OrganizerTab.calendar: (_) => const SizedBox(), OrganizerTab.todo: (_) => const SizedBox(), OrganizerTab.contacts: (_) => const SizedBox(), OrganizerTab.mail: (_) => MailHome(loadAccounts: () async => [])}),
        ),
      ),
    );
    await t.pump();
    expect(find.byKey(const Key('org-mail-soon')), findsOneWidget);
    expect(find.byKey(const Key('mail-add-account')), findsOneWidget);
    expect(find.byKey(const Key('mail-server-check')), findsOneWidget);
    expect(find.text('3'), findsOneWidget);
    OrganizerPage.last = OrganizerTab.calendar;
  });

  test('Leiste: Reiter „Organizer“ statt „Kalender/To-Do“', () {
    final labels = HomeRoutes.routes.map((r) => r.destination.label).toList();
    expect(labels, contains('Organizer'));
    expect(labels, isNot(contains('Kalender/To-Do')));
  });

  test('Reihenfolge: gespeicherte Namen, Unbekanntes fällt weg, Fehlendes kommt hinten', () {
    expect(organizerOrderFrom('mail,calendar,todo,contacts,calc'), OrganizerTab.values);
    expect(organizerOrderFrom('calc,contacts'), [OrganizerTab.calc, OrganizerTab.contacts, OrganizerTab.mail, OrganizerTab.calendar, OrganizerTab.todo, OrganizerTab.move, OrganizerTab.usage]);
    expect(organizerOrderFrom('x,calc,calc,,mail').take(2), [OrganizerTab.calc, OrganizerTab.mail]);
    expect(organizerOrderFrom(''), OrganizerTab.values);
  });
}
