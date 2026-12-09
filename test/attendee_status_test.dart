import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/calendar/attendee.dart';
import 'package:saber/data/calendar/cal_model.dart';
import 'package:saber/data/calendar/ics.dart';
import 'package:saber/data/tasks/nextcloud_dav.dart';
import 'package:saber/pages/calendar/attendee_status.dart';

CalEvent _ev(List<Attendee> people, {String organizer = 'chef@example.org'}) => CalEvent(
  uid: 'u',
  href: 'h',
  calendarUrl: 'c',
  title: 'T',
  start: DateTime(2026, 12, 14, 10),
  end: DateTime(2026, 12, 14, 11),
  allDay: false,
  attendees: people.length,
  people: people,
  organizer: organizer,
);

void main() {
  test('Kurzfassung der Zu- und Absagen', () {
    expect(
      AttendeeStatus.summary(const [
        Attendee(email: 'a@x.de', partstat: 'ACCEPTED'),
        Attendee(email: 'b@x.de', partstat: 'ACCEPTED'),
        Attendee(email: 'c@x.de', partstat: 'DECLINED'),
        Attendee(email: 'd@x.de'),
      ]),
      '2 zugesagt, 1 abgesagt, 1 offen',
    );
  });

  test('Antwort setzt nur den PARTSTAT des eigenen Eintrags, SEQUENCE bleibt', () {
    const ics = 'BEGIN:VCALENDAR\r\nVERSION:2.0\r\nBEGIN:VEVENT\r\nUID:x\r\nDTSTART:20261214T090000Z\r\nDTEND:20261214T100000Z\r\nSUMMARY:Fremd\r\nSEQUENCE:3\r\nORGANIZER;CN=Chef:mailto:chef@example.org\r\n'
        'ATTENDEE;CN=Kay;PARTSTAT=NEEDS-ACTION;RSVP=TRUE:mailto:Kay@Example.org\r\nATTENDEE;PARTSTAT=ACCEPTED:mailto:anna@example.org\r\nEND:VEVENT\r\nEND:VCALENDAR\r\n';
    final out = Ics.setPartstat(ics, 'kay@example.org', 'DECLINED');
    final e = Ics.parseEvents(CalObject(href: 'h', calendarUrl: 'c', ics: out)).single;
    expect(e.people.firstWhere((p) => p.email.toLowerCase() == 'kay@example.org').partstat, 'DECLINED');
    expect(e.people.firstWhere((p) => p.email == 'anna@example.org').partstat, 'ACCEPTED');
    expect(e.sequence, 3);
    expect(e.organizer, 'chef@example.org');
    expect(out, contains('CN=Kay'));
    // Ohne vorhandenen PARTSTAT wird er ergänzt.
    final bare = ics.replaceAll(';PARTSTAT=NEEDS-ACTION', '');
    final e2 = Ics.parseEvents(CalObject(href: 'h', calendarUrl: 'c', ics: Ics.setPartstat(bare, 'kay@example.org', 'TENTATIVE'))).single;
    expect(e2.people.first.partstat, 'TENTATIVE');
  });

  test('Frei/Belegt-Antwort des Servers wird ausgewertet', () {
    const xml = '<?xml version="1.0"?><cal:schedule-response xmlns:d="DAV:" xmlns:cal="urn:ietf:params:xml:ns:caldav">'
        '<cal:response><cal:recipient><d:href>mailto:anna@example.org</d:href></cal:recipient><cal:request-status>2.0;Success</cal:request-status>'
        '<cal:calendar-data>BEGIN:VCALENDAR\nBEGIN:VFREEBUSY\nFREEBUSY;FBTYPE=BUSY:20261214T093000Z/20261214T103000Z\nEND:VFREEBUSY\nEND:VCALENDAR</cal:calendar-data></cal:response>'
        '<cal:response><cal:recipient><d:href>mailto:bernd@example.org</d:href></cal:recipient><cal:request-status>2.0;Success</cal:request-status>'
        '<cal:calendar-data>BEGIN:VCALENDAR\nBEGIN:VFREEBUSY\nFREEBUSY;FBTYPE=BUSY:20261214T150000Z/PT1H\nEND:VFREEBUSY\nEND:VCALENDAR</cal:calendar-data></cal:response>'
        '<cal:response><cal:recipient><d:href>mailto:extern@example.net</d:href></cal:recipient><cal:request-status>3.7;Invalid Calendar User</cal:request-status></cal:response>'
        '</cal:schedule-response>';
    final r = NextcloudDav.parseFreeBusy(
      xml,
      ['anna@example.org', 'bernd@example.org', 'extern@example.net', 'fehlt@example.org'],
      DateTime.utc(2026, 12, 14, 10),
      DateTime.utc(2026, 12, 14, 11),
    );
    expect(r['anna@example.org'], isTrue);
    expect(r['bernd@example.org'], isFalse);
    expect(r['extern@example.net'], isNull);
    expect(r['fehlt@example.org'], isNull);
  });

  testWidgets('Eingeladen: Zusagen/Vorläufig/Absagen, aktuelle Antwort ist markiert', (tester) async {
    String? got;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: AttendeeStatus(
          event: _ev(const [Attendee(email: 'kay@example.org', name: 'Kay'), Attendee(email: 'anna@example.org', partstat: 'ACCEPTED')]),
          canRespond: true,
          myAddress: 'Kay@example.org',
          onRespond: (p) => got = p,
        ),
      ),
    ));
    expect(find.byKey(const Key('attendee-summary')), findsOneWidget);
    expect(find.text('2 Teilnehmer: 1 zugesagt, 1 offen'), findsOneWidget);
    await tester.tap(find.byKey(const Key('respond-decline')));
    expect(got, 'DECLINED');
  });

  testWidgets('Einladender und schreibgeschützte Kalender sehen keine Antwortknöpfe', (tester) async {
    Future<void> show({required String org, required bool can}) => tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: AttendeeStatus(event: _ev(const [Attendee(email: 'kay@example.org')], organizer: org), canRespond: can, myAddress: 'kay@example.org', onRespond: (_) {}),
      ),
    ));
    await show(org: 'kay@example.org', can: true);
    expect(find.byKey(const Key('respond-accept')), findsNothing);
    await show(org: 'chef@example.org', can: false);
    expect(find.byKey(const Key('respond-accept')), findsNothing);
  });
}
