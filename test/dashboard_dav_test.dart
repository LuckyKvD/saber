import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/tasks/nextcloud_dav.dart';

void main() {
  test('Termine aus ICS lesen (UTC, ganztägig, abgesagt, gefaltet)', () {
    const ics = 'BEGIN:VCALENDAR\r\nBEGIN:VEVENT\r\nSUMMARY:Vorstand\\, Sitzung\r\n'
        'DTSTART:20261203T080000Z\r\nDTEND:20261203T093000Z\r\nLOCATION:Sitzungs\r\n saal\r\n'
        'BEGIN:VALARM\r\nTRIGGER:-PT15M\r\nEND:VALARM\r\nEND:VEVENT\r\n'
        'BEGIN:VEVENT\r\nSUMMARY:Urlaub\r\nDTSTART;VALUE=DATE:20261204\r\nDTEND;VALUE=DATE:20261205\r\nEND:VEVENT\r\n'
        'BEGIN:VEVENT\r\nSUMMARY:Weg\r\nSTATUS:CANCELLED\r\nDTSTART:20261203T100000Z\r\nEND:VEVENT\r\nEND:VCALENDAR\r\n';
    final ev = NextcloudDav.parseEvents(ics);
    expect(ev.length, 2);
    expect(ev[0].title, 'Vorstand, Sitzung');
    expect(ev[0].start.toUtc(), DateTime.utc(2026, 12, 3, 8));
    expect(ev[0].end.difference(ev[0].start), const Duration(minutes: 90));
    expect(ev[0].location, 'Sitzungssaal');
    expect(ev[1].allDay, isTrue);
    expect(ev[1].start, DateTime(2026, 12, 4));
    expect(ev[1].end, DateTime(2026, 12, 5));
    expect(DavEvent.fromJson(ev[0].toJson()).title, ev[0].title);
  });

  test('Offene Aufgaben lesen, Erledigte auslassen', () {
    const ics = 'BEGIN:VCALENDAR\r\nBEGIN:VTODO\r\nSUMMARY:Rechnung prüfen\r\nDUE;VALUE=DATE:20261203\r\nEND:VTODO\r\n'
        'BEGIN:VTODO\r\nSUMMARY:Fertig\r\nSTATUS:COMPLETED\r\nEND:VTODO\r\n'
        'BEGIN:VTODO\r\nSUMMARY:Anruf\r\nDUE:20261202T140000\r\nEND:VTODO\r\nEND:VCALENDAR\r\n';
    final t = NextcloudDav.parseTasks(ics, 'Arbeit');
    expect(t.map((e) => e.title), ['Rechnung prüfen', 'Anruf']);
    expect(t[0].due, DateTime(2026, 12, 3));
    expect(t[0].dueHasTime, isFalse);
    expect(t[1].dueHasTime, isTrue);
    expect(t[1].list, 'Arbeit');
  });

  test('Aufgaben: Priorität wird gelesen und sortiert hoch vor ohne', () {
    const ics = 'BEGIN:VCALENDAR\r\nBEGIN:VTODO\r\nSUMMARY:A\r\nPRIORITY:9\r\nEND:VTODO\r\n'
        'BEGIN:VTODO\r\nSUMMARY:B\r\nEND:VTODO\r\n'
        'BEGIN:VTODO\r\nSUMMARY:C\r\nPRIORITY:1\r\nEND:VTODO\r\nEND:VCALENDAR\r\n';
    final t = NextcloudDav.parseTasks(ics, 'L');
    expect(t.map((e) => e.priority), [9, 0, 1]);
    final sorted = [...t]..sort((a, b) => a.priorityRank.compareTo(b.priorityRank));
    expect(sorted.map((e) => e.title), ['C', 'A', 'B']);
    expect(DavTask.fromJson(t[2].toJson()).priority, 1);
  });

  test('editComponent ändert gezielt und lässt Erinnerungen stehen', () {
    const ics = 'BEGIN:VCALENDAR\r\nBEGIN:VEVENT\r\nUID:x\r\nSUMMARY:Alt\r\n'
        'DTSTART;TZID=Europe/Berlin:20261203T090000\r\nDURATION:PT1H\r\nLOCATION:Büro\r\n'
        'BEGIN:VALARM\r\nTRIGGER:-PT15M\r\nSUMMARY:Alarm\r\nEND:VALARM\r\nEND:VEVENT\r\nEND:VCALENDAR\r\n';
    final out = NextcloudDav.editComponent(ics, 'VEVENT', {
      'SUMMARY': 'SUMMARY:Neu',
      'DTSTART': 'DTSTART:20261203T100000Z',
      'DTEND': 'DTEND:20261203T110000Z',
      'DURATION': null,
      'LOCATION': null,
    });
    expect(out, contains('SUMMARY:Neu'));
    expect(out, contains('SUMMARY:Alarm')); // Alarm-Titel unberührt
    expect(out, isNot(contains('SUMMARY:Alt')));
    expect(out, isNot(contains('TZID')));
    expect(out, isNot(contains('DURATION')));
    expect(out, isNot(contains('LOCATION')));
    expect(out, contains('DTEND:20261203T110000Z'));
    expect(out, contains('TRIGGER:-PT15M'));
    expect(out.indexOf('DTEND'), lessThan(out.indexOf('END:VEVENT')));
    final back = NextcloudDav.parseEvents(out);
    expect(back.single.title, 'Neu');
    expect(back.single.end.difference(back.single.start), const Duration(hours: 1));
  });

  test('editComponent: gezielter Block und angehängte EXDATE-Zeilen', () {
    const ics = 'BEGIN:VCALENDAR\r\nBEGIN:VEVENT\r\nUID:s\r\nRRULE:FREQ=WEEKLY\r\nEXDATE;TZID=Europe/Berlin:20261201T090000\r\n'
        'DTSTART;TZID=Europe/Berlin:20261124T090000\r\nSUMMARY:Serie\r\nEND:VEVENT\r\n'
        'BEGIN:VEVENT\r\nUID:s\r\nRECURRENCE-ID;TZID=Europe/Berlin:20261201T090000\r\nSUMMARY:Ausnahme\r\nDTSTART:20261201T100000Z\r\nEND:VEVENT\r\nEND:VCALENDAR\r\n';
    final out = NextcloudDav.editComponent(ics, 'VEVENT', {
      '+EXDATE': 'EXDATE;TZID=Europe/Berlin:20261208T090000',
      'SUMMARY': 'SUMMARY:Serie neu',
    });
    expect(out, contains('SUMMARY:Serie neu'));
    expect(out, contains('SUMMARY:Ausnahme'));
    expect(out, contains('EXDATE;TZID=Europe/Berlin:20261201T090000'));
    expect(out, contains('EXDATE;TZID=Europe/Berlin:20261208T090000'));
    final second = NextcloudDav.editComponent(ics, 'VEVENT', {'SUMMARY': 'SUMMARY:Nur Ausnahme'}, index: 1);
    expect(second, contains('SUMMARY:Serie'));
    expect(second, contains('SUMMARY:Nur Ausnahme'));
    expect(second, isNot(contains('SUMMARY:Ausnahme')));
    final ev = NextcloudDav.parseEvents(ics);
    expect(ev.length, 2);
    expect(ev[1].rid, DateTime(2026, 12, 1, 9));
    expect(ev[1].recurring, isTrue);
  });
}
