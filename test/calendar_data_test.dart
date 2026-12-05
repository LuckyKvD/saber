import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/calendar/cal_model.dart';
import 'package:saber/data/calendar/cal_repo.dart';
import 'package:saber/data/calendar/cal_store.dart';
import 'package:saber/data/calendar/cal_transport.dart';
import 'package:saber/data/calendar/ics.dart';
import 'package:saber/data/calendar/recurrence.dart';

/// Server im Speicher: Kalender → (Adresse → Datei).
class FakeTransport implements CalTransport {
  final Map<String, Map<String, CalObject>> server = {'/cal/a/': {}};
  int counter = 0;
  bool offline = false;
  final calendars = [const CalCalendar(url: '/cal/a/', name: 'Kalender A', color: 0xFF112233)];

  String _etag() => '"e${++counter}"';

  void check() {
    if (offline) throw NetworkError('offline');
  }

  void seed(String cal, String name, String ics) {
    final href = '$cal$name';
    server[cal]![href] = CalObject(href: href, calendarUrl: cal, ics: ics, etag: _etag());
  }

  @override
  Future<List<CalCalendar>> listCalendars() async {
    check();
    // ctag ändert sich mit jedem Inhalt
    return [
      for (final c in calendars)
        c.copyWith(ctag: server[c.url]!.values.map((o) => o.etag).join(',')),
    ];
  }

  @override
  Future<Map<String, String>> listEtags(String cal) async {
    check();
    return {for (final o in server[cal]!.values) o.href: o.etag!};
  }

  @override
  Future<List<CalObject>> multiget(String cal, List<String> hrefs) async {
    check();
    return [for (final h in hrefs) if (server[cal]![h] != null) server[cal]![h]!];
  }

  @override
  Future<CalPutResult> put(String href, String ics, {String? ifMatch, bool ifNoneMatch = false}) async {
    check();
    final cal = server.keys.firstWhere(href.startsWith);
    final cur = server[cal]![href];
    if (ifNoneMatch && cur != null) return const CalPutResult(412);
    if (ifMatch != null && (cur == null || cur.etag != ifMatch)) return const CalPutResult(412);
    final etag = _etag();
    server[cal]![href] = CalObject(href: href, calendarUrl: cal, ics: ics, etag: etag);
    return CalPutResult(cur == null ? 201 : 204, etag: etag);
  }

  @override
  Future<CalPutResult> delete(String href, {String? ifMatch}) async {
    check();
    final cal = server.keys.firstWhere(href.startsWith);
    final cur = server[cal]![href];
    if (cur == null) return const CalPutResult(404);
    if (ifMatch != null && cur.etag != ifMatch) return const CalPutResult(412);
    server[cal]!.remove(href);
    return const CalPutResult(204);
  }

  @override
  Future<CalObject?> fetch(String cal, String href) async {
    check();
    return server[cal]![href];
  }
}

const _simple = 'BEGIN:VCALENDAR\r\nVERSION:2.0\r\nBEGIN:VEVENT\r\nUID:u1\r\nDTSTAMP:20260101T000000Z\r\n'
    'DTSTART:20260310T090000Z\r\nDTEND:20260310T100000Z\r\nSUMMARY:Termin A\\, mit Komma\r\n'
    'X-UNKNOWN-PROP;FOO=bar:wert\r\nATTENDEE:mailto:test@example.org\r\nORGANIZER:mailto:test@example.org\r\n'
    'BEGIN:VALARM\r\nACTION:DISPLAY\r\nTRIGGER:-PT15M\r\nEND:VALARM\r\nEND:VEVENT\r\nEND:VCALENDAR\r\n';

CalObject _obj(String ics, {String href = '/cal/a/x.ics'}) => CalObject(href: href, calendarUrl: '/cal/a/', ics: ics, etag: '"1"');

CalRepo _repo(FakeTransport t) => CalRepo(
  store: MemoryCalStore(),
  transport: t,
  notReady: () => null,
  autoSync: false,
  clock: () => DateTime.utc(2026, 3, 1, 12),
);

void main() {
  group('ICS', () {
    test('liest Titel, Zeiten, Teilnehmer', () {
      final e = Ics.parseEvents(_obj(_simple)).single;
      expect(e.title, 'Termin A, mit Komma');
      expect(e.start.toUtc(), DateTime.utc(2026, 3, 10, 9));
      expect(e.end.toUtc(), DateTime.utc(2026, 3, 10, 10));
      expect(e.allDay, isFalse);
      expect(e.attendees, 1);
      expect(e.hasOrganizer, isTrue);
    });

    test('ganztägig: Ende ist exklusiv, ohne DTEND ein Tag', () {
      const ics = 'BEGIN:VCALENDAR\r\nBEGIN:VEVENT\r\nUID:d\r\nDTSTART;VALUE=DATE:20260401\r\nSUMMARY:Tag\r\nEND:VEVENT\r\nEND:VCALENDAR\r\n';
      final e = Ics.parseEvents(_obj(ics)).single;
      expect(e.allDay, isTrue);
      expect(e.end, DateTime(2026, 4, 2));
    });

    test('Zeitzone Europe/Berlin wird umgerechnet', () {
      const ics = 'BEGIN:VCALENDAR\r\nBEGIN:VEVENT\r\nUID:z\r\nDTSTART;TZID=Europe/Berlin:20260110T100000\r\n'
          'DTEND;TZID=Europe/Berlin:20260110T110000\r\nSUMMARY:Z\r\nEND:VEVENT\r\nEND:VCALENDAR\r\n';
      final e = Ics.parseEvents(_obj(ics)).single;
      expect(e.start.toUtc(), DateTime.utc(2026, 1, 10, 9));
      expect(e.tzid, 'Europe/Berlin');
    });

    test('Ändern behält Teilnehmer, Alarm und unbekannte Eigenschaften', () {
      final e = Ics.parseEvents(_obj(_simple)).single;
      final out = Ics.applyEdit(
        _simple,
        EventEdit(title: 'Neu; Titel', start: e.start, end: e.end.add(const Duration(hours: 1)), allDay: false, location: 'Ort'),
        now: DateTime.utc(2026, 3, 2),
      );
      expect(out, contains('X-UNKNOWN-PROP;FOO=bar:wert'));
      expect(out, contains('ATTENDEE:mailto:test@example.org'));
      expect(out, contains('BEGIN:VALARM'));
      expect(out, contains('UID:u1'));
      expect(out, contains('SEQUENCE:1'));
      final n = Ics.parseEvents(_obj(out)).single;
      expect(n.title, 'Neu; Titel');
      expect(n.location, 'Ort');
      expect(n.end.toUtc(), DateTime.utc(2026, 3, 10, 11));
    });

    test('Neu anlegen ergibt gültige Datei mit langer Zeile gefaltet', () {
      final s = DateTime(2026, 5, 5, 8);
      final out = Ics.build('uid-1', EventEdit(title: 'T' * 200, start: s, end: s.add(const Duration(hours: 1)), allDay: false));
      expect(out.split('\r\n').every((l) => l.length <= 75), isTrue);
      expect(Ics.parseEvents(_obj(out)).single.title, 'T' * 200);
    });
  });

  group('Serien', () {
    CalEvent series(String rrule, {String extra = ''}) {
      final ics = 'BEGIN:VCALENDAR\r\nBEGIN:VEVENT\r\nUID:s\r\nDTSTART:20260105T080000\r\nDTEND:20260105T090000\r\n'
          'RRULE:$rrule\r\n${extra}SUMMARY:S\r\nEND:VEVENT\r\nEND:VCALENDAR\r\n';
      return Ics.parseEvents(_obj(ics)).single;
    }

    test('wöchentlich mit COUNT und EXDATE', () {
      final e = series('FREQ=WEEKLY;COUNT=4', extra: 'EXDATE:20260112T080000\r\n');
      final occ = Recurrence.expand([e], DateTime(2026), DateTime(2027));
      expect(occ.map((o) => o.start.day), [5, 19, 26]);
    });

    test('monatlich am zweiten Dienstag', () {
      final e = series('FREQ=MONTHLY;BYDAY=2TU');
      final occ = Recurrence.expand([e], DateTime(2026, 2), DateTime(2026, 5));
      expect(occ.map((o) => o.start.day), [10, 10, 14]);
    });

    test('täglich bis UNTIL und monatlich letzter Tag', () {
      final d = series('FREQ=DAILY;UNTIL=20260108T235959');
      expect(Recurrence.expand([d], DateTime(2026), DateTime(2027)).length, 4);
      final m = series('FREQ=MONTHLY;BYMONTHDAY=-1');
      final occ = Recurrence.expand([m], DateTime(2026, 2), DateTime(2026, 4));
      expect(occ.map((o) => o.start.day), [28, 31]);
    });

    test('abweichende Instanz ersetzt das Vorkommen', () {
      const ics = 'BEGIN:VCALENDAR\r\nBEGIN:VEVENT\r\nUID:s\r\nDTSTART:20260105T080000\r\nDTEND:20260105T090000\r\n'
          'RRULE:FREQ=DAILY;COUNT=3\r\nSUMMARY:S\r\nEND:VEVENT\r\n'
          'BEGIN:VEVENT\r\nUID:s\r\nRECURRENCE-ID:20260106T080000\r\nDTSTART:20260106T150000\r\nDTEND:20260106T160000\r\nSUMMARY:Anders\r\nEND:VEVENT\r\nEND:VCALENDAR\r\n';
      final group = Ics.parseEvents(_obj(ics));
      final occ = Recurrence.expand(group, DateTime(2026), DateTime(2027));
      expect(occ.length, 3);
      expect(occ.firstWhere((o) => o.start.day == 6).event.title, 'Anders');
      expect(occ.firstWhere((o) => o.start.day == 6).start.hour, 15);
    });

    test('mehrtägiger Termin berührt alle Tage', () {
      const ics = 'BEGIN:VCALENDAR\r\nBEGIN:VEVENT\r\nUID:m\r\nDTSTART;VALUE=DATE:20260301\r\nDTEND;VALUE=DATE:20260304\r\nSUMMARY:M\r\nEND:VEVENT\r\nEND:VCALENDAR\r\n';
      final e = Ics.parseEvents(_obj(ics)).single;
      final o = CalOccurrence(e, e.start, e.end);
      expect(o.days.map((d) => d.day), [1, 2, 3]);
    });
  });

  group('Abgleich', () {
    late FakeTransport t;
    late CalRepo r;
    setUp(() async {
      t = FakeTransport();
      r = _repo(t);
      await r.load();
    });

    test('lädt Termine vom Server in den Zwischenspeicher', () async {
      t.seed('/cal/a/', 'x.ics', _simple);
      final rep = await r.sync();
      expect(rep.error, isNull);
      expect(rep.pulled, 1);
      final occ = r.occurrences(DateTime.utc(2026, 3), DateTime.utc(2026, 4));
      expect(occ.single.event.title, 'Termin A, mit Komma');
      expect(r.calendars.single.color, 0xFF112233);
    });

    test('Anlegen ohne Netz wird später übertragen', () async {
      t.offline = true;
      final cal = r.calendars.isEmpty ? t.calendars.first : r.calendars.first;
      await r.create(cal, EventEdit(title: 'Offline', start: DateTime(2026, 3, 3, 10), end: DateTime(2026, 3, 3, 11), allDay: false));
      expect(r.pendingCount, 1);
      expect(r.occurrences(DateTime(2026, 3), DateTime(2026, 4)).length, 1);
      await Future<void>.delayed(Duration.zero);
      t.offline = false;
      final rep = await r.sync();
      expect(rep.pushed, 1);
      expect(r.pendingCount, 0);
      expect(t.server['/cal/a/']!.length, 1);
      // zweiter Abgleich erzeugt kein Duplikat
      await r.sync(force: true);
      expect(r.occurrences(DateTime(2026, 3), DateTime(2026, 4)).length, 1);
    });

    test('Ändern mit aktuellem ETag klappt, Server behält fremde Eigenschaften', () async {
      t.seed('/cal/a/', 'x.ics', _simple);
      await r.sync();
      final ev = r.occurrences(DateTime.utc(2026, 3), DateTime.utc(2026, 4)).single.event;
      await r.update(ev, EventEdit(title: 'Geändert', start: ev.start, end: ev.end, allDay: false));
      await Future<void>.delayed(Duration.zero);
      await r.sync();
      final onServer = t.server['/cal/a/']!['/cal/a/x.ics']!.ics;
      expect(onServer, contains('SUMMARY:Geändert'));
      expect(onServer, contains('X-UNKNOWN-PROP'));
      expect(r.pendingCount, 0);
    });

    test('Konflikt: Server wurde zwischendurch geändert – nichts wird still überschrieben', () async {
      t.seed('/cal/a/', 'x.ics', _simple);
      await r.sync();
      final ev = r.occurrences(DateTime.utc(2026, 3), DateTime.utc(2026, 4)).single.event;
      t.offline = true;
      await r.update(ev, EventEdit(title: 'Meine', start: ev.start, end: ev.end, allDay: false));
      // anderswo wird der Termin geändert
      t.offline = false;
      t.seed('/cal/a/', 'x.ics', _simple.replaceAll('Termin A', 'Fremd'));
      await r.sync();
      expect(r.conflicts.length, 1);
      expect(t.server['/cal/a/']!['/cal/a/x.ics']!.ics, contains('Fremd'));
      expect(r.conflicts.single.server!.title, contains('Fremd'));
      expect(r.conflicts.single.mine!.title, 'Meine');

      await r.resolve(r.conflicts.single.op.id, keepMine: true);
      await r.sync();
      expect(r.conflicts, isEmpty);
      expect(t.server['/cal/a/']!['/cal/a/x.ics']!.ics, contains('SUMMARY:Meine'));
    });

    test('Konflikt: Server-Fassung übernehmen verwirft meine Änderung', () async {
      t.seed('/cal/a/', 'x.ics', _simple);
      await r.sync();
      final ev = r.occurrences(DateTime.utc(2026, 3), DateTime.utc(2026, 4)).single.event;
      t.offline = true;
      await r.update(ev, EventEdit(title: 'Meine', start: ev.start, end: ev.end, allDay: false));
      t.offline = false;
      t.seed('/cal/a/', 'x.ics', _simple.replaceAll('Termin A', 'Fremd'));
      await r.sync();
      await r.resolve(r.conflicts.single.op.id, keepMine: false);
      expect(r.pendingCount, 0);
      expect(r.occurrences(DateTime.utc(2026, 3), DateTime.utc(2026, 4)).single.event.title, contains('Fremd'));
    });

    test('Löschen wird übertragen; auf dem Server geändert → Konflikt', () async {
      t.seed('/cal/a/', 'x.ics', _simple);
      await r.sync();
      final ev = r.occurrences(DateTime.utc(2026, 3), DateTime.utc(2026, 4)).single.event;
      t.offline = true;
      await r.delete(ev);
      expect(r.occurrences(DateTime.utc(2026, 3), DateTime.utc(2026, 4)), isEmpty);
      t.offline = false;
      t.seed('/cal/a/', 'x.ics', _simple.replaceAll('Termin A', 'Fremd'));
      await r.sync();
      expect(r.conflicts.length, 1);
      await r.resolve(r.conflicts.single.op.id, keepMine: true);
      await r.sync();
      expect(t.server['/cal/a/'], isEmpty);
    });

    test('Auf dem Server gelöschte Termine verschwinden lokal', () async {
      t.seed('/cal/a/', 'x.ics', _simple);
      await r.sync();
      t.server['/cal/a/']!.clear();
      await r.sync();
      expect(r.occurrences(DateTime.utc(2026, 3), DateTime.utc(2026, 4)), isEmpty);
    });

    test('Zwischenspeicher übersteht Neustart', () async {
      t.seed('/cal/a/', 'x.ics', _simple);
      await r.sync();
      final r2 = CalRepo(store: r.store, transport: t, notReady: () => null, autoSync: false);
      await r2.load();
      expect(r2.occurrences(DateTime.utc(2026, 3), DateTime.utc(2026, 4)).length, 1);
    });

    test('Kalender ausblenden', () async {
      t.seed('/cal/a/', 'x.ics', _simple);
      await r.sync();
      await r.setVisible('/cal/a/', false);
      expect(r.occurrences(DateTime.utc(2026, 3), DateTime.utc(2026, 4)), isEmpty);
    });

    test('Viele Termine bleiben schnell', () async {
      for (var i = 0; i < 3000; i++) {
        t.seed('/cal/a/', 'e$i.ics', _simple.replaceAll('UID:u1', 'UID:u$i').replaceAll('20260310', '2026${(i % 12 + 1).toString().padLeft(2, '0')}15'));
      }
      await r.sync();
      final sw = Stopwatch()..start();
      final occ = r.occurrences(DateTime.utc(2026, 3), DateTime.utc(2026, 4));
      expect(occ, isNotEmpty);
      expect(sw.elapsedMilliseconds, lessThan(3000));
    });
  });

  test('Farbe vom Server wird gelesen', () {
    expect(DavCalTransport.parseColor('#0082c9'), 0xFF0082C9);
    expect(DavCalTransport.parseColor('#0082c9ff'), 0xFF0082C9);
    expect(DavCalTransport.parseColor('blau'), isNull);
  });
}
