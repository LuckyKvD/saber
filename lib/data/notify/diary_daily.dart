import 'dart:math';

import 'package:saber/data/diary.dart';
import 'package:saber/data/notify/reminder_planner.dart';

/// Einmal am Tag eine Meldung mit einem zufälligen früheren Tagebuch-Tag.
/// In der Meldung steht nur das Datum, nie Text aus dem Eintrag.
abstract class DiaryDaily {
  /// So viele Tage im Voraus; Feder plant bei jedem Start und im Hintergrund nach.
  static const days = 14;

  /// Einträge, die jünger sind, kennt man noch.
  static const minAge = Duration(days: 14);

  static const _months = ['Januar', 'Februar', 'März', 'April', 'Mai', 'Juni', 'Juli', 'August', 'September', 'Oktober', 'November', 'Dezember'];

  static String dayLabel(DateTime d) => '${d.day}. ${_months[d.month - 1]} ${d.year}';

  /// Reine Planung. Die Wahl hängt am Meldetag, beim Neuplanen bleibt sie also gleich.
  static List<PlannedNotice> plan({required List<String> entries, required DateTime now, required int minute}) {
    final dated = <(String, DateTime)>[
      for (final e in entries) if (Diary.dayFromName(Diary.baseName(e)) case final day?) (e, day),
    ];
    final out = <PlannedNotice>[];
    for (var i = 0; i < days; i++) {
      final when = DateTime(now.year, now.month, now.day + i, minute ~/ 60, minute % 60);
      if (!when.isAfter(now)) continue;
      final pool = [for (final e in dated) if (e.$2.isBefore(when.subtract(minAge))) e];
      if (pool.isEmpty) continue;
      final seed = when.year * 10000 + when.month * 100 + when.day;
      final pick = pool[Random(seed).nextInt(pool.length)];
      final key = 'd:$seed';
      out.add(
        PlannedNotice(
          key: key,
          id: ReminderPlanner.idFor(key),
          when: when,
          title: 'Ein Tag aus deinem Tagebuch',
          body: '${dayLabel(pick.$2)}. Antippen zum Lesen.',
          isTask: false,
          extra: {'k': 'd', 'path': pick.$1},
        ),
      );
    }
    return out;
  }
}
