import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/calendar/cal_model.dart';
import 'package:saber/data/calendar/ics.dart';
import 'package:saber/data/calendar/task_layer.dart';
import 'package:saber/data/tasks/nextcloud_dav.dart';

CalEvent _parse(String ics) => Ics.parseEvents(CalObject(href: '/c/a.ics', calendarUrl: '/c/', ics: ics)).first;

EventEdit _edit({int? color, bool editColor = false, List<String>? links}) => EventEdit(
  title: 'T',
  start: DateTime(2026, 5, 1, 10),
  end: DateTime(2026, 5, 1, 11),
  allDay: false,
  color: color,
  editColor: editColor,
  links: links,
);

void main() {
  test('Farbe und Feder-Verweise werden geschrieben und gelesen', () {
    final ics = Ics.build('u1', _edit(color: 0xFFE53935, editColor: true, links: ['feder://open?path=%2FA.sbn2']));
    expect(ics, contains('COLOR:#E53935'));
    final e = _parse(ics);
    expect(e.color, 0xFFE53935);
    expect(e.links, ['feder://open?path=%2FA.sbn2']);
  });

  test('Ändern ersetzt nur Feder-Verweise, fremde Anhänge und Farbe bleiben', () {
    var ics = Ics.build('u1', _edit(color: 0xFF1E88E5, editColor: true, links: ['feder://open?path=%2FA']));
    ics = ics.replaceFirst('END:VEVENT', 'ATTACH:https://example.org/f.pdf\r\nEND:VEVENT');
    final out = Ics.applyEdit(ics, _edit(links: ['feder://open?path=%2FB']));
    final e = _parse(out);
    expect(e.color, 0xFF1E88E5); // editColor false: unverändert
    expect(e.links, ['feder://open?path=%2FB']);
    expect(out, contains('ATTACH:https://example.org/f.pdf'));
  });

  test('Farbe entfernen: editColor ohne Wert', () {
    final ics = Ics.build('u1', _edit(color: 0xFF1E88E5, editColor: true));
    final out = Ics.applyEdit(ics, _edit(editColor: true));
    expect(_parse(out).color, isNull);
    expect(out, isNot(contains('COLOR')));
  });

  test('Aufgaben-Ebene: Zeitpunkt, Ganztag und Farbe', () {
    final tasks = [
      DavTask(title: 'Mit Zeit', due: DateTime(2026, 5, 1, 14, 30), dueHasTime: true, href: '/t/1.ics', color: 0xFF43A047),
      DavTask(title: 'Ganztag', due: DateTime(2026, 5, 2), href: '/t/2.ics'),
      const DavTask(title: 'Ohne Datum', href: '/t/3.ics'),
    ];
    final ev = TaskLayer.eventsFor(tasks);
    expect(ev.length, 2);
    expect(ev[0].allDay, false);
    expect(ev[0].end.difference(ev[0].start), const Duration(minutes: 30));
    expect(ev[0].color, 0xFF43A047);
    expect(ev[1].allDay, true);
    expect(ev[1].end, DateTime(2026, 5, 3));
    expect(ev[1].color, TaskLayer.defaultColor);
    expect(TaskLayer.isTask(ev[0]), true);
  });
}
