import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/calendar/attendee.dart';
import 'package:saber/data/calendar/cal_model.dart';
import 'package:saber/data/calendar/ics.dart';
import 'package:saber/pages/calendar/attendees_section.dart';

CalEvent _read(String ics) => Ics.parseEvents(CalObject(href: 'h', calendarUrl: 'c', ics: ics)).single;

EventEdit _edit({List<Attendee>? people, String? organizer}) => EventEdit(
  title: 'Besprechung',
  start: DateTime(2026, 12, 14, 10),
  end: DateTime(2026, 12, 14, 11),
  allDay: false,
  people: people,
  organizer: organizer,
);

void main() {
  const anna = Attendee(email: 'anna@example.org', name: 'Anna Beispiel');
  const bernd = Attendee(email: 'bernd@example.org', optional: true);

  test('Neuer Termin mit Teilnehmern: ORGANIZER und ATTENDEE, kein SCHEDULE-AGENT', () {
    final ics = Ics.build('u1', _edit(people: [anna, bernd], organizer: 'kay@example.org'));
    expect(ics, contains('ORGANIZER:mailto:kay@example.org'));
    expect(ics, contains('mailto:anna@example.org'));
    expect(ics, contains('ROLE=OPT-PARTICIPANT'));
    expect(ics, isNot(contains('SCHEDULE-AGENT')));
    final e = _read(ics);
    expect(e.organizer, 'kay@example.org');
    expect(e.attendees, 2);
    expect(e.people.map((p) => p.email), ['anna@example.org', 'bernd@example.org']);
    expect(e.people.first.name, 'Anna Beispiel');
    expect(e.people.last.optional, isTrue);
    expect(e.people.first.partstat, 'NEEDS-ACTION');
  });

  test('Ändern ohne Teilnehmerliste lässt Teilnehmer und Zusagen unverändert', () {
    final base = Ics.build('u1', _edit(people: [anna], organizer: 'kay@example.org'))
        .replaceAll('PARTSTAT=NEEDS-ACTION', 'PARTSTAT=ACCEPTED');
    final after = Ics.applyEdit(base, _edit());
    final e = _read(after);
    expect(e.people.single.partstat, 'ACCEPTED');
    expect(e.organizer, 'kay@example.org');
  });

  test('Teilnehmer ergänzen: bisherige Zusagen bleiben, Neue sind offen', () {
    final base = Ics.build('u1', _edit(people: [anna], organizer: 'kay@example.org'))
        .replaceAll('PARTSTAT=NEEDS-ACTION', 'PARTSTAT=DECLINED');
    final cur = _read(base).people;
    final after = Ics.applyEdit(base, _edit(people: [...cur, bernd], organizer: 'kay@example.org'));
    final e = _read(after);
    expect(e.people.length, 2);
    expect(e.people.first.partstat, 'DECLINED');
    expect(e.people.last.partstat, 'NEEDS-ACTION');
    expect(RegExp('ORGANIZER').allMatches(after).length, 1);
    expect(RegExp('SEQUENCE:1').hasMatch(after), isTrue);
  });

  test('Alle Teilnehmer entfernen nimmt auch den Einladenden heraus', () {
    final base = Ics.build('u1', _edit(people: [anna], organizer: 'kay@example.org'));
    final after = Ics.applyEdit(base, _edit(people: const []));
    final e = _read(after);
    expect(e.attendees, 0);
    expect(e.hasOrganizer, isFalse);
  });

  test('Fremd eingeladener Termin: Einladender bleibt, wenn nur andere Felder geändert werden', () {
    const foreign = 'BEGIN:VCALENDAR\r\nVERSION:2.0\r\nBEGIN:VEVENT\r\nUID:x\r\nDTSTAMP:20261201T100000Z\r\nDTSTART:20261214T090000Z\r\nDTEND:20261214T100000Z\r\nSUMMARY:Fremd\r\nORGANIZER;CN=Chef:mailto:chef@example.org\r\nATTENDEE;PARTSTAT=ACCEPTED:mailto:kay@example.org\r\nEND:VEVENT\r\nEND:VCALENDAR\r\n';
    final after = Ics.applyEdit(foreign, _edit());
    final e = _read(after);
    expect(e.organizer, 'chef@example.org');
    expect(e.people.single.email, 'kay@example.org');
    expect(e.people.single.partstat, 'ACCEPTED');
  });

  test('Steuerzeichen in Name oder Adresse können keine eigene Zeile erzeugen', () {
    const evil = Attendee(email: 'x@y.de\r\nATTENDEE:mailto:boese@example.org', name: 'A\r\nORGANIZER:mailto:boese@example.org');
    final line = evil.toLine();
    expect(line.contains('\n') || line.contains('\r'), isFalse);
    final ics = Ics.build('u', _edit(people: [evil], organizer: 'k@example.org'));
    final e = _read(ics);
    expect(e.attendees, 1);
    expect(e.organizer, 'k@example.org');
  });

  test('Adressen prüfen', () {
    expect(Attendee.valid('a@b.de'), isTrue);
    expect(Attendee.valid('a@b'), isFalse);
    expect(Attendee.valid('a b@c.de'), isFalse);
    expect(const Attendee(email: 'x@y.de', name: 'Er "Der" Name').toLine(), isNot(contains('""')));
  });

  testWidgets('Teilnehmer hinzufügen per Adresse, Rolle umschalten, entfernen', (tester) async {
    final people = <Attendee>[];
    var changed = 0;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: AttendeesSection(people: people, onChanged: () => changed++, myAddress: 'kay@example.org')),
    ));
    await tester.tap(find.byKey(const Key('attendee-add')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('attendee-query')), 'kay@example.org');
    await tester.pump();
    expect(find.byKey(const Key('attendee-typed')), findsNothing, reason: 'eigene Adresse wird nicht angeboten');
    await tester.enterText(find.byKey(const Key('attendee-query')), 'gast@example.org');
    await tester.pump();
    await tester.tap(find.byKey(const Key('attendee-typed')));
    await tester.pumpAndSettle();
    expect(people.single.email, 'gast@example.org');
    expect(changed, 1);
    await tester.tap(find.byKey(const Key('attendee-0')));
    await tester.pump();
    expect(people.single.optional, isTrue);
    await tester.tap(find.byKey(const Key('attendee-del-0')));
    await tester.pump();
    expect(people, isEmpty);
  });
}
