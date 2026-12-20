import 'package:feder_net/feder_net.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/net/net_countries.dart';
import 'package:saber/data/net/net_policy.dart';

NetInput _in(
  String kind, {
  String country = 'de',
  bool metered = false,
  bool euOnly = true,
  bool saver = false,
  bool mobile = true,
  bool roaming = true,
}) => NetInput(
  kind: kind,
  metered: metered,
  country: country,
  roamingEuOnly: euOnly,
  countries: NetCountries.parse(NetCountries.defaultText),
  dataSaver: saver,
  syncMobile: mobile,
  syncRoaming: roaming,
);

NetWait? _w(NetInput i, {int? bytes = 0, bool bg = false, bool once = false, bool released = false}) =>
    NetPolicy.decide(i, bytes: bytes, background: bg, allowOnce: once, released: released).wait;

void main() {
  test('WLAN und kein Netz: immer erlaubt', () {
    expect(_w(_in('wifi', saver: true), bytes: null, bg: true), isNull);
    expect(_w(_in('none'), bg: true), isNull);
    expect(_w(_in('unknown')), isNull);
  });

  group('Roaming mit Länderliste', () {
    test('Land in der Liste (EU, Schweiz, Vereinigtes Königreich) ist erlaubt', () {
      for (final c in ['fr', 'ch', 'gb', 'no', 'is', 'li']) {
        expect(_w(_in('roaming', country: c)), isNull, reason: c);
      }
    });
    test('Drittland und unbekanntes Land warten, auch wenn Roaming erlaubt ist', () {
      expect(_w(_in('roaming', country: 'jm')), NetWait.roamingOutside);
      expect(_w(_in('roaming', country: '')), NetWait.roamingOutside);
      expect(_w(_in('roaming', country: 'jm'), bg: true), NetWait.roamingOutside);
    });
    test('Freigabe: einmalig oder zeitlich hebt die Sperre auf', () {
      expect(_w(_in('roaming', country: 'jm'), once: true), isNull);
      expect(_w(_in('roaming', country: 'jm'), released: true), isNull);
    });
    test('Schalter aus: altes Verhalten', () {
      expect(_w(_in('roaming', country: 'jm', euOnly: false)), isNull);
      expect(_w(_in('roaming', country: 'jm', euOnly: false), bg: true), isNull);
      expect(_w(_in('roaming', country: 'jm', euOnly: false, roaming: false), bg: true), NetWait.allowedNet);
    });
    test('Liste ändert sich mit dem Land (Länderwechsel)', () {
      expect(_w(_in('roaming', country: 'at')), isNull);
      expect(_w(_in('roaming', country: 'us')), NetWait.roamingOutside);
    });
  });

  group('Hintergrund', () {
    test('Mobilfunk braucht den Schalter', () {
      expect(_w(_in('cell', mobile: false), bg: true), NetWait.allowedNet);
      expect(_w(_in('cell'), bg: true), isNull);
      expect(_w(_in('cell', mobile: false)), isNull);
    });
    test('Roaming in der Liste braucht den Roaming-Schalter im Hintergrund', () {
      expect(_w(_in('roaming', country: 'fr', roaming: false), bg: true), NetWait.allowedNet);
      expect(_w(_in('roaming', country: 'fr'), bg: true), isNull);
    });
    test('Einmal erlauben umgeht den Hintergrund-Schalter', () {
      expect(_w(_in('cell', mobile: false), bg: true, once: true), isNull);
    });
  });

  group('Datensparmodus und Größe', () {
    test('große Datei wartet im Mobilfunk, kleine nicht', () {
      expect(_w(_in('cell', saver: true), bytes: 60 * 1024 * 1024), NetWait.wifi);
      expect(_w(_in('cell', saver: true), bytes: 1024), isNull);
      expect(_w(_in('cell', saver: true), bytes: null), NetWait.wifi);
      expect(_w(_in('cell'), bytes: 60 * 1024 * 1024), isNull);
    });
    test('Hotspot zählt wie Mobilfunk, aber nicht als Roaming', () {
      expect(_w(_in('wifi', metered: true, saver: true), bytes: 100 * 1024 * 1024), NetWait.wifi);
      expect(_w(_in('wifi', metered: true, country: 'jm'), bytes: 100 * 1024 * 1024), isNull);
      expect(_w(_in('wifi', metered: true, mobile: false), bg: true), NetWait.allowedNet);
    });
    test('Doppel-SIM: das Land der Daten-SIM entscheidet', () {
      expect(_w(_in('roaming', country: 'de')), isNull);
    });
  });

  group('Zustand', () {
    tearDown(NetPolicy.reset);
    test('Freigabe läuft nach 15 Minuten ab', () {
      var now = DateTime(2026, 1, 1, 12);
      NetPolicy.clock = () => now;
      NetPolicy.releaseFor(const Duration(minutes: 15));
      expect(NetPolicy.released, isTrue);
      now = now.add(const Duration(minutes: 16));
      expect(NetPolicy.released, isFalse);
      NetPolicy.clock = DateTime.now;
    });
    test('Einmal-Freigabe gilt nur für diese Übertragung', () {
      NetPolicy.allowOnce('a');
      expect(NetPolicy.isAllowedOnce('a'), isTrue);
      expect(NetPolicy.isAllowedOnce('b'), isFalse);
      NetPolicy.finished('a');
      expect(NetPolicy.isAllowedOnce('a'), isFalse);
    });
    test('Simulation schaltet sich nach 30 Minuten ab', () {
      var now = DateTime(2026, 1, 1, 12);
      NetPolicy.clock = () => now;
      NetPolicy.simulate(const NetInfo(type: 'roaming', metered: false, country: 'jm'));
      expect(NetPolicy.simulating.value, isTrue);
      expect(NetPolicy.observed().$3, 'jm');
      now = now.add(const Duration(minutes: 31));
      expect(NetPolicy.simulated, isNull);
      expect(NetPolicy.simulating.value, isFalse);
      NetPolicy.clock = DateTime.now;
    });
  });

  test('Länderliste: Standard enthält Schweiz, Vereinigtes Königreich, Norwegen, nicht USA', () {
    final s = NetCountries.parse(NetCountries.defaultText);
    expect(s.containsAll(['de', 'ch', 'gb', 'no', 'is', 'li']), isTrue);
    expect(s.contains('us'), isFalse);
    expect(s.length, 32);
    expect(NetCountries.name('ch'), 'Schweiz');
    expect(NetCountries.parse(NetCountries.encode({'us', 'de'})), {'us', 'de'});
  });
}
