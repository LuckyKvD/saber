import 'package:saber/data/move/move_state.dart';

const medTimes = ['morgens', 'mittags', 'abends', 'nachts'];
const medDays = ['Mo', 'Di', 'Mi', 'Do', 'Fr', 'Sa', 'So'];

/// Ein eingetragenes Medikament mit Einnahmetagen (1 = Montag) und Tageszeiten.
class Medication {
  const Medication({required this.name, this.dose = '', this.days = const {1, 2, 3, 4, 5, 6, 7}, this.times = const {'morgens'}, this.reason = ''});
  final String name, dose;

  /// Wogegen oder wofür.
  final String reason;
  final Set<int> days;
  final Set<String> times;

  static const units = ['mg', 'µg', 'g', 'ml', 'IE', 'Tabletten', 'Tropfen', 'Hübe'];

  /// Teilt „5 mg“ in Menge und Einheit; unbekannte Schreibweisen bleiben ganz in der Menge.
  static (String, String) splitDose(String dose) {
    final d = dose.trim();
    for (final u in units) {
      if (d == u) return ('', u);
      if (d.endsWith(' $u')) return (d.substring(0, d.length - u.length - 1).trim(), u);
    }
    return (d, '');
  }

  static const max = 10;
  static const key = 'health/meds';

  String get label => dose.isEmpty ? name : '$name $dose';
  String get dayText => days.length == 7 ? 'täglich' : [for (var d = 1; d <= 7; d++) if (days.contains(d)) medDays[d - 1]].join(', ');
  String get timeText => [for (final t in medTimes) if (times.contains(t)) t].join(', ');

  Map<String, Object?> toJson() => {'name': name, 'dose': dose, if (reason.isNotEmpty) 'reason': reason, 'days': days.toList()..sort(), 'times': [for (final t in medTimes) if (times.contains(t)) t]};

  static List<Medication> of(MoveState state) {
    final v = state.value(key);
    if (v is! List) return const [];
    return [
      for (final m in v)
        if (m is Map && '${m['name'] ?? ''}'.trim().isNotEmpty)
          Medication(
            name: '${m['name']}'.trim(),
            dose: '${m['dose'] ?? ''}',
            reason: '${m['reason'] ?? ''}',
            days: {for (final d in m['days'] as List? ?? const []) if (d is num) d.toInt()},
            times: {for (final t in m['times'] as List? ?? const []) '$t'},
          ),
    ];
  }

  /// Was am Wochentag [weekday] zu nehmen ist, je Tageszeit.
  static Map<String, List<Medication>> plan(List<Medication> all, int weekday) => {
    for (final t in medTimes)
      if (all.any((m) => m.days.contains(weekday) && m.times.contains(t))) t: [for (final m in all) if (m.days.contains(weekday) && m.times.contains(t)) m],
  };

  /// Zeilen für die KI.
  static List<String> lines(List<Medication> all) => [
    if (all.isNotEmpty) 'Eingenommene Medikamente (laut eigener Angabe): ${all.map((m) => '${m.label}, ${m.dayText}, ${m.timeText}').join('; ')}',
  ];
}
