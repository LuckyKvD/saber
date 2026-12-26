import 'package:saber/data/move/health_findings.dart';
import 'package:saber/data/move/move_state.dart';

/// Eine Rubrik der Gesundheitsakte mit ihren Feldern (Kennung → Beschriftung).
enum RecordKind {
  diagnosis('diagnoses', 'Diagnosen', 'Diagnose', {'name': 'Diagnose', 'icd': 'ICD-10', 'since': 'Seit', 'status': 'Stand'}),
  operation('ops', 'Operationen', 'Operation', {'date': 'Datum', 'name': 'Eingriff', 'place': 'Einrichtung', 'course': 'Verlauf'}),
  vaccine('vaccines', 'Impfungen', 'Impfung', {'name': 'Impfung gegen', 'date': 'Zuletzt (MM/JJJJ)', 'next': 'Nächste (MM/JJJJ)'}),
  checkup('checkups', 'Vorsorgetermine', 'Vorsorge', {'name': 'Untersuchung', 'last': 'Zuletzt (MM/JJJJ)', 'months': 'Abstand in Monaten', 'next': 'Termin (falls vereinbart)'});

  const RecordKind(this.id, this.label, this.single, this.fields);
  final String id, label, single;
  final Map<String, String> fields;

  String get key => 'health/record/$id';
}

typedef HealthRecord = Map<String, String>;

/// Ein Vorschlag aus einem Befund, der erst nach Bestätigung in die Akte kommt.
class RecordSuggestion {
  const RecordSuggestion(this.kind, this.record, this.from);

  /// `null` = Allergie (gehört zu den Notfalldaten).
  final RecordKind? kind;
  final HealthRecord record;
  final String from;

  String get id => '${kind?.id ?? 'allergy'}|${(record['name'] ?? '').toLowerCase()}|${record['date'] ?? ''}';

  String get text => [kind?.single ?? 'Allergie', for (final f in (kind?.fields.keys ?? const ['name'])) if ((record[f] ?? '').isNotEmpty) record[f]!].join(' · ');
}

abstract class HealthRecords {
  static const emergencyKey = 'health/emergency';
  static const dismissedKey = 'health/dismissed';

  /// Notfalldaten. Name, Kontakt und Praxis gehen nie an die KI.
  static const emergencyFields = {
    'name': 'Dein Name (für den Bericht)',
    'allergies': 'Allergien und Unverträglichkeiten',
    'blood': 'Blutgruppe',
    'implants': 'Implantate, Schrittmacher',
    'anticoag': 'Gerinnungshemmer',
    'contact': 'Notfallkontakt',
    'doctor': 'Hausarztpraxis',
    'directives': 'Patientenverfügung, Vorsorgevollmacht',
  };

  static HealthRecord _strings(Object? v) => v is Map ? {for (final e in v.entries) if ('${e.value ?? ''}'.trim().isNotEmpty) '${e.key}': '${e.value}'.trim()} : {};

  static HealthRecord emergency(MoveState s) => _strings(s.value(emergencyKey));

  static List<HealthRecord> of(MoveState s, RecordKind k) {
    final v = s.value(k.key);
    return v is List ? [for (final e in v) if (_strings(e) case final r when r.isNotEmpty) r] : [];
  }

  /// „14.08.2024“, „08/2024“, „2024-08-14“ oder „2024“; sonst `null`.
  static DateTime? parseDate(String? text) {
    final t = (text ?? '').trim();
    int i(String s) => int.parse(s);
    if (RegExp(r'^(\d{1,2})\.(\d{1,2})\.(\d{4})$').firstMatch(t) case final m?) return DateTime(i(m[3]!), i(m[2]!), i(m[1]!));
    if (RegExp(r'^(\d{1,2})[/.](\d{4})$').firstMatch(t) case final m?) return DateTime(i(m[2]!), i(m[1]!));
    if (RegExp(r'^(\d{4})-(\d{1,2})$').firstMatch(t) case final m?) return DateTime(i(m[1]!), i(m[2]!));
    if (RegExp(r'^\d{4}$').hasMatch(t)) return DateTime(i(t));
    return DateTime.tryParse(t);
  }

  static String month(DateTime d) => '${'${d.month}'.padLeft(2, '0')}/${d.year}';

  /// Wann eine Vorsorge oder Impfung wieder ansteht.
  static DateTime? due(HealthRecord r) {
    if (parseDate(r['next']) case final d?) return d;
    final last = parseDate(r['last']), months = int.tryParse(r['months'] ?? '');
    return last == null || months == null || months <= 0 ? null : DateTime(last.year, last.month + months);
  }

  static String status(DateTime? due, DateTime now) => due == null
      ? 'offen'
      : due.isBefore(DateTime(now.year, now.month))
      ? 'überfällig'
      : due.isBefore(DateTime(now.year, now.month + 3))
      ? 'bald fällig'
      : 'aktuell';

  /// Was aus den Arztberichten noch nicht in der Akte steht und nicht abgelehnt wurde.
  static List<RecordSuggestion> suggestions(MoveState s, List<Finding> findings) {
    final skip = {for (final e in (s.value(dismissedKey) as List? ?? const [])) '$e'};
    for (final k in RecordKind.values) {
      for (final r in of(s, k)) {
        skip.add(RecordSuggestion(k, r, '').id);
      }
    }
    final allergies = (emergency(s)['allergies'] ?? '').toLowerCase();
    final out = <RecordSuggestion>[];
    for (final f in findings) {
      final data = f.data;
      if (data == null) continue;
      for (final (key, kind) in const [('diagnoses', RecordKind.diagnosis), ('operations', RecordKind.operation), ('vaccinations', RecordKind.vaccine), ('checkups', RecordKind.checkup), ('allergies', null)]) {
        final list = data[key];
        if (list is! List) continue;
        for (final e in list) {
          final r = _strings(e is String ? {'name': e} : e);
          if ((r['name'] ?? '').isEmpty) continue;
          final x = RecordSuggestion(kind, r, f.title);
          if (kind == null && allergies.contains(r['name']!.toLowerCase())) continue;
          if (skip.add(x.id)) out.add(x);
        }
      }
    }
    return out;
  }

  /// Die Werte, die nach [accepted] zu schreiben sind (Schlüssel → Wert).
  static Map<String, Object?> accept(MoveState s, List<RecordSuggestion> accepted, List<RecordSuggestion> rejected) {
    final out = <String, Object?>{};
    for (final k in RecordKind.values) {
      final add = [for (final x in accepted) if (x.kind == k) x.record];
      if (add.isNotEmpty) out[k.key] = [...of(s, k), ...add];
    }
    final allergies = [for (final x in accepted) if (x.kind == null) x.record['name']!];
    if (allergies.isNotEmpty) {
      final e = emergency(s);
      out[emergencyKey] = {...e, 'allergies': [?e['allergies'], ...allergies].join(', ')};
    }
    if (rejected.isNotEmpty) out[dismissedKey] = [...(s.value(dismissedKey) as List? ?? const []), for (final x in rejected) x.id];
    return out;
  }

  /// Zeilen für die KI: medizinische Angaben ohne Namen, Kontakte und Praxis.
  static List<String> lines(MoveState s, DateTime now) {
    final e = emergency(s);
    return [
      for (final f in const ['allergies', 'implants', 'anticoag'])
        if (e[f] != null) '${emergencyFields[f]}: ${e[f]}',
      for (final k in RecordKind.values)
        if (of(s, k).isNotEmpty)
          '${k.label}: ${of(s, k).map((r) => [for (final f in k.fields.keys) if (r[f] != null) '${k.fields[f]!.split(' (').first} ${r[f]}', if (k == RecordKind.checkup) status(due(r), now)].join(', ')).join('; ')}',
    ];
  }
}
