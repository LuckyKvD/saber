import 'package:saber/data/move/health_findings.dart';
import 'package:saber/data/move/move_config.dart';

/// Ein Laborwert über alle Befunde, alt nach neu.
class LabSeries {
  LabSeries(this.name);
  String name;
  final points = <(DateTime, LabValue)>[];

  LabValue get last => points.last.$2;

  /// Pfeil zum vorherigen Messwert.
  String get arrow {
    if (points.length < 2) return '';
    final before = points[points.length - 2].$2.value;
    return last.value > before ? '↑' : (last.value < before ? '↓' : '→');
  }
}

String _key(String name) => name.toLowerCase().replaceAll(RegExp(r'[^a-z0-9äöüß%]'), '');

/// Alle Werte, auffällige zuerst, sonst nach Name.
List<LabSeries> labSeries(List<Finding> all) {
  final out = <String, LabSeries>{};
  final dated = [...all]..sort((a, b) => a.date.compareTo(b.date));
  for (final f in dated) {
    for (final v in f.values) {
      final s = out[_key(v.name)] ??= LabSeries(v.name);
      s.name = v.name;
      s.points.add((f.date, v));
    }
  }
  return out.values.toList()..sort((a, b) => a.last.outside == b.last.outside ? a.name.toLowerCase().compareTo(b.name.toLowerCase()) : (a.last.outside ? -1 : 1));
}

/// Die gesamte Werteliste als Text für die KI.
List<String> labTable(List<Finding> all) => [
  for (final s in labSeries(all))
    '${s.name}: ${s.points.map((p) => '${moveDateKey(p.$1)} ${p.$2.value}${p.$2.unit.isEmpty ? '' : ' ${p.$2.unit}'}').join(', ')}'
        '${s.last.low == null && s.last.high == null ? '' : ' (Bereich ${s.last.low ?? ''}–${s.last.high ?? ''})'}',
];
