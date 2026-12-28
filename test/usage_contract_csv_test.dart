import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/move/move_state.dart';
import 'package:saber/data/usage/usage_calc.dart';
import 'package:saber/data/usage/usage_contract_csv.dart';
import 'package:saber/data/usage/usage_data.dart';
import 'package:saber/data/usage/usage_model.dart';
import 'package:saber/data/usage/usage_tariff.dart';

const _head =
    'Satzart;Vertrag;Gruppe;Bezeichnung;Wert;Einheit;Steuer_Prozent;Mengenanteil_Prozent;Von;Bis;Status;Notiz';

const _lines = [
  'FORMAT;;;Version;1;Zahl;;;;;;',
  'VERTRAG;STROM-1;Strom;Tarif;Musterstrom;Text;;;01.01.2030;;laufend;',
  'VERTRAG;WASSER-1;Wasser;Tarif;Musterwerk;Text;;;01.01.2030;;laufend;',
  'FRIST;STROM-1;Strom;Mindestlaufzeit;12;Monate;;;01.01.2030;;;',
  'FRIST;STROM-1;Strom;Kündigungsfrist;6;Wochen;;;;;;',
  'PREIS;STROM-1;Strom;Arbeitspreis;30,00;ct/kWh;19;100;01.01.2030;;bestätigt;',
  'PREIS;STROM-1;Strom;Arbeitspreis;32,00;ct/kWh;16;100;01.07.2030;31.12.2030;bestätigt;',
  'PREIS;WASSER-1;Wasser;Schmutzwasser;3,00;EUR/m³;0;90;01.01.2030;31.12.2030;vorläufig;',
  'UMRECHNUNG;GAS-1;Gas;Brennwert;11,000;kWh/m³;;;01.01.2030;31.12.2030;bestätigt;',
  'UMRECHNUNG;GAS-1;Gas;Zustandszahl;0,950;;;;01.01.2030;31.12.2030;bestätigt;',
  'ABSCHLAG;STROM-1;Strom;Abschlag;100,00;EUR brutto;;;31.01.2030;31.01.2030;geplant;',
  'BONUS;STROM-1;Strom;Sofortbonus;50,00;EUR brutto;;;01.03.2030;01.03.2030;Auszahlung offen;',
  'WECHSEL;WASSER-1;Wasser;Endstand alter Zähler;500;m³;;;10.05.2030;10.05.2030;abgelesen;',
  'WECHSEL;WASSER-1;Wasser;Anfangsstand neuer Zähler;0;m³;;;10.05.2030;10.05.2030;abgelesen;',
  'ABLESUNG;STROM-1;Strom;Abnahme;1234;kWh;;;15.06.2030;15.06.2030;abgelesen;',
];

Uint8List _csv(List<String> lines) => Uint8List.fromList([
  0xEF,
  0xBB,
  0xBF,
  ...utf8.encode([_head, ...lines].join('\r\n')),
]);

void main() {
  var id = 0;
  ContractPlan plan(MoveState state, [List<String> lines = _lines]) =>
      ContractPlan.of(_csv(lines), state, newId: () => 'n${++id}', importId: 'i');

  var now = 0;
  void save(MoveState state, Map<String, Object?> values) {
    for (final e in values.entries) {
      state.set(e.key, e.value, now: ++now, device: 'a');
    }
  }

  test('Einlesen, zweimal ohne Doppelte, Abweichung und Zurücknehmen', () {
    final state = MoveState();
    expect(isContractCsv(_csv(_lines)), isTrue);
    final first = plan(state);
    expect(first.problems, isEmpty);
    expect(first.conflicts, isEmpty);
    save(state, first.finish());

    final power = state.tariffs.firstWhere((t) => t.group == UsageGroup.power);
    expect(power.provider, 'Musterstrom');
    expect(power.gross, isFalse);
    expect(power.contract.minMonths, 12);
    expect(power.contract.notice, 6);
    expect(power.contract.noticeUnit, 'w');
    expect(power.components.single.values.length, 2);
    expect(power.payments.single.amount, 100);
    expect(power.boni.single.name, 'Sofortbonus');
    expect(power.boni.single.received, isFalse);
    expect(state.gasFactors.single.state, 0.95);
    expect(state.readings.single.value, 1234);

    final again = plan(state);
    expect(again.addedTotal, 0);
    expect(again.conflicts, isEmpty);
    expect(again.finish(), isEmpty);

    // Von Hand geändert: wird gemeldet, nicht überschrieben.
    save(state, {
      't/${power.id}': {...power.toJson(), 'p': 'Anderer Name'},
    });
    final changed = plan(state);
    expect(changed.conflicts.single.contract, 'STROM-1');
    expect(changed.finish(), isEmpty);

    final (undo, kept) = ContractPlan.undo(state);
    expect(kept, 1);
    save(state, undo);
    expect(state.readings, isEmpty);
    expect(state.tariffs.single.provider, 'Anderer Name');
  });

  test('Fehlerhafte Zeile und unbekannte Version', () {
    final p = plan(MoveState(), [
      ..._lines,
      'PREIS;STROM-1;Strom;Arbeitspreis;viel;ct/kWh;;;01.01.2031;;;',
      'UNSINN;;;;;;;;;;;',
    ]);
    expect(p.problems, hasLength(2));
    expect(p.problems.first, contains('Zeile 17'));
    expect(
      () => plan(MoveState(), ['FORMAT;;;Version;2;Zahl;;;;;;']),
      throwsFormatException,
    );
  });

  test('Steuersatzwechsel, Preislücke und Mengenanteil', () {
    final state = MoveState();
    save(state, plan(state).finish());
    final power = state.tariffs.firstWhere((t) => t.group == UsageGroup.power);
    final series = Series(UsageMeter.draw, [
      Reading(id: 'a', meter: UsageMeter.draw, day: usageDay(2029, 12, 31), value: 0),
      Reading(id: 'b', meter: UsageMeter.draw, day: usageDay(2030, 12, 31), value: 365),
    ]);
    // Ein kWh je Tag: 181 Tage zu 30 ct mit 19 %, 184 Tage zu 32 ct mit 16 %.
    final cost = tariffCost(power, series, usageTime(usageDay(2029, 12, 31)), usageTime(usageDay(2030, 12, 31)))!;
    expect(cost.net, closeTo(181 * 0.30 + 184 * 0.32, 0.02));
    expect(cost.gross, closeTo(181 * 0.30 * 1.19 + 184 * 0.32 * 1.16, 0.02));

    expect(priceMissingFrom(power, usageDay(2031, 3, 1)), usageDay(2031, 1, 1));
    final later = Series(UsageMeter.draw, [
      Reading(id: 'a', meter: UsageMeter.draw, day: usageDay(2030, 12, 31), value: 0),
      Reading(id: 'b', meter: UsageMeter.draw, day: usageDay(2031, 1, 31), value: 31),
    ]);
    final from = usageTime(usageDay(2030, 12, 31)), to = usageTime(usageDay(2031, 1, 31));
    expect(tariffCost(power, later, from, to), isNull);
    final carried = tariffCost(Tariff.fromJson(power.id, {...power.toJson(), 'co': true})!, later, from, to)!;
    expect(carried.preliminary, isTrue);
    expect(carried.net, closeTo(31 * 0.32, 0.01));

    final water = state.tariffs.firstWhere((t) => t.group == UsageGroup.water);
    final used = Series(UsageMeter.water, [
      Reading(id: 'a', meter: UsageMeter.water, day: usageDay(2029, 12, 31), value: 0),
      Reading(id: 'b', meter: UsageMeter.water, day: usageDay(2030, 12, 31), value: 100),
    ]);
    expect(
      tariffCost(water, used, usageTime(usageDay(2029, 12, 31)), usageTime(usageDay(2030, 12, 31)))!.net,
      closeTo(270, 0.02),
    );
  });

  test('Wechsel wartet auf die Ablesungen', () {
    final state = MoveState();
    save(state, plan(state).finish());
    save(state, {
      for (final (i, day, value) in [(1, usageDay(2030, 5, 1), 480.0), (2, usageDay(2030, 5, 20), 20.0)])
        'r/w$i': Reading(id: 'w$i', meter: UsageMeter.water, day: day, value: value).toJson(),
    });
    final series = state.series(UsageMeter.water);
    // 20 bis zum Endstand, 20 seit dem Anfangsstand.
    expect(series.between(usageTime(usageDay(2030, 5, 1)), usageTime(usageDay(2030, 5, 20))), closeTo(40, 1e-6));
  });
}
