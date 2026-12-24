import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/calendar/ics.dart';
import 'package:saber/data/import/pim_import.dart';
import 'package:saber/data/tasks/dav_contacts.dart';
import 'package:saber/pages/import/open_special.dart';

void main() {
  test('Anhang landet an der Serie, nicht an der Ausnahme', () {
    const ics = 'BEGIN:VCALENDAR\r\nBEGIN:VEVENT\r\nUID:a\r\nRECURRENCE-ID:20270112T180000Z\r\nEND:VEVENT\r\n'
        'BEGIN:VEVENT\r\nUID:a\r\nRRULE:FREQ=WEEKLY\r\nEND:VEVENT\r\nEND:VCALENDAR\r\n';
    final out = Ics.addAttach(ics, ['feder://open?path=x']);
    expect('ATTACH:'.allMatches(out).length, 1);
    expect(out, contains('RRULE:FREQ=WEEKLY\r\nATTACH:feder://open?path=x\r\nEND:VEVENT'));
  });

  test('Termine: je UID ein Eintrag, Einladungsangaben und Mail-Erinnerungen fallen weg', () {
    const ics = 'BEGIN:VCALENDAR\r\nMETHOD:REQUEST\r\nBEGIN:VEVENT\r\nUID:a\r\nSUMMARY:Probe\r\nDTSTART:20270105T180000Z\r\n'
        'RRULE:FREQ=WEEKLY\r\nORGANIZER:mailto:x@example.org\r\nATTENDEE:mailto:y@example.org\r\n'
        'BEGIN:VALARM\r\nACTION:DISPLAY\r\nTRIGGER:-PT15M\r\nEND:VALARM\r\n'
        'BEGIN:VALARM\r\nACTION:EMAIL\r\nTRIGGER:-PT15M\r\nATTENDEE:mailto:y@example.org\r\nEND:VALARM\r\nEND:VEVENT\r\n'
        'BEGIN:VEVENT\r\nUID:a\r\nRECURRENCE-ID:20270112T180000Z\r\nSUMMARY:Probe später\r\nDTSTART:20270112T190000Z\r\nEND:VEVENT\r\n'
        'BEGIN:VEVENT\r\nSUMMARY:Ohne Kennung\r\nDTSTART;VALUE=DATE:20270101\r\nEND:VEVENT\r\n'
        'BEGIN:VTODO\r\nSUMMARY:Aufgabe\r\nEND:VTODO\r\nEND:VCALENDAR\r\n';
    final r = PimImport.events(ics, newUid: () => 'neu');
    expect(r.events.map((e) => e.uid), ['neu', 'a']);
    expect(r.skipped, 1);
    final series = r.events.last;
    expect(series.event.title, 'Probe');
    expect('BEGIN:VEVENT'.allMatches(series.ics).length, 2);
    expect('BEGIN:VALARM'.allMatches(series.ics).length, 1);
    for (final gone in ['ATTENDEE', 'ORGANIZER', 'METHOD']) {
      expect(series.ics, isNot(contains(gone)));
    }
  });

  test('Kontakte: mehrere Karten, alte Schreibweise wird lesbar', () {
    const vcf = 'BEGIN:VCARD\r\nVERSION:2.1\r\nN;CHARSET=UTF-8;ENCODING=QUOTED-PRINTABLE:M=C3=BCller;Erika\r\n'
        'FN;CHARSET=UTF-8;ENCODING=QUOTED-PRINTABLE:Erika M=C3=\r\n=BCller\r\nTEL;CELL:0100 1\r\nEND:VCARD\r\n'
        'BEGIN:VCARD\r\nVERSION:3.0\r\nUID:urn:uuid:alt\r\nFN:Max Beispiel\r\nEMAIL:max@example.org\r\nEND:VCARD\r\n';
    var n = 0;
    final cards = PimImport.cards(vcf, newUid: () => 'u${n++}');
    expect(cards.length, 2);
    final first = DavContacts.parse(cards.first).single;
    expect((first.name, first.phones.single.number, first.uid), ('Erika Müller', '0100 1', 'u0'));
    expect(cards.first, contains('TEL;TYPE=CELL:'));
    expect(cards.last, isNot(contains('urn:uuid')));
  });

  test('Erkennung nach Endung und Art', () {
    expect(SpecialFiles.kind('Karte.PKPASS'), 'pkpass');
    expect(SpecialFiles.kind('download', 'application/vnd.apple.pkpass'), 'pkpass');
    expect(SpecialFiles.kind('a.vcs'), 'ics');
    expect(SpecialFiles.kind('a.pdf', 'application/pdf'), isNull);
  });
}
