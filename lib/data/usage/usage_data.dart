/// Lesen und Schreiben der Verbrauchseinträge im abgeglichenen Stand (eigener Speicher, nicht die Gesundheit).
library;

import 'package:saber/data/move/move_repo.dart';
import 'package:saber/data/move/move_state.dart';
import 'package:saber/data/usage/usage_calc.dart';
import 'package:saber/data/usage/usage_model.dart';

extension UsageData on MoveState {
  List<Reading> get readings => [
    for (final e in withPrefix('r/').entries)
      if (Reading.fromJson(e.key, e.value) case final r?) r,
  ];

  MeterSettings meterSettings(UsageMeter m) => MeterSettings.fromJson(value('set/${m.name}'));

  Map<String, MeterSwap> swaps(UsageMeter m) {
    final out = {
      for (final e in withPrefix('swap/${m.name}/').entries) e.key: MeterSwap.fromJson(e.value),
    };
    // Importierte Wechsel warten, bis passende Ablesungen da sind.
    final waiting = withPrefix('pswap/${m.name}/');
    if (waiting.isEmpty) return out;
    final list = Series(m, readings).readings;
    final numbers = effectiveNumbers(list);
    for (final entry in waiting.values) {
      final swap = MeterSwap.fromJson(entry);
      final day = swap.day;
      if (day == null) continue;
      var matched = false;
      for (var i = 1; i < list.length; i++) {
        if (numbers[i - 1] == numbers[i]) continue;
        if (list[i - 1].day.isAfter(day) || list[i].day.isBefore(day)) continue;
        out.putIfAbsent(numbers[i], () => swap);
        matched = true;
        break;
      }
      if (!matched) out['@${dayKey(day)}'] = swap;
    }
    return out;
  }

  Series series(UsageMeter m, [List<Reading>? all]) => Series(m, all ?? readings, swaps: swaps(m), settings: meterSettings(m));

  /// Zähler, die im Monat (`2030-01`) ausdrücklich übersprungen wurden.
  Set<UsageMeter> skipped(String month) => {
    for (final name in withPrefix('skip/$month/').keys)
      if (UsageMeter.byName(name) case final m?) m,
  };
}

extension UsageWrite on MoveRepo {
  Future<bool> saveReadings(Iterable<Reading> list) => setAll({for (final r in list) 'r/${r.id}': r.toJson()});

  Future<bool> saveSwap(UsageMeter m, String number, MeterSwap swap) => set('swap/${m.name}/$number', swap.toJson());

  Future<bool> saveMeterSettings(UsageMeter m, MeterSettings s) => set('set/${m.name}', s.toJson());
}
