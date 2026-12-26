import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:saber/data/ai/ai_client.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/move/move_config.dart';
import 'package:saber/data/move/move_repo.dart';

enum FindingKind {
  labor('Blutwerte'),
  ekg('EKG');

  const FindingKind(this.label);
  final String label;
}

/// Ein Messwert aus einem Laborblatt.
class LabValue {
  const LabValue(this.name, this.value, {this.unit = '', this.low, this.high});
  final String name, unit;
  final double value;
  final double? low, high;

  bool get outside => (low != null && value < low!) || (high != null && value > high!);

  String get text {
    String n(double v) => (v == v.roundToDouble() ? '${v.round()}' : '$v').replaceAll('.', ',');
    final range = low == null && high == null ? '' : ' (${low == null ? '' : n(low!)}–${high == null ? '' : n(high!)})';
    return '$name ${n(value)}${unit.isEmpty ? '' : ' $unit'}$range';
  }

  Map<String, Object?> toJson() => {'name': name, 'value': value, 'unit': unit, 'low': low, 'high': high};

  static LabValue? fromJson(Object? j) {
    if (j is! Map) return null;
    double? n(Object? v) => v is num ? v.toDouble() : double.tryParse('${v ?? ''}'.replaceAll(',', '.'));
    final name = '${j['name'] ?? ''}'.trim();
    final value = n(j['value']);
    if (name.isEmpty || value == null) return null;
    return LabValue(name, value, unit: '${j['unit'] ?? ''}', low: n(j['low']), high: n(j['high']));
  }
}

/// Ein eingelegter Befund: die PDF und, nach der Beurteilung, Text und Werte.
class Finding {
  const Finding({required this.id, required this.kind, required this.date, this.text = '', this.values = const []});
  final String id, text;
  final FindingKind kind;

  /// Datum der Untersuchung.
  final DateTime date;
  final List<LabValue> values;

  String get title => '${kind.label} vom ${date.day}.${date.month}.${date.year}';

  Map<String, Object?> toJson() => {'kind': kind.name, 'date': moveDateKey(date), 'text': text, 'values': [for (final v in values) v.toJson()]};

  static Finding? fromJson(String id, Object? j) {
    if (j is! Map) return null;
    final kind = FindingKind.values.where((k) => k.name == j['kind']).firstOrNull;
    final date = DateTime.tryParse('${j['date']}');
    if (kind == null || date == null) return null;
    final values = j['values'];
    return Finding(
      id: id,
      kind: kind,
      date: date,
      text: '${j['text'] ?? ''}',
      values: [if (values is List) for (final v in values) ?LabValue.fromJson(v)],
    );
  }
}

/// Dateien der Befunde; in Tests ein Speicher.
abstract class FindingFiles {
  Future<List<String>> names();
  Future<Uint8List?> read(String name);
  Future<void> write(String name, List<int> bytes);
  Future<void> delete(String name);
}

/// Im Notizordner: läuft durch den verschlüsselten Feder-Abgleich und liegt in der Gesamtsicherung.
class FileFindingFiles implements FindingFiles {
  static const folder = '/_Gesundheit';

  @override
  Future<List<String>> names() async {
    final dir = Directory('${FileManager.documentsDirectory}$folder');
    if (!dir.existsSync()) return [];
    return [for (final f in dir.listSync().whereType<File>()) f.path.split(Platform.pathSeparator).last];
  }

  @override
  Future<Uint8List?> read(String name) => FileManager.readFile('$folder/$name');

  @override
  Future<void> write(String name, List<int> bytes) => FileManager.writeFile('$folder/$name', bytes, awaitWrite: true);

  @override
  Future<void> delete(String name) => FileManager.deleteFile('$folder/$name');
}

typedef FindingAsk = Future<String> Function(String system, String user, List<AiFile> files);

/// Befunde anlegen, beurteilen lassen und löschen.
abstract class HealthFindings {
  static const maxBytes = 10 * 1024 * 1024;
  static const note = 'KI-Beurteilung mit begrenzter Genauigkeit, sie ersetzt keine ärztliche Untersuchung.';

  /// In Tests ersetzbar.
  static FindingFiles files = FileFindingFiles();
  static FindingAsk ask = (s, u, f) => AiClient.complete(system: s, user: u, files: f, maxTokens: 8000);

  static const _common =
      'Antworte auf Deutsch und sprich die Person mit „du“ an. Stelle keine Diagnose, ändere keine Medikamente und erfinde nichts. '
      'Ist etwas in der PDF nicht lesbar, sag es ausdrücklich. ';

  static const labSystem =
      '${_common}Du bekommst ein Laborblatt. Abschnitte: „Kurzfristig“ (was fällt auf, was tun), „Langfristig“ (Verlauf gegenüber früheren Werten, falls mitgegeben), '
      '„Zum Arzt“ (was und wie dringend). Höchstens 300 Wörter. Danach in einer eigenen Zeile genau „WERTE:“ und darunter nur ein JSON-Array der abgelesenen Messwerte mit '
      'den Feldern name, value (Zahl), unit, low, high (Referenzbereich, sonst null). Keine Namen, Geburtsdaten oder Anschriften wiederholen.';

  static const ekgSystem =
      '${_common}Du bekommst einen EKG-Ausdruck. Nenne zuerst, was das aufzeichnende Gerät selbst als Ergebnis angibt (oder dass es keines angibt). '
      'Danach deine eigene vorsichtige Einordnung, wie viele Kanäle vorhanden sind und was sich damit nicht beurteilen lässt, und wann ein Arzt nötig ist. '
      'Höchstens 250 Wörter. Keine Namen, Geburtsdaten oder Anschriften wiederholen.';

  /// Prüft die Datei vor dem Ablegen; `null` = in Ordnung.
  static String? check(List<int> bytes) {
    if (bytes.length < 5 || ascii.decode(bytes.sublist(0, 5), allowInvalid: true) != '%PDF-') return 'Das ist keine PDF.';
    if (bytes.length > maxBytes) return 'Die PDF ist größer als 10 MB.';
    return null;
  }

  static String _pdf(String id) => '$id.fbef';

  static Future<List<Finding>> list() async {
    final out = <Finding>[];
    for (final name in await files.names()) {
      if (!name.endsWith('.json')) continue;
      try {
        final bytes = await files.read(name);
        if (bytes == null) continue;
        final f = Finding.fromJson(name.substring(0, name.length - 5), jsonDecode(utf8.decode(bytes)));
        if (f != null) out.add(f);
      } on Object {
        // Eine nicht lesbare Datei (z. B. gesperrt) verdeckt die anderen nicht.
      }
    }
    return out..sort((a, b) => b.date.compareTo(a.date));
  }

  static Future<void> _save(Finding f) => files.write('${f.id}.json', utf8.encode(jsonEncode(f.toJson())));

  static Future<Finding> add(FindingKind kind, DateTime date, List<int> pdf) async {
    final f = Finding(id: MoveRepo.newId(), kind: kind, date: date);
    await files.write(_pdf(f.id), pdf);
    await _save(f);
    return f;
  }

  static Future<void> delete(String id) async {
    await files.delete('$id.json');
    await files.delete(_pdf(id));
  }

  /// Teilt die Antwort in Text und Werte. Ohne lesbare Werteliste bleibt alles Text.
  static ({String text, List<LabValue> values}) parse(String answer) {
    final at = answer.lastIndexOf('WERTE:');
    if (at < 0) return (text: answer.trim(), values: const []);
    final rest = answer.substring(at + 6);
    final from = rest.indexOf('['), to = rest.lastIndexOf(']');
    if (from >= 0 && to > from) {
      try {
        final list = jsonDecode(rest.substring(from, to + 1));
        if (list is List) return (text: answer.substring(0, at).trim(), values: [for (final v in list) ?LabValue.fromJson(v)]);
      } on FormatException {
        // unten
      }
    }
    return (text: answer.trim(), values: const []);
  }

  /// Was an die KI geht, außer der PDF selbst.
  static String request(Finding f, List<Finding> all) {
    final earlier = all.where((o) => o.kind == FindingKind.labor && o.id != f.id && o.date.isBefore(f.date) && o.values.isNotEmpty).take(3);
    return [
      '${f.kind.label}, Datum ${moveDateKey(f.date)}.',
      if (f.kind == FindingKind.labor)
        for (final o in earlier) 'Früher (${moveDateKey(o.date)}): ${o.values.map((v) => v.text).join('; ')}',
    ].join('\n');
  }

  static Future<Finding> assess(Finding f) async {
    final pdf = await files.read(_pdf(f.id));
    if (pdf == null) throw const AiException('Die PDF ist auf diesem Gerät noch nicht angekommen oder gesperrt.');
    final answer = await ask(
      f.kind == FindingKind.labor ? labSystem : ekgSystem,
      request(f, await list()),
      [AiFile(pdf)],
    );
    final p = parse(answer);
    final next = Finding(id: f.id, kind: f.kind, date: f.date, text: p.text, values: p.values);
    await _save(next);
    return next;
  }

  static Future<Uint8List?> pdf(String id) => files.read(_pdf(id));

  /// Kurzfassung für den Coach: letzte Laborwerte und ob EKGs vorliegen.
  static List<String> lines(List<Finding> all) {
    final lab = all.where((f) => f.kind == FindingKind.labor && f.values.isNotEmpty).firstOrNull;
    final ekg = all.where((f) => f.kind == FindingKind.ekg && f.text.isNotEmpty).firstOrNull;
    return [
      if (lab != null) 'Laborwerte vom ${moveDateKey(lab.date)}: ${lab.values.map((v) => v.text).join('; ')}',
      if (ekg != null) 'EKG vom ${moveDateKey(ekg.date)}, frühere Einordnung: ${ekg.text.length > 400 ? ekg.text.substring(0, 400) : ekg.text}',
    ];
  }

  /// Verlauf eines Laborwerts, alt nach neu.
  static List<(DateTime, double)> history(List<Finding> all, String name) => [
    for (final f in all.reversed)
      for (final v in f.values)
        if (v.name == name) (f.date, v.value),
  ];
}
