import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/call_list.dart';
import 'package:saber/data/call_log.dart';
import 'package:saber/data/phone.dart';

CallEntry _e({String number = '+4967011234', String? name, int type = 1, int duration = 30, String? sim}) =>
    CallEntry(number: number, name: name, type: type, date: DateTime(2026, 12, 17, 14, 5), duration: duration, sim: sim);

void main() {
  group('Rufnummern vergleichen', () {
    test('letzte Ziffern', () {
      expect(numberTail('+49 6701 1234'), '967011234');
      expect(numberTail('123'), '123');
    });

    test('Kontaktname über Endziffern, auch mit anderer Schreibweise', () {
      final idx = buildNameIndex([
        (name: 'Beispiel Person', numbers: ['06701 123456']),
        (name: 'Zweite Person', numbers: ['+49 170 9876543']),
      ]);
      expect(callEntryTitle(_e(number: '+496701123456'), idx), 'Beispiel Person');
      expect(callEntryTitle(_e(number: '0170 9876543'), idx), 'Zweite Person');
    });

    test('eigener Name von Android geht vor, sonst Nummer, sonst Unbekannt', () {
      final idx = buildNameIndex([(name: 'Beispiel Person', numbers: ['06701 123456'])]);
      expect(callEntryTitle(_e(number: '06701123456', name: 'Gespeichert'), idx), 'Gespeichert');
      expect(callEntryTitle(_e(number: '030 555555'), idx), '030 555555');
      expect(callEntryTitle(_e(number: ''), idx), 'Unbekannt');
    });

    test('sehr kurze Nummern (Notruf, Kurzwahl) werden nicht zugeordnet', () {
      final idx = buildNameIndex([(name: 'Kurz', numbers: ['112'])]);
      expect(idx, isEmpty);
    });
  });

  group('Beschriftung', () {
    final now = DateTime(2026, 12, 17, 18, 0);

    test('heute, gestern, früher', () {
      expect(callTimeLabel(DateTime(2026, 12, 17, 9, 7), now), '09:07');
      expect(callTimeLabel(DateTime(2026, 12, 16, 23, 59), now), 'Gestern 23:59');
      expect(callTimeLabel(DateTime(2026, 12, 3, 8, 0), now), '03.12. 08:00');
    });

    test('Dauer', () {
      expect(callDurationLabel(0), '–');
      expect(callDurationLabel(45), '45 s');
      expect(callDurationLabel(125), '2:05 Min');
      expect(callDurationLabel(3725), '1:02:05 Std');
    });
  });

  group('Anrufeintrag', () {
    test('aus Android-Daten mit SIM', () {
      final e = CallEntry.fromMap({'number': '0123', 'name': null, 'type': 3, 'date': 1000, 'duration': 0, 'sim': ' SIM 2 '});
      expect(e.missed, isTrue);
      expect(e.sim, 'SIM 2');
    });

    test('ohne SIM-Angabe', () {
      final e = CallEntry.fromMap({'number': '0123', 'type': 2, 'date': 1000, 'duration': 5, 'sim': ''});
      expect(e.sim, isNull);
      expect(e.outgoing, isTrue);
    });

    test('gesperrte Anrufe stehen auch unter „Verpasst“', () {
      expect(filterCalls([_e(type: 1), _e(type: 6)], missedOnly: true).single.blocked, isTrue);
    });

    test('Nummer unterdrücken: Vorsatz nur bei normalen Rufnummern', () {
      expect(Phone.dialString('0123456789', hide: true), '#31#0123456789');
      expect(Phone.dialString('0123456789', hide: false), '0123456789');
      expect(Phone.dialString('1234', hide: true), '1234');
      expect(Phone.dialString('*100#', hide: true), '*100#');
    });

    test('verpasst und abgelehnt zählen bei „Verpasst“', () {
      final all = [_e(type: 1), _e(type: 3), _e(type: 5), _e(type: 2)];
      expect(filterCalls(all, missedOnly: true).length, 2);
      expect(filterCalls(all, missedOnly: false).length, 4);
    });
  });

  group('SIM-Karten', () {
    test('aus Android-Daten', () {
      final s = PhoneSim.fromMap({'id': 'abc', 'label': ' Karte 1 '});
      expect(s?.id, 'abc');
      expect(s?.label, 'Karte 1');
    });

    test('ohne Namen heißt sie „SIM“, ohne Kennung gibt es keine', () {
      expect(PhoneSim.fromMap({'id': 'x'})?.label, 'SIM');
      expect(PhoneSim.fromMap({'label': 'ohne'}), isNull);
      expect(PhoneSim.fromMap('kaputt'), isNull);
    });

    test('ohne Android: keine SIM-Liste, keine Mailbox', () async {
      expect(await Phone.sims(), isEmpty);
      expect(await Phone.voicemail(), isFalse);
    });
  });
}
