import 'package:saber/data/move/move_state.dart';

/// Grunddaten der Rubrik „Bewegung“. Uhrzeiten sind Minuten seit Mitternacht.
/// Vorgaben werden nur beim Lesen ergänzt, nie gespeichert.

int _int(Object? v, int fallback) => v is num ? v.toInt() : fallback;
int? _intOrNull(Object? v) => v is num ? v.toInt() : null;

String moveClock(int minutes) => '${(minutes ~/ 60).toString().padLeft(2, '0')}:${(minutes % 60).toString().padLeft(2, '0')}';

const moveWeekdays = ['Mo', 'Di', 'Mi', 'Do', 'Fr', 'Sa', 'So'];

String moveDateKey(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

class MoveWorkDay {
  const MoveWorkDay({this.free = true, this.start = 480, this.end = 1020, this.home = false, this.toMin = 0, this.backMin = 0});

  final bool free, home;
  final int start, end, toMin, backMin;

  /// Fahrzeit hin bzw. zurück; im Homeoffice und an freien Tagen null.
  int get commuteTo => free || home ? 0 : toMin;
  int get commuteBack => free || home ? 0 : backMin;

  Map<String, Object?> toJson() => {'f': free, 's': start, 'e': end, 'h': home, 't': toMin, 'b': backMin};

  static MoveWorkDay? fromJson(Object? j) => j is! Map
      ? null
      : MoveWorkDay(
          free: j['f'] == true,
          start: _int(j['s'], 480),
          end: _int(j['e'], 1020),
          home: j['h'] == true,
          toMin: _int(j['t'], 0),
          backMin: _int(j['b'], 0),
        );

  String get summary {
    if (free) return 'frei';
    final time = '${moveClock(start)}–${moveClock(end)}';
    return home ? '$time · Homeoffice' : '$time · Fahrt $toMin / $backMin min';
  }
}

/// Frühester Beginn und spätestes Ende für Bewegung.
class MoveRest {
  const MoveRest({this.earliest = 420, this.latest = 1260});

  final int earliest, latest;

  Map<String, Object?> toJson() => {'a': earliest, 'z': latest};

  static MoveRest? fromJson(Object? j) => j is! Map ? null : MoveRest(earliest: _int(j['a'], 420), latest: _int(j['z'], 1260));

  String get summary => '${moveClock(earliest)}–${moveClock(latest)}';
}

/// Geschützter Block (Familie, Zeit für mich …).
class MoveBlock {
  const MoveBlock({required this.id, required this.name, required this.weekdays, required this.start, required this.end});

  final String id, name;
  final List<int> weekdays;
  final int start, end;

  Map<String, Object?> toJson() => {'n': name, 'd': weekdays, 's': start, 'e': end};

  static MoveBlock? fromJson(String id, Object? j) => j is! Map
      ? null
      : MoveBlock(
          id: id,
          name: '${j['n'] ?? ''}',
          weekdays: [for (final d in (j['d'] as List? ?? const [])) if (d is num) d.toInt()],
          start: _int(j['s'], 1080),
          end: _int(j['e'], 1200),
        );

  String get summary => '${[for (final d in weekdays) moveWeekdays[d - 1]].join(', ')} ${moveClock(start)}–${moveClock(end)}';
}

enum MoveCalMode { block, hint, ignore }

class MoveCalRule {
  const MoveCalRule(this.mode, {this.duty = false, this.location = true});

  final MoveCalMode mode;

  /// Dienstlicher Kalender: an die KI gehen nur Zeiten und höchstens der bereinigte Ort.
  final bool duty;

  /// Bei dienstlichen Kalendern den Ort mitgeben.
  final bool location;

  Map<String, Object?> toJson() => {'m': mode.name, 'd': duty, 'o': location};

  static MoveCalRule? fromJson(Object? j) => j is! Map
      ? null
      : MoveCalRule(MoveCalMode.values.asNameMap()['${j['m']}'] ?? MoveCalMode.block, duty: j['d'] == true, location: j['o'] != false);
}

enum MoveSlot { morning, noon, evening }

/// Ein Vorhaben mit fester Häufigkeit pro Woche.
class MoveGoal {
  const MoveGoal({
    required this.id,
    required this.name,
    this.perWeek = 1,
    this.minutes,
    this.distanceKm,
    this.speedKmh = 5,
    this.wayFromHome,
    this.wayFromWork,
    this.changeMin = 0,
    this.openFrom,
    this.openTo,
    this.slots = const [],
    this.outdoor = false,
    this.daylight = false,
    this.onWayHome = false,
  });

  final String id, name;
  final int perWeek, changeMin;

  /// Dauer; `null`, solange unbekannt. Bei einer Strecke wird sie aus dem Tempo berechnet.
  final int? minutes, wayFromHome, wayFromWork, openFrom, openTo;
  final double? distanceKm;
  final double speedKmh;
  final List<MoveSlot> slots;
  final bool outdoor, daylight, onWayHome;

  int? get duration {
    final km = distanceKm;
    if (km != null && km > 0 && speedKmh > 0) return (km / speedKmh * 60).round();
    return minutes;
  }

  Map<String, Object?> toJson() => {
    'n': name,
    'w': perWeek,
    'm': ?minutes,
    'km': ?distanceKm,
    'v': speedKmh,
    'wh': ?wayFromHome,
    'ww': ?wayFromWork,
    'c': changeMin,
    'of': ?openFrom,
    'ot': ?openTo,
    'z': [for (final s in slots) s.name],
    'out': outdoor,
    'day': daylight,
    'home': onWayHome,
  };

  static MoveGoal? fromJson(String id, Object? j) => j is! Map
      ? null
      : MoveGoal(
          id: id,
          name: '${j['n'] ?? ''}',
          perWeek: _int(j['w'], 1),
          minutes: _intOrNull(j['m']),
          distanceKm: (j['km'] as num?)?.toDouble(),
          speedKmh: (j['v'] as num?)?.toDouble() ?? 5,
          wayFromHome: _intOrNull(j['wh']),
          wayFromWork: _intOrNull(j['ww']),
          changeMin: _int(j['c'], 0),
          openFrom: _intOrNull(j['of']),
          openTo: _intOrNull(j['ot']),
          slots: [for (final s in (j['z'] as List? ?? const [])) if (MoveSlot.values.asNameMap()['$s'] != null) MoveSlot.values.asNameMap()['$s']!],
          outdoor: j['out'] == true,
          daylight: j['day'] == true,
          onWayHome: j['home'] == true,
        );

  String get summary {
    final d = duration;
    return [
      '$perWeek× pro Woche',
      if (distanceKm != null) '${moveNumber(distanceKm!)} km',
      d == null ? 'Dauer offen' : '$d min',
      if (onWayHome) 'auch auf dem Heimweg',
    ].join(' · ');
  }
}

String moveNumber(double v) => v == v.roundToDouble() ? '${v.round()}' : v.toStringAsFixed(1).replaceAll('.', ',');

/// Lesezugriff auf die Grunddaten.
extension MoveConfig on MoveState {
  MoveWorkDay? work(int weekday) => MoveWorkDay.fromJson(value('work/$weekday'));

  /// Abweichung für einen einzelnen Tag, sonst der Wochentag.
  MoveWorkDay? workOn(DateTime date) => MoveWorkDay.fromJson(value('workday/${moveDateKey(date)}')) ?? work(date.weekday);

  MoveRest rest(int weekday) => MoveRest.fromJson(value('rest/$weekday')) ?? const MoveRest();

  List<MoveBlock> get blocks =>
      [for (final e in withPrefix('block/').entries) ?MoveBlock.fromJson(e.key, e.value)]..sort((a, b) => a.name.compareTo(b.name));

  List<MoveGoal> get goals =>
      [for (final e in withPrefix('goal/').entries) ?MoveGoal.fromJson(e.key, e.value)]..sort((a, b) => a.name.compareTo(b.name));

  int get freeEvenings => _int(value('freeEvenings'), 0);

  MoveCalRule? calRule(String url) => MoveCalRule.fromJson(value('cal/$url'));

  String get fitnessCalendar => '${value('fitnessCal') ?? ''}';

  String get mainDevice => '${value('mainDevice') ?? ''}';

  String deviceName(String id) {
    final n = value('device/$id');
    return n is String && n.isNotEmpty ? n : 'Gerät ${id.length > 4 ? id.substring(0, 4) : id}';
  }

  bool get hasSetup => records.keys.any((k) => (k.startsWith('work/') || k.startsWith('goal/') || k.startsWith('block/')) && records[k]!.value != null);
}

/// Voreinstellung je Kalender, solange nichts gewählt ist: eigene und geteilte Kalender blockieren,
/// Zusatzebenen nicht. `null` = Abo, bei dem Feder nachfragt.
MoveCalMode? defaultCalMode(String url) {
  if (url.startsWith('overlay:sub:')) return null;
  return url.startsWith('overlay:') ? MoveCalMode.ignore : MoveCalMode.block;
}
