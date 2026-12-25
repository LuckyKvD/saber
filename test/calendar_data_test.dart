import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/calendar/cal_model.dart';
import 'package:saber/data/calendar/cal_repo.dart';
import 'package:saber/data/calendar/cal_store.dart';
import 'package:saber/data/calendar/cal_transport.dart';
import 'package:saber/data/calendar/ics.dart';
import 'package:saber/data/calendar/overlays.dart';
import 'package:saber/data/calendar/repeat_spec.dart';
import 'package:saber/data/calendar/recurrence.dart';
import 'package:saber/data/net_errors.dart';
import 'package:saber/data/notify/reminder_planner.dart';
import 'package:saber/data/tasks/nextcloud_dav.dart';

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
  Future<CalPutResult> move(String href, String to) async {
    check();
    final from = server.keys.firstWhere(href.startsWith);
    final into = server.keys.firstWhere(to.startsWith);
    final cur = server[from]!.remove(href);
    if (cur == null) return const CalPutResult(404);
    server[into]![to] = CalObject(href: to, calendarUrl: into, ics: cur.ics, etag: cur.etag);
    return const CalPutResult(201);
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

class FakeHttp implements OverlayHttp {
  final Map<String, String> pages = {};
  final List<String> calls = [];

  @override
  Future<String?> get(Uri url) async {
    calls.add(url.toString());
    for (final e in pages.entries) {
      if (url.toString().contains(e.key)) return e.value;
    }
    return null;
  }
}

const _daily = 'BEGIN:VCALENDAR\r\nBEGIN:VEVENT\r\nUID:d1\r\nDTSTART:20260105T080000Z\r\nDTEND:20260105T090000Z\r\n'
    'RRULE:FREQ=DAILY;COUNT=3\r\nSUMMARY:Serie\r\nATTENDEE:mailto:test@example.org\r\n'
    'BEGIN:VALARM\r\nACTION:DISPLAY\r\nDESCRIPTION:Alarm\r\nTRIGGER:-PT10M\r\nEND:VALARM\r\nEND:VEVENT\r\nEND:VCALENDAR\r\n';

const _liga = '[{"matchID":1,"matchDateTimeUTC":"2026-08-09T11:30:00Z","team1":{"teamName":"FC St. Pauli"},'
    '"team2":{"teamName":"SpVgg Greuther Fürth"},"matchIsFinished":true,"leagueName":"2. Bundesliga 2026/27",'
    '"group":{"groupName":"1. Spieltag"},"matchResults":[{"resultTypeID":1,"pointsTeam1":0,"pointsTeam2":1},'
    '{"resultTypeID":2,"pointsTeam1":2,"pointsTeam2":1}],"location":{"locationStadium":"Millerntor-Stadion"}},'
    '{"matchID":2,"matchDateTimeUTC":"2026-08-14T16:30:00Z","team1":{"teamName":"Holstein Kiel"},'
    '"team2":{"teamName":"FC St. Pauli"},"matchIsFinished":false,"leagueName":"2. Bundesliga 2026/27","matchResults":[]}]';

CalRepo _repo(FakeTransport t, {OverlayHttp? http}) => CalRepo(
  store: MemoryCalStore(),
  transport: t,
  notReady: () => null,
  autoSync: false,
  clock: () => DateTime.utc(2026, 3, 1, 12),
  overlayHttp: http ?? FakeHttp(),
);

void main() {
  test('Termin zieht in einen anderen Kalender um, offline bleibt alles liegen', () async {
    final t = FakeTransport();
    t.server['/cal/b/'] = {};
    t.calendars.add(const CalCalendar(url: '/cal/b/', name: 'Kalender B', color: 0xFF445566));
    t.seed('/cal/a/', 'x.ics', _daily);
    final repo = _repo(t);
    await repo.load();
    await repo.sync();
    final ev = repo.master('/cal/a/', 'd1')!;
    t.offline = true;
    expect(await repo.reachable(), isFalse);
    expect(await repo.move(ev, t.calendars.last), isNotNull);
    expect(repo.master('/cal/a/', 'd1'), isNotNull);
    t.offline = false;
    expect(await repo.move(ev, t.calendars.last), isNull);
    expect(repo.master('/cal/a/', 'd1'), isNull);
    expect(repo.master('/cal/b/', 'd1'), isNotNull);
    expect(t.server['/cal/a/'], isEmpty);
    expect(t.server['/cal/b/']!.keys.single, '/cal/b/x.ics');
  });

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

  group('Offline', () {
    test('Abgleich ohne Netz versucht nichts und meldet Offline', () async {
      final t = FakeTransport();
      final r = _repo(t);
      NetErrors.markOffline();
      addTearDown(NetErrors.markOnline);
      final rep = await r.sync();
      expect(rep.error, 'Offline');
      expect(r.lastError, 'Offline');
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

  group('Einzelne Wiederholungen', () {
    test('Löschen einer Wiederholung setzt EXDATE', () {
      final out = Ics.deleteOccurrence(_daily, DateTime.utc(2026, 1, 6, 8), allDay: false);
      expect(out, contains('EXDATE:20260106T080000Z'));
      final occ = Recurrence.expand(Ics.parseEvents(_obj(out)), DateTime(2026), DateTime(2027));
      expect(occ.length, 2);
    });

    test('Eine Wiederholung ändern: abweichende Instanz, Serie und Alarm bleiben', () {
      final start = DateTime.utc(2026, 1, 6, 8);
      final out = Ics.overrideOccurrence(
        _daily,
        start,
        EventEdit(title: 'Nur heute', start: DateTime.utc(2026, 1, 6, 14), end: DateTime.utc(2026, 1, 6, 15), allDay: false),
        now: DateTime.utc(2026, 1, 1),
      );
      expect(out, contains('RECURRENCE-ID:20260106T080000Z'));
      expect(out, contains('RRULE:FREQ=DAILY;COUNT=3'));
      expect(out, contains('DESCRIPTION:Alarm'));
      final occ = Recurrence.expand(Ics.parseEvents(_obj(out)), DateTime(2026), DateTime(2027));
      expect(occ.length, 3);
      final o = occ.firstWhere((x) => x.event.title == 'Nur heute');
      expect(o.start.toUtc(), DateTime.utc(2026, 1, 6, 14));
      // nochmal ändern: keine zweite Instanz
      final again = Ics.overrideOccurrence(
        out,
        start,
        EventEdit(title: 'Noch mal', start: DateTime.utc(2026, 1, 6, 14), end: DateTime.utc(2026, 1, 6, 15), allDay: false),
      );
      expect('RECURRENCE-ID'.allMatches(again).length, 1);
    });

    test('Abweichende Instanz löschen entfernt sie und setzt EXDATE', () {
      final start = DateTime.utc(2026, 1, 6, 8);
      var out = Ics.overrideOccurrence(
        _daily,
        start,
        EventEdit(title: 'X', start: DateTime.utc(2026, 1, 6, 14), end: DateTime.utc(2026, 1, 6, 15), allDay: false),
      );
      out = Ics.deleteOccurrence(out, start, allDay: false);
      expect(out, isNot(contains('RECURRENCE-ID')));
      expect(Recurrence.expand(Ics.parseEvents(_obj(out)), DateTime(2026), DateTime(2027)).length, 2);
    });
  });

  group('Ebenen', () {
    test('Feiertage Rheinland-Pfalz 2027', () {
      expect(Overlays.easter(2027), DateTime(2027, 3, 28));
      expect(Overlays.easter(2026), DateTime(2026, 4, 5));
      final h = {for (final x in Overlays.holidays(2027)) x.name: x.date};
      expect(h['Karfreitag'], DateTime(2027, 3, 26));
      expect(h['Ostermontag'], DateTime(2027, 3, 29));
      expect(h['Christi Himmelfahrt'], DateTime(2027, 5, 6));
      expect(h['Pfingstmontag'], DateTime(2027, 5, 17));
      expect(h['Fronleichnam'], DateTime(2027, 5, 27));
      expect(h.length, 11);
      expect(h.containsKey('Reformationstag'), isFalse);
    });

    test('Spielplan: Ergebnis steht nach dem Spiel im Titel', () {
      final objs = Overlays.parseOpenLiga(_liga);
      final ev = [for (final o in objs) ...Ics.parseEvents(o)];
      expect(ev.length, 2);
      expect(ev[0].title, 'FC St. Pauli 2:1 SpVgg Greuther Fürth');
      expect(ev[0].location, 'Millerntor-Stadion');
      expect(ev[0].start.toUtc(), DateTime.utc(2026, 8, 9, 11, 30));
      expect(ev[1].title, 'Holstein Kiel – FC St. Pauli');
    });

    test('Spielplan: häufiger nachfragen, wenn ein Spiel läuft', () {
      final objs = Overlays.parseOpenLiga(_liga);
      final fetched = DateTime.utc(2026, 8, 14, 15).millisecondsSinceEpoch;
      // Spiel 2 läuft (16:30 UTC) – nach 20 Minuten veraltet
      expect(Overlays.stPauliStale(objs, fetched, DateTime.utc(2026, 8, 14, 17)), isTrue);
      // kein Spiel in der Nähe: erst nach 12 Stunden
      final calm = DateTime.utc(2026, 8, 20, 10).millisecondsSinceEpoch;
      expect(Overlays.stPauliStale(objs, calm, DateTime.utc(2026, 8, 20, 15, 30)), isFalse);
      expect(Overlays.stPauliStale(objs, calm, DateTime.utc(2026, 8, 21, 4)), isTrue);
    });

    test('Saison wechselt im Juli', () {
      expect(Overlays.season(DateTime(2026, 12, 5)), 2026);
      expect(Overlays.season(DateTime(2027, 3, 1)), 2026);
      expect(Overlays.season(DateTime(2027, 7, 1)), 2027);
    });

    test('Repo zeigt Feiertage, Gamescom, Spielplan und ein Abo; Ausblenden wirkt', () async {
      final t = FakeTransport();
      final http = FakeHttp()
        ..pages['getmatchdata/bl2/'] = _liga
        ..pages['abo.example.org'] = 'BEGIN:VCALENDAR\r\nBEGIN:VEVENT\r\nUID:a1\r\nDTSTART;VALUE=DATE:20260320\r\nSUMMARY:Abo-Termin\r\nEND:VEVENT\r\nEND:VCALENDAR\r\n';
      final r = _repo(t, http: http);
      await r.load();
      await r.addSub('Mein Abo', 'webcal://abo.example.org/x.ics');
      await r.refreshOverlays(force: true);
      final feb = r.occurrences(DateTime(2026, 8, 1), DateTime(2026, 9, 1));
      expect(feb.any((o) => o.event.title.contains('FC St. Pauli 2:1')), isTrue);
      expect(feb.any((o) => o.event.title.startsWith('Gamescom 2026')), isTrue);
      final dec = r.occurrences(DateTime(2026, 12, 24), DateTime(2026, 12, 28));
      expect(dec.map((o) => o.event.title), containsAll(['1. Weihnachtstag', '2. Weihnachtstag']));
      expect(r.occurrences(DateTime(2026, 3, 1), DateTime(2026, 4, 1)).any((o) => o.event.title == 'Abo-Termin'), isTrue);
      await r.setVisible(Overlays.holidaysId, false);
      expect(r.occurrences(DateTime(2026, 12, 24), DateTime(2026, 12, 28)), isEmpty);
      // Neustart: aus dem Zwischenspeicher
      final r2 = CalRepo(store: r.store, transport: t, notReady: () => null, autoSync: false, overlayHttp: FakeHttp());
      await r2.load();
      expect(r2.occurrences(DateTime(2026, 8, 1), DateTime(2026, 9, 1)).any((o) => o.event.title.contains('2:1')), isTrue);
    });

    test('Nicht erreichbarer Spielplan lässt den alten Stand stehen', () async {
      final t = FakeTransport();
      final http = FakeHttp()..pages['getmatchdata/bl2/'] = _liga;
      final r = _repo(t, http: http);
      await r.load();
      await r.refreshOverlays(force: true);
      http.pages.clear();
      await r.refreshOverlays(force: true);
      expect(r.occurrences(DateTime(2026, 8, 1), DateTime(2026, 9, 1)).any((o) => o.event.title.contains('2:1')), isTrue);
    });
  });

  group('Serie im Repo', () {
    test('Eine Wiederholung ändern/löschen wird zum Server übertragen', () async {
      final t = FakeTransport();
      t.seed('/cal/a/', 'd.ics', _daily);
      final r = _repo(t);
      await r.load();
      await r.sync();
      List<CalOccurrence> mine() => r.occurrences(DateTime.utc(2026, 1), DateTime.utc(2026, 2)).where((o) => o.event.uid == 'd1').toList();
      final all = mine();
      expect(all.length, 3);
      final second = all[1];
      await r.updateInstance(second.event, second.start, EventEdit(title: 'Nur ich', start: second.start, end: second.end, allDay: false));
      await r.deleteInstance(all[2].event, all[2].start);
      await r.sync();
      final onServer = t.server['/cal/a/']!['/cal/a/d.ics']!.ics;
      expect(onServer, contains('RECURRENCE-ID'));
      expect(onServer, contains('EXDATE'));
      final now = mine();
      expect(now.length, 2);
      expect(now.any((o) => o.event.title == 'Nur ich'), isTrue);
    });

    test('Suche findet Titel, Ort und Notizen; Serien mit nächstem Vorkommen', () async {
      final t = FakeTransport();
      t.seed('/cal/a/', 'x.ics', _simple);
      t.seed('/cal/a/', 'd.ics', _daily);
      final r = _repo(t);
      await r.load();
      await r.sync();
      expect(r.search('komma').single.event.uid, 'u1');
      expect(r.search('serie').single.event.uid, 'd1');
      expect(r.search('gibtsnicht'), isEmpty);
      expect(r.search('  '), isEmpty);
    });
  });

  group('Serientermine anlegen', () {
    test('Wiederholung: Formular <-> RRULE', () {
      final w = RepeatSpec(kind: RepeatKind.weekly, interval: 2, weekdays: {1, 3}, end: RepeatEnd.count, count: 6);
      expect(w.toRrule(allDay: false), 'FREQ=WEEKLY;INTERVAL=2;BYDAY=MO,WE;COUNT=6');
      final back = RepeatSpec.parse('FREQ=WEEKLY;INTERVAL=2;BYDAY=MO,WE;COUNT=6');
      expect(back.kind, RepeatKind.weekly);
      expect(back.interval, 2);
      expect(back.weekdays, {1, 3});
      expect(back.end, RepeatEnd.count);
      expect(back.count, 6);
      expect(RepeatSpec(kind: RepeatKind.none).toRrule(allDay: false), isNull);
      final u = RepeatSpec(kind: RepeatKind.daily, end: RepeatEnd.until, until: DateTime(2026, 5, 31));
      expect(u.toRrule(allDay: true), 'FREQ=DAILY;UNTIL=20260531');
      expect(RepeatSpec.parse('FREQ=DAILY;UNTIL=20260531').until, DateTime(2026, 5, 31));
    });

    test('Komplizierte Regel bleibt unverändert', () {
      final c = RepeatSpec.parse('FREQ=MONTHLY;BYDAY=2TU');
      expect(c.custom, isTrue);
      expect(c.toRrule(allDay: false), 'FREQ=MONTHLY;BYDAY=2TU');
      expect(RepeatSpec.parse('FREQ=YEARLY;BYMONTH=3;BYMONTHDAY=1').custom, isTrue);
    });

    test('Neuer Serientermin wird mit Regel geschrieben und wiederholt sich', () {
      final s = DateTime(2026, 6, 1, 9);
      final out = Ics.build(
        'neu-1',
        EventEdit(title: 'Jeden Montag', start: s, end: s.add(const Duration(hours: 1)), allDay: false, rrule: 'FREQ=WEEKLY;COUNT=3'),
        now: DateTime.utc(2026, 5, 1),
      );
      expect(out, contains('RRULE:FREQ=WEEKLY;COUNT=3'));
      final occ = Recurrence.expand(Ics.parseEvents(_obj(out)), DateTime(2026, 6), DateTime(2026, 8));
      expect(occ.length, 3);
    });

    test('Regel nachträglich setzen, ändern und entfernen; anderes bleibt erhalten', () {
      final e = Ics.parseEvents(_obj(_simple)).single;
      EventEdit ed(String? r, {bool edit = true}) =>
          EventEdit(title: 'T', start: e.start, end: e.end, allDay: false, rrule: r, editRrule: edit);
      var out = Ics.applyEdit(_simple, ed('FREQ=DAILY;COUNT=2'));
      expect(out, contains('RRULE:FREQ=DAILY;COUNT=2'));
      expect(out, contains('X-UNKNOWN-PROP'));
      out = Ics.applyEdit(out, ed('FREQ=WEEKLY'));
      expect('RRULE'.allMatches(out).length, 1);
      expect(out, contains('RRULE:FREQ=WEEKLY'));
      // unberührt lassen
      expect(Ics.applyEdit(out, ed(null, edit: false)), contains('RRULE:FREQ=WEEKLY'));
      out = Ics.applyEdit(out, ed(null));
      expect(out, isNot(contains('RRULE')));
      expect(out, contains('ATTENDEE'));
    });

    test('Im Repo: Serie anlegen und zum Server übertragen', () async {
      final t = FakeTransport();
      final r = _repo(t);
      await r.load();
      await r.sync();
      final s = DateTime(2026, 7, 6, 10);
      await r.create(
        t.calendars.first,
        EventEdit(title: 'Serie neu', start: s, end: s.add(const Duration(hours: 1)), allDay: false, rrule: 'FREQ=DAILY;COUNT=4'),
      );
      await r.sync();
      expect(t.server['/cal/a/']!.values.single.ics, contains('RRULE:FREQ=DAILY;COUNT=4'));
      expect(r.occurrences(DateTime(2026, 7), DateTime(2026, 8)).where((o) => o.event.title == 'Serie neu').length, 4);
    });
  });

  group('Erinnerungen', () {
    test('VALARM wird gelesen (relativ zu Beginn und Ende, absolute werden übergangen)', () {
      const ics = 'BEGIN:VCALENDAR\r\nBEGIN:VEVENT\r\nUID:a1\r\nDTSTART:20260310T090000Z\r\nDTEND:20260310T100000Z\r\nSUMMARY:X\r\n'
          'BEGIN:VALARM\r\nACTION:DISPLAY\r\nTRIGGER:-PT15M\r\nEND:VALARM\r\n'
          'BEGIN:VALARM\r\nACTION:DISPLAY\r\nTRIGGER:-P1D\r\nEND:VALARM\r\n'
          'BEGIN:VALARM\r\nACTION:DISPLAY\r\nTRIGGER;RELATED=END:-PT10M\r\nEND:VALARM\r\n'
          'BEGIN:VALARM\r\nACTION:DISPLAY\r\nTRIGGER;VALUE=DATE-TIME:20260309T080000Z\r\nEND:VALARM\r\n'
          'END:VEVENT\r\nEND:VCALENDAR\r\n';
      final e = Ics.parseEvents(_obj(ics)).single;
      expect(e.alarms, [1440, 15, -50]);
      final d = NextcloudDav.parseEvents(ics).single;
      expect(d.alarms, [1440, 15, -50]);
    });

    test('Erinnerungen ersetzen, unverändert lassen und neu anlegen', () {
      final e = Ics.parseEvents(_obj(_simple)).single;
      expect(e.alarms, [15]);
      EventEdit ed(List<int>? a) => EventEdit(title: 'T', start: e.start, end: e.end, allDay: false, alarms: a);
      // null: unverändert
      expect(Ics.applyEdit(_simple, ed(null)), contains('TRIGGER:-PT15M'));
      // ersetzen
      var out = Ics.applyEdit(_simple, ed([60, 0, 2880]));
      expect(out, isNot(contains('-PT15M')));
      expect(out, contains('TRIGGER:-PT1H'));
      expect(out, contains('TRIGGER:PT0S'));
      expect(out, contains('TRIGGER:-P2D'));
      expect('BEGIN:VALARM'.allMatches(out).length, 3);
      expect(out, contains('ATTENDEE'));
      expect(out, contains('X-UNKNOWN-PROP'));
      // alle entfernen
      out = Ics.applyEdit(out, ed([]));
      expect(out, isNot(contains('VALARM')));
      // neuer Termin
      final n = Ics.build('n1', EventEdit(title: 'N', start: e.start, end: e.end, allDay: false, alarms: [30]));
      expect(Ics.parseEvents(_obj(n)).single.alarms, [30]);
    });

    test('Planer: eigene Erinnerungen vor globalem Vorlauf; ganztägig bezogen auf 00:00', () {
      final now = DateTime(2026, 3, 1, 12);
      final timed = DavEvent(title: 'A', start: DateTime(2026, 3, 2, 10), end: DateTime(2026, 3, 2, 11), allDay: false, href: '/h/a.ics', alarms: const [60, 0]);
      final plain = DavEvent(title: 'B', start: DateTime(2026, 3, 3, 10), end: DateTime(2026, 3, 3, 11), allDay: false, href: '/h/b.ics');
      final day = DavEvent(title: 'C', start: DateTime(2026, 3, 5), end: DateTime(2026, 3, 6), allDay: true, href: '/h/c.ics', alarms: const [900]);
      final p = ReminderPlanner.plan(
        events: [timed, plain, day],
        tasks: const [],
        now: now,
        withEvents: true,
        withTasks: false,
        leadMinutes: 15,
        acked: (_) => false,
      );
      expect(p.map((n) => n.when).toList(), [
        DateTime(2026, 3, 2, 9),
        DateTime(2026, 3, 2, 10),
        DateTime(2026, 3, 3, 9, 45),
        DateTime(2026, 3, 4, 9),
      ]);
      expect(p.map((n) => n.key).toSet().length, 4);
      // Bestätigte Erinnerung kommt nicht wieder
      final key = ReminderPlanner.alarmKey(timed, 60);
      final q = ReminderPlanner.plan(events: [timed], tasks: const [], now: now, withEvents: true, withTasks: false, leadMinutes: 15, acked: (k) => k == key);
      expect(q.length, 1);
    });
  });

  test('Farbe vom Server wird gelesen', () {
    expect(DavCalTransport.parseColor('#0082c9'), 0xFF0082C9);
    expect(DavCalTransport.parseColor('#0082c9ff'), 0xFF0082C9);
    expect(DavCalTransport.parseColor('blau'), isNull);
  });
}
