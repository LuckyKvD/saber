import 'package:saber/data/move/move_state.dart';

/// Angaben zur Person, die Werte erst einordenbar machen. An die KI geht nur das Alter, nie das Geburtsdatum.
class HealthPerson {
  const HealthPerson({this.birth, this.height, this.sex = '', this.history = ''});
  final DateTime? birth;

  /// Körpergröße in cm.
  final int? height;

  /// '', 'männlich' oder 'weiblich'.
  final String sex;

  /// Eigene Gesundheitsgeschichte als freier Text.
  final String history;

  static const key = 'health/person';

  bool get complete => birth != null && height != null;

  int? age(DateTime now) {
    final b = birth;
    if (b == null) return null;
    final before = now.month < b.month || (now.month == b.month && now.day < b.day);
    return now.year - b.year - (before ? 1 : 0);
  }

  double? bmi(double? weight) => height == null || weight == null ? null : weight / (height! * height! / 10000);

  /// Liest „TT.MM.JJJJ“; `null`, wenn es kein sinnvolles Geburtsdatum ist.
  static DateTime? parseBirth(String text, DateTime now) {
    final m = RegExp(r'^\s*(\d{1,2})\.(\d{1,2})\.(\d{4})\s*$').firstMatch(text);
    if (m == null) return null;
    final d = int.parse(m.group(1)!), mo = int.parse(m.group(2)!), y = int.parse(m.group(3)!);
    final date = DateTime(y, mo, d);
    return date.day == d && date.month == mo && y >= 1900 && date.isBefore(now) ? date : null;
  }

  Map<String, Object?> toJson() => {'birth': birth?.toIso8601String().substring(0, 10), 'height': height, 'sex': sex, 'history': history};

  static HealthPerson of(MoveState state) {
    final v = state.value(key);
    if (v is! Map) return const HealthPerson();
    final h = v['height'];
    return HealthPerson(birth: DateTime.tryParse('${v['birth']}'), height: h is num ? h.toInt() : null, sex: '${v['sex'] ?? ''}', history: '${v['history'] ?? ''}');
  }

  List<String> lines(DateTime now, double? weight) {
    final b = bmi(weight);
    final parts = [
      if (age(now) != null) 'Alter ${age(now)} Jahre',
      if (height != null) 'Größe $height cm',
      if (sex.isNotEmpty) 'Geschlecht $sex',
      if (b != null) 'BMI ${b.toStringAsFixed(1).replaceAll('.', ',')}',
    ];
    return [
      if (parts.isNotEmpty) 'Zur Person: ${parts.join(', ')}',
      if (history.trim().isNotEmpty) 'Gesundheitsgeschichte (eigene Angabe): ${history.trim()}',
    ];
  }
}
