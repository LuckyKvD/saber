import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/ai/ai_briefing.dart';
import 'package:saber/data/calendar/cal_model.dart';
import 'package:saber/data/move/ai_calendar_guard.dart';
import 'package:saber/data/move/move_config.dart';
import 'package:saber/data/move/move_state.dart';
import 'package:saber/data/search/ai_search.dart';
import 'package:saber/data/search/global_search.dart';
import 'package:saber/data/tasks/nextcloud_dav.dart';
import 'package:saber/data/weather/weather_service.dart';
import 'package:saber/pages/home/dash/dash_briefing.dart';
import 'package:saber/pages/home/dash/dash_extra.dart' show DashMailData;

import 'dash_test_support.dart';

const work = 'https://cloud.example.org/cal/work/';
const own = 'https://cloud.example.org/cal/own/';
const unknown = 'https://cloud.example.org/cal/other/';

MoveState _state(Map<String, Object?> values) {
  final s = MoveState();
  for (final e in values.entries) {
    s.records[e.key] = MoveRecord(e.value, 1, 'a');
  }
  return s;
}

AiCalendarGuard _guard({bool location = true}) => AiCalendarGuard(_state({
  'cal/$work': MoveCalRule(MoveCalMode.block, duty: true, location: location).toJson(),
  // Freigabe und „dienstlich“ zugleich: dienstlich gewinnt.
  'aititle/$work': true,
  'aititle/$own': true,
}));

final _now = DateTime(2026, 12, 21, 7);

DavEvent _event(String title, int hour, String? url, {String? location}) =>
    DavEvent(title: title, start: DateTime(2026, 12, 21, hour), end: DateTime(2026, 12, 21, hour + 1), allDay: false, calendarUrl: url, location: location);

class _Host extends FakeHost {
  _Host(this.list) : super(now: _now);
  final List<DavEvent> list;
  @override
  List<DavEvent> get events => list;
  @override
  List<DavEvent> get monthEvents => const [];
}

Future<String> _request(List<DavEvent> events, AiCalendarGuard guard) async => AiBriefing.request(await collectBriefing(
  _Host(events),
  BriefingRange.day,
  now: _now,
  guard: guard,
  resume: const [],
  loadMail: (n, u) async => const DashMailData(),
  eventWeather: (l, w, a) async => const WxPoint(code: 0, temp: 3, rain: 0),
));

void main() {
  test('ohne Einstellungen geht kein Titel und kein Ort hinaus', () async {
    final r = await _request([_event('Geheimrunde', 9, work, location: 'Saal Nord'), _event('Privates', 11, own), _event('Ohne Kalender', 13, null)], AiCalendarGuard());
    for (final t in ['Geheimrunde', 'Privates', 'Ohne Kalender', 'Saal Nord']) {
      expect(r, isNot(contains(t)));
    }
    expect(r, contains('09:00 Termin'));
  });

  test('dienstlich: nur Zeit und bereinigter Ort, freigegeben: Titel', () async {
    final r = await _request([
      _event('Geheimrunde', 9, work, location: 'Saal Nord; https://meet.example.com/abc, Einwahl +49 30 1234567'),
      _event('Zahnpflege', 11, own, location: 'Praxisweg 2'),
      _event('Fremdes', 13, unknown),
    ], _guard());
    expect(r, contains('09:00 dienstlicher Termin (Saal Nord)'));
    expect(r, contains('Zahnpflege (Praxisweg 2)'));
    expect(r, contains('13:00 Termin'));
    for (final t in ['Geheimrunde', 'Fremdes', 'meet.example', '1234567', 'Einwahl']) {
      expect(r, isNot(contains(t)));
    }
  });

  test('dienstlich ohne Ort: auch keine Wetterzeile zum Terminort', () async {
    final r = await _request([_event('Geheimrunde', 9, work, location: 'Saal Nord')], _guard(location: false));
    expect(r, isNot(contains('Saal Nord')));
    expect(r, isNot(contains('Am Terminort')));
    expect(r, contains('dienstlicher Termin'));
  });

  test('derselbe Termin in zwei Kalendern: die strengere Regel gilt', () async {
    final r = await _request([_event('Geheimrunde', 9, own), _event('Geheimrunde', 9, work)], _guard());
    expect(r, isNot(contains('Geheimrunde')));
    expect(r, contains('dienstlicher Termin'));
  });

  test('abweichende Schreibweise der Adresse trifft dieselbe Regel', () {
    final g = _guard();
    expect(g.share('https://other.example.org/cal/work'), AiEventShare.place);
    expect(g.share('https://cloud.example.org/cal/own'), AiEventShare.full);
    expect(g.share(''), AiEventShare.times);
  });

  test('Ort bereinigen', () {
    expect(AiCalendarGuard.cleanLocation('Microsoft Teams-Besprechung'), '');
    expect(AiCalendarGuard.cleanLocation('Musterstraße 12, 12345 Musterstadt'), 'Musterstraße 12, 12345 Musterstadt');
    expect(AiCalendarGuard.cleanLocation('Raum 4\nMeeting-ID: 987 654 321'), 'Raum 4');
    expect(AiCalendarGuard.cleanLocation('tel:+4930123456 post@example.org'), '');
  });

  test('KI-Suche sendet bei Terminen weder Titel noch Beschreibung', () {
    CalOccurrence occ(String url) {
      final e = CalEvent(
        uid: '1',
        href: 'x',
        calendarUrl: url,
        title: 'Geheimrunde',
        start: DateTime(2026, 12, 21, 9),
        end: DateTime(2026, 12, 21, 10),
        allDay: false,
        description: 'Vertraulich',
        location: 'Saal Nord',
      );
      return CalOccurrence(e, e.start, e.end);
    }

    final hit = GlobalHit(kind: GlobalKind.termin, title: 'Geheimrunde', subtitle: '21.12.2026 09:00', snippet: 'Vertraulich', score: 1, ref: occ(work));
    for (final p in [AiSearch.prompt('Wann?', [hit]), AiSearch.prompt('Wann?', [hit], guard: _guard())]) {
      expect(p, isNot(contains('Geheimrunde')));
      expect(p, isNot(contains('Vertraulich')));
      expect(p, contains('21.12.2026 09:00'));
    }
    expect(AiSearch.prompt('Wann?', [hit], guard: _guard()), contains('dienstlicher Termin'));
  });
}
