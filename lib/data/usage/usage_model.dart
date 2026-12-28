/// Verbrauch: Zähler, Ablesungen und Zählerwechsel. Ohne Flutter- und Netzabhängigkeit.
library;

enum UsageGroup {
  gas('Gas'),
  power('Strom'),
  water('Wasser');

  const UsageGroup(this.label);
  final String label;
}

enum UsageMeter {
  gas('Gas', 'Gas', 'm³', UsageGroup.gas, 0.2),
  draw('Abnahme', 'Strom Abnahme', 'kWh', UsageGroup.power, 0.5),
  feed('Einlieferung', 'Strom Einlieferung', 'kWh', UsageGroup.power, 0),
  water('Wasser', 'Wasser', 'm³', UsageGroup.water, 0.03);

  const UsageMeter(this.short, this.label, this.unit, this.group, this.trivial);
  final String short, label, unit;
  final UsageGroup group;

  /// Voreingestellte Bagatellgrenze je Tag.
  final double trivial;

  static UsageMeter? byName(Object? name) {
    for (final m in values) {
      if (m.name == name) return m;
    }
    return null;
  }
}

/// Kalendertag ohne Uhrzeit und Zeitzone.
DateTime usageDay(int year, int month, int day) => DateTime.utc(year, month, day);

DateTime dayOf(DateTime d) => DateTime.utc(d.year, d.month, d.day);

int lastDayOfMonth(int year, int month) => DateTime.utc(year, month + 1, 0).day;

/// Derselbe Tag ein Jahr früher (29.2. wird 28.2.).
DateTime yearBefore(DateTime d) {
  final last = lastDayOfMonth(d.year - 1, d.month);
  return usageDay(d.year - 1, d.month, d.day > last ? last : d.day);
}

String dayKey(DateTime d) => '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

DateTime? parseDayKey(Object? text) {
  if (text is! String) return null;
  final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(text);
  return m == null ? null : usageDay(int.parse(m[1]!), int.parse(m[2]!), int.parse(m[3]!));
}

/// Tage seit 1970 samt Tagesanteil; ohne Uhrzeit zählt 12:00.
double usageTime(DateTime day, [int? minute]) =>
    dayOf(day).millisecondsSinceEpoch / 86400000 + (minute ?? 720) / 1440;

class Reading {
  Reading({
    required this.id,
    required this.meter,
    required DateTime day,
    required this.value,
    this.minute,
    this.note = '',
    this.number = '',
    this.photos = const [],
    this.over = false,
    this.imported,
  }) : day = dayOf(day);

  final String id;
  final UsageMeter meter;
  final DateTime day;

  /// Minute des Tages; `null` = keine Uhrzeit erfasst.
  final int? minute;
  final double value;
  final String note;

  /// Zählernummer: Ändert sie sich, wurde der Zähler gewechselt.
  final String number;

  /// Dateinamen der Zählerfotos.
  final List<String> photos;

  /// Der Zähler ist vor dieser Ablesung übergelaufen.
  final bool over;

  /// Kennung des Imports, aus dem die Ablesung stammt.
  final String? imported;

  double get time => usageTime(day, minute);

  Reading copyWith({DateTime? day, int? Function()? minute, double? value, String? note, String? number, List<String>? photos, bool? over}) => Reading(
    id: id,
    meter: meter,
    day: day ?? this.day,
    minute: minute == null ? this.minute : minute(),
    value: value ?? this.value,
    note: note ?? this.note,
    number: number ?? this.number,
    photos: photos ?? this.photos,
    over: over ?? this.over,
    imported: imported,
  );

  Map<String, Object?> toJson() => {
    'm': meter.name,
    'd': dayKey(day),
    't': ?minute,
    'v': value,
    if (note.isNotEmpty) 'n': note,
    if (number.isNotEmpty) 'z': number,
    if (photos.isNotEmpty) 'p': photos,
    if (over) 'o': true,
    'i': ?imported,
  };

  static Reading? fromJson(String id, Object? j) {
    if (j is! Map) return null;
    final meter = UsageMeter.byName(j['m']);
    final day = parseDayKey(j['d']);
    final v = j['v'];
    if (meter == null || day == null || v is! num) return null;
    final t = j['t'];
    return Reading(
      id: id,
      meter: meter,
      day: day,
      value: v.toDouble(),
      minute: t is num ? t.toInt() : null,
      note: j['n'] is String ? j['n'] as String : '',
      number: j['z'] is String ? j['z'] as String : '',
      photos: j['p'] is List ? [for (final p in j['p'] as List) '$p'] : const [],
      over: j['o'] == true,
      imported: j['i'] is String ? j['i'] as String : null,
    );
  }
}

/// Angaben zu einem Zählerwechsel; alles darf fehlen („Weiß ich nicht“).
class MeterSwap {
  const MeterSwap({this.day, this.end, this.start});

  final DateTime? day;

  /// Endstand des alten, Anfangsstand des neuen Zählers.
  final double? end, start;

  bool get complete => day != null && end != null && start != null;

  Map<String, Object?> toJson() => {if (day != null) 'd': dayKey(day!), 'e': ?end, 's': ?start};

  static MeterSwap fromJson(Object? j) => j is Map
      ? MeterSwap(day: parseDayKey(j['d']), end: (j['e'] as num?)?.toDouble(), start: (j['s'] as num?)?.toDouble())
      : const MeterSwap();
}

class MeterSettings {
  const MeterSettings({this.digits = 0, this.yellow = 5, this.red = 15, this.trivial});

  /// Vorkommastellen (für den Überlauf); 0 = nicht angegeben.
  final int digits;

  /// Ampelgrenzen in Prozent.
  final double yellow, red;
  final double? trivial;

  double trivialOf(UsageMeter m) => trivial ?? m.trivial;

  Map<String, Object?> toJson() => {'s': digits, 'y': yellow, 'r': red, 'b': ?trivial};

  static MeterSettings fromJson(Object? j) => j is Map
      ? MeterSettings(
          digits: (j['s'] as num?)?.toInt() ?? 0,
          yellow: (j['y'] as num?)?.toDouble() ?? 5,
          red: (j['r'] as num?)?.toDouble() ?? 15,
          trivial: (j['b'] as num?)?.toDouble(),
        )
      : const MeterSettings();
}

/// Eine Zahl wie „1.234,56“ oder „1234.56“; `null`, wenn es keine ist.
double? parseReadingValue(String text) {
  var t = text.trim().replaceAll(' ', '');
  if (t.isEmpty) return null;
  if (t.contains(',')) t = t.replaceAll('.', '').replaceAll(',', '.');
  final v = double.tryParse(t);
  return v == null || v < 0 || !v.isFinite ? null : v;
}

/// Deutsche Schreibweise mit Tausenderpunkt; [digits] Nachkommastellen, ohne Angabe wie erfasst.
String usageNumber(double v, {int? digits}) {
  var s = digits == null ? v.abs().toStringAsFixed(4).replaceFirst(RegExp(r'\.?0+$'), '') : v.abs().toStringAsFixed(digits);
  final dot = s.indexOf('.');
  var head = dot < 0 ? s : s.substring(0, dot);
  final tail = dot < 0 ? '' : ',${s.substring(dot + 1)}';
  for (var i = head.length - 3; i > 0; i -= 3) {
    head = '${head.substring(0, i)}.${head.substring(i)}';
  }
  s = '$head$tail';
  return v < 0 && RegExp(r'[1-9]').hasMatch(s) ? '−$s' : s;
}

String usageDate(DateTime d) => '${d.day.toString().padLeft(2, '0')}.${d.month.toString().padLeft(2, '0')}.${d.year}';
