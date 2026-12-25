import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/move/move_config.dart';
import 'package:saber/data/move/move_repo.dart';
import 'package:saber/data/move/move_state.dart';

class MemStore implements MoveStore {
  String? data;
  var broken = false, failSave = false;

  @override
  Future<String?> load() async {
    if (broken) throw StateError('gesperrt');
    return data;
  }

  @override
  Future<void> save(String text) async {
    if (failSave) throw StateError('voll');
    data = text;
  }
}

/// Gemeinsamer „Server“ für alle Geräte.
class MemExchange implements MoveExchange {
  MemExchange(this.files);
  final Map<String, String?> files;
  var writes = 0;

  @override
  Future<Map<String, String?>> readAll() async => {...files};

  @override
  Future<void> write(String device, String text) async {
    writes++;
    files[device] = text;
  }
}

class Dev {
  Dev(this.id, Map<String, String?> server, {this.clock = 1000}) : exchange = MemExchange(server) {
    repo = MoveRepo(store: store, exchange: exchange, device: () => id, now: () => DateTime.fromMillisecondsSinceEpoch(clock));
  }

  final String id;
  int clock;
  final store = MemStore();
  final MemExchange exchange;
  late MoveRepo repo;

  /// Neustart: gleiche Dateien, neuer Speicher im Programm.
  void restart() => repo = MoveRepo(store: store, exchange: exchange, device: () => id, now: () => DateTime.fromMillisecondsSinceEpoch(clock));
}

void main() {
  late Map<String, String?> server;
  late Dev a, b;

  setUp(() {
    server = {};
    a = Dev('aaaa', server);
    b = Dev('bbbb', server);
  });

  test('beide ändern offline Verschiedenes: danach ist beides da', () async {
    await a.repo.set('freeEvenings', 2);
    await b.repo.set('fitnessCal', 'https://example.invalid/cal/');
    await a.repo.sync();
    await b.repo.sync();
    await a.repo.sync();
    for (final d in [a, b]) {
      expect(d.repo.state.freeEvenings, 2);
      expect(d.repo.state.fitnessCalendar, 'https://example.invalid/cal/');
    }
  });

  test('derselbe Eintrag: der jüngste Stand gilt auf beiden, mehrfacher Abgleich ändert nichts', () async {
    a.clock = 1000;
    b.clock = 2000;
    await a.repo.set('freeEvenings', 1);
    await b.repo.set('freeEvenings', 3);
    for (var i = 0; i < 3; i++) {
      await a.repo.sync();
      await b.repo.sync();
    }
    expect(a.repo.state.freeEvenings, 3);
    expect(b.repo.state.freeEvenings, 3);
    final writes = a.exchange.writes + b.exchange.writes;
    await a.repo.sync();
    await b.repo.sync();
    expect(a.exchange.writes + b.exchange.writes, writes, reason: 'ohne Änderung wird nichts geschrieben');
  });

  test('nachgehende Uhr: eine spätere Änderung gewinnt trotzdem', () async {
    a.clock = 9000000;
    await a.repo.set('freeEvenings', 1);
    await a.repo.sync();
    b.clock = 5;
    await b.repo.sync();
    await b.repo.set('freeEvenings', 4);
    await b.repo.sync();
    await a.repo.sync();
    expect(a.repo.state.freeEvenings, 4);
  });

  test('Gelöschtes kommt nicht zurück, auch nicht von einem lange ausgeschalteten Gerät', () async {
    await a.repo.set('block/x', const MoveBlock(id: 'x', name: 'Beispiel', weekdays: [1], start: 600, end: 660).toJson());
    await a.repo.sync();
    await b.repo.sync();
    a.clock = 5000;
    await a.repo.set('block/x', null);
    await a.repo.sync();
    // b war aus und hat noch den alten Stand.
    b.clock = 99999999;
    b.restart();
    await b.repo.sync();
    await a.repo.sync();
    expect(a.repo.state.blocks, isEmpty);
    expect(b.repo.state.blocks, isEmpty);
  });

  test('„Alles löschen“ wirkt auf allen Geräten, Neues danach bleibt', () async {
    await a.repo.set('freeEvenings', 2);
    await b.repo.set('mainDevice', 'bbbb');
    await a.repo.sync();
    await b.repo.sync();
    await a.repo.wipe();
    await a.repo.sync();
    await b.repo.sync();
    expect(b.repo.state.records, isEmpty);
    b.clock = 6000;
    await b.repo.set('freeEvenings', 5);
    await b.repo.sync();
    await a.repo.sync();
    expect(a.repo.state.freeEvenings, 5);
    expect(a.repo.state.mainDevice, '');
  });

  test('Tageswerte: jedes Gerät veröffentlicht nur seine eigenen', () async {
    await a.repo.set('day/2030-01-07/steps/aaaa/app.eins', 100);
    await a.repo.sync();
    await b.repo.sync();
    await b.repo.set('day/2030-01-07/steps/bbbb/app.eins', 200);
    await b.repo.sync();
    await a.repo.sync();
    expect(a.repo.state.withPrefix('day/2030-01-07/steps/'), {'aaaa/app.eins': 100, 'bbbb/app.eins': 200});
    expect(MoveState.decode(server['aaaa']!).state.records.keys, ['day/2030-01-07/steps/aaaa/app.eins']);
    expect(MoveState.decode(server['bbbb']!).state.records.keys, ['day/2030-01-07/steps/bbbb/app.eins']);
  });

  test('beschädigte Datei: nichts geht verloren, später wird sie übernommen', () async {
    await b.repo.set('freeEvenings', 2);
    await b.repo.sync();
    final good = server['bbbb']!;
    server['bbbb'] = good.substring(0, good.length ~/ 2);
    await a.repo.set('mainDevice', 'aaaa');
    await a.repo.sync();
    expect(a.repo.error, contains('nicht lesbar'));
    expect(a.repo.state.mainDevice, 'aaaa');
    server['bbbb'] = good;
    await a.repo.sync();
    expect(a.repo.error, isNull);
    expect(a.repo.state.freeEvenings, 2);
  });

  test('gesperrt: nichts wird überschrieben', () async {
    await a.repo.set('freeEvenings', 2);
    await a.repo.sync();
    final stored = a.store.data, file = server['aaaa'];
    a.store.broken = true;
    a.restart();
    expect(await a.repo.set('freeEvenings', 7), isFalse);
    await a.repo.sync();
    expect(a.store.data, stored);
    expect(server['aaaa'], file);
    expect(a.repo.error, contains('nicht lesbar'));
    a.store.broken = false;
    await a.repo.sync();
    expect(a.repo.state.freeEvenings, 2);
  });

  test('Speichern scheitert: Meldung, keine Übertragung behauptet', () async {
    a.store.failSave = true;
    expect(await a.repo.set('freeEvenings', 2), isFalse);
    expect(a.repo.error, isNotNull);
  });

  test('neueres Format wird gemeldet und nicht überschrieben', () async {
    const newer = '{"v":99,"reset":0,"r":{}}';
    server['aaaa'] = newer;
    await a.repo.set('freeEvenings', 2);
    await a.repo.sync();
    expect(server['aaaa'], newer);
    expect(a.repo.error, contains('neuere'));
  });

  test('ohne eigene Daten entsteht keine Datei', () async {
    await a.repo.sync();
    expect(server, isEmpty);
  });

  test('Grunddaten: Hin- und Rückweg, Fahrzeit im Homeoffice null, Dauer aus Strecke', () async {
    await a.repo.setAll({
      'work/1': const MoveWorkDay(free: false, start: 500, end: 900, toMin: 10, backMin: 12).toJson(),
      'work/2': const MoveWorkDay(free: false, home: true, toMin: 10, backMin: 12).toJson(),
      'workday/2030-01-07': const MoveWorkDay().toJson(),
      'goal/g': const MoveGoal(id: 'g', name: 'Runde', perWeek: 3, distanceKm: 4, slots: [MoveSlot.noon]).toJson(),
      'cal/overlay:sub:1': const MoveCalRule(MoveCalMode.block, duty: true, location: false).toJson(),
    });
    final s = a.repo.state;
    expect(s.work(1)!.commuteTo, 10);
    expect(s.work(2)!.commuteBack, 0);
    expect(s.workOn(DateTime(2030, 1, 7))!.free, isTrue);
    expect(s.workOn(DateTime(2030, 1, 14))!.start, 500);
    expect(s.goals.single.duration, 48);
    expect(s.goals.single.slots, [MoveSlot.noon]);
    expect(s.calRule('overlay:sub:1')!.duty, isTrue);
    expect(s.calRule('overlay:sub:1')!.location, isFalse);
    expect(defaultCalMode('overlay:sub:2'), isNull);
    expect(defaultCalMode('overlay:holidays'), MoveCalMode.ignore);
    expect(defaultCalMode('https://example.invalid/c/'), MoveCalMode.block);
  });
}
