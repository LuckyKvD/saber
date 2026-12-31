import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:saber/data/ai/ai_client.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/move/move_config.dart';
import 'package:saber/data/move/move_repo.dart';

enum FindingKind {
  labor('Blutwerte', 'Ordner für Blutwerte'),
  ekg('EKG', 'Ordner für EKG'),
  arzt('Bericht', 'Ordner für Arzt-, Klinik- und sonstige Berichte');

  const FindingKind(this.label, this.folderLabel);
  final String label, folderLabel;

  /// Überschrift der Gruppe in der Liste.
  String get heading => switch (this) {
    labor => 'Blutblätter',
    ekg => 'EKG-Aufnahmen',
    arzt => 'Arzt, Klinik, sonstige Berichte',
  };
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
  const Finding({required this.id, required this.kind, required this.date, this.text = '', this.values = const [], this.hash = '', this.data});
  final String id, text;

  /// Prüfsumme der PDF, damit dieselbe Datei nicht zweimal übernommen wird.
  final String hash;
  final FindingKind kind;

  /// Datum der Untersuchung.
  final DateTime date;
  final List<LabValue> values;

  /// Aus einem Arztbericht gelesene Einträge (Vorschläge für die Gesundheitsakte).
  final Map<String, Object?>? data;

  /// Sonstiger Bericht, etwa die Auswertung eines Messgeräts, kein Arzt- oder Klinikbericht.
  bool get fromDevice => data?['source'] == 'geraet';

  /// „14:05“, wenn die Uhrzeit auf dem Dokument stand, sonst leer.
  static String clock(DateTime d) => d.hour == 0 && d.minute == 0 ? '' : '${'${d.hour}'.padLeft(2, '0')}:${'${d.minute}'.padLeft(2, '0')}';

  String get title => '${kind.label} vom ${date.day}.${date.month}.${date.year}${clock(date).isEmpty ? '' : ', ${clock(date)} Uhr'}';

  /// Datum und, falls bekannt, Uhrzeit für die KI.
  String get stamp => '${moveDateKey(date)} ${clock(date)}'.trim();

  Map<String, Object?> toJson() => {'kind': kind.name, 'date': moveDateKey(date), if (clock(date).isNotEmpty) 'time': clock(date), 'text': text, 'values': [for (final v in values) v.toJson()], 'hash': hash, if (data != null) 'data': data};

  static Finding? fromJson(String id, Object? j) {
    if (j is! Map) return null;
    final kind = FindingKind.values.where((k) => k.name == j['kind']).firstOrNull;
    final date = DateTime.tryParse('${j['date']} ${j['time'] ?? ''}'.trim());
    if (kind == null || date == null) return null;
    final values = j['values'];
    return Finding(
      id: id,
      kind: kind,
      date: date,
      text: '${j['text'] ?? ''}',
      hash: '${j['hash'] ?? ''}',
      data: j['data'] is Map ? {for (final e in (j['data'] as Map).entries) '${e.key}': e.value as Object?} : null,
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
  static const maxBytes = 15 * 1024 * 1024;
  /// Zusätzliche Angaben für jede Beurteilung (Medikamente); in Tests ersetzbar.
  static Future<List<String>> Function() context = () async => const [];

  static const note = 'KI-Beurteilung mit begrenzter Genauigkeit, sie ersetzt keine ärztliche Untersuchung.';

  /// In Tests ersetzbar.
  static FindingFiles files = FileFindingFiles();
  static FindingAsk ask = (s, u, f) => AiClient.complete(system: s, user: u, files: f, maxTokens: 8000, area: AiArea.health);

  static const _appointments =
      'appointments (title = was zu tun ist, kurz und auf Deutsch, z. B. „Kontrolle beim Hausarzt“; due = JJJJ-MM, wann es dran ist, aus Frist und Datum des Dokuments berechnet; nur bei klar genannter oder von dir ausdrücklich empfohlener Kontrolle)';

  static const _dataBlock =
      ' Ganz am Ende in einer eigenen Zeile genau „DATEN:“ und darunter nur ein JSON-Objekt mit der Liste $_appointments; leere Liste, wenn nichts ansteht.';

  /// Regel für alle KI-Texte.
  static const plainLanguage =
      'Schreib in gutem, erwachsenem Deutsch für jemanden, der kein Arzt ist: nicht belehrend und nicht kindlich. Vermeide lateinische, griechische und englische Fachwörter und sag es auf Deutsch. '
      'Steht ein Fachwort im Dokument und braucht man es zum Wiederfinden, nenne zuerst das Deutsche und das Fachwort einmal in Klammern. Erkläre jede Abkürzung beim ersten Mal. '
      'Hinter jede Feststellung gehört, beginnend mit „Das heißt:“, was sie bedeutet bzw. bedeuten kann, auch wenn sie unauffällig ist. Nenne dabei das Wahrscheinliche zuerst und dramatisiere nicht. ';

  static const _common =
      '$plainLanguage'
      'Antworte auf Deutsch und sprich die Person mit „du“ an. Schreib herzlich, höflich, fröhlich und motivierend wie ein guter Coach: '
      'beginne mit etwas Erfreulichem, mach Mut und nenne kleine nächste Schritte. Beschönige dabei nichts: Auffälliges und Dringendes sagst du klar und ruhig. '
      'Stelle keine Diagnose, ändere keine Medikamente und erfinde nichts. '
      'Ist etwas in der PDF nicht lesbar, sag es ausdrücklich. Nutze auch in den Abschnitten ein paar passende Emojis. '
      'Steht auf dem Dokument eine Uhrzeit (Aufnahme oder Blutabnahme), schreib sie in der ersten Zeile hinter das Datum als „HH:MM“, sonst lass sie weg. '
      'Gib am Ende zwei bis drei alltagstaugliche Tipps, gern mit passenden Emojis; bei ernsten Inhalten bleib warm und ruhig statt lustig. ';

  static const docSystem =
      '${_common}Schreib in die erste Zeile nur „DATUM: JJJJ-MM-TT“ mit dem Datum des Berichts (fehlt es: „DATUM: unbekannt“). Du bekommst einen Gesundheitsbericht: von Arzt oder Klinik oder einen sonstigen, etwa die Auswertung eines Messgeräts, einer Uhr, eines Rings oder einer App (Blutdruck, Schlaf, Atmung, Herz, Gewicht). '
      'Bei solchen Auswertungen nennst du Zeitraum, Durchschnitte, Spannen und Auffälligkeiten mit den Zahlen aus dem Dokument, auch Messgrößen, die sonst nirgends erfasst werden, sagst, dass Geräte für zu Hause nur begrenzt genau sind, '
      'und lässt Abschnitte weg, zu denen nichts darin steht. Stufen und Vermutungen eines Geräts sind keine Diagnosen und gehören nicht in diagnoses. '
      'Erkläre ihn in einfacher Sprache. Abschnitte: „Worum es geht“, „Was festgestellt wurde“, „Was empfohlen wird“ (Behandlung, Termine, Kontrollen mit Fristen, so wie im Bericht), '
      '„Was das für dich heißt“, „Begriffe aus dem Bericht“ (die Fachwörter des Berichts auf Deutsch erklärt), „Fragen für den nächsten Arztbesuch“, „Tipps für dich“. Höchstens 700 Wörter. Keine Namen, Geburtsdaten, Anschriften oder Versichertennummern wiederholen. '
      'Ist das Dokument ein Impfpass, liste stattdessen verständlich alle Impfungen und was als Nächstes ansteht. '
      'Danach in einer eigenen Zeile genau „DATEN:“ und darunter nur ein JSON-Objekt mit den Listen diagnoses (name, icd, since, status), operations (date, name, place, course), '
      'vaccinations (name = wogegen, date = letzte Impfung als MM/JJJJ, next nur wenn im Dokument), checkups (name, last, next), allergies (nur Namen) und $_appointments, dazu das Feld source: „arzt“ bei Arzt oder Klinik, „geraet“ bei sonstigen Berichten. '
      'Nur was im Dokument steht; je Impfung gegen eine Krankheit nur die letzte; leere Listen, wenn nichts passt.';

  static const labSystem =
      '${_common}Schreib in die erste Zeile nur „DATUM: JJJJ-MM-TT“ mit dem Untersuchungsdatum (fehlt es: „DATUM: unbekannt“). Du bekommst ein Laborblatt. Abschnitte: „Was deine Werte bedeuten“ (je auffälligem oder wichtigem Wert: wofür er steht, dein Wert, was das heißt), „Kurzfristig“ (was fällt auf, was tun), „Langfristig“ (Verlauf gegenüber früheren Werten, falls mitgegeben), '
      '„Zum Arzt“ (was und wie dringend). Höchstens 700 Wörter. Danach in einer eigenen Zeile genau „WERTE:“ und darunter nur ein JSON-Array der abgelesenen Messwerte mit '
      'den Feldern name, value (Zahl), unit, low, high (Referenzbereich, sonst null). Keine Namen, Geburtsdaten oder Anschriften wiederholen.'
      '$_dataBlock';

  static const ekgSystem =
      '${_common}Schreib in die erste Zeile nur „DATUM: JJJJ-MM-TT“ mit dem Aufnahmedatum (fehlt es: „DATUM: unbekannt“). Du bekommst einen EKG-Ausdruck. '
      'Nenne zuerst, was das aufzeichnende Gerät selbst als Ergebnis angibt (oder dass es keines angibt). Geräte für zu Hause stufen meist so ein: '
      'Sinusrhythmus (50 bis 99 Schläge, regelmäßig), Vorhofflimmern (unregelmäßig; neu auftretend zum Arzt), schneller Puls 100 bis 150 mit oder ohne Flimmern, '
      'unter 50 oder über 150 (vom Gerät nicht eingestuft), schlechte Aufnahme (wiederholen: ruhig halten, richtig greifen und stehen), nicht eindeutig (mit dem Arzt besprechen). '
      'Bei sechs Kanälen (I, II, III, aVR, aVL, aVF; II und III gemessen, die übrigen errechnet) prüfe der Reihe nach Rhythmus, Frequenz, Regelmäßigkeit, P-Wellen, Lagetyp aus I und aVF, '
      'PQ-, QRS- und QT-Zeit (nur wenn ablesbar; üblich PQ 120 bis 200 ms, QRS unter 120 ms) und die T-Wellen. Bei einem Kanal entfällt der Lagetyp. '
      'Sag ausdrücklich: Ein solches EKG erkennt weder Herzinfarkt noch Durchblutungsstörungen; bei Brustschmerz oder Luftnot sofort den Notruf wählen. '
      'Erkläre zu jeder genannten Größe in einem Satz, was sie bedeutet. Schließe mit „Was das für dich heißt“. Höchstens 650 Wörter. Keine Namen, Geburtsdaten oder Anschriften wiederholen.'
      '$_dataBlock';

  /// Prüft die Datei vor dem Ablegen; `null` = in Ordnung.
  static String? check(List<int> bytes) {
    if (bytes.length < 5 || ascii.decode(bytes.sublist(0, 5), allowInvalid: true) != '%PDF-') return 'Das ist keine PDF.';
    if (bytes.length > maxBytes) return 'Die PDF ist größer als 15 MB.';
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

  /// Prüfsummen aller vorhandenen und gelöschten Befunde.
  static Future<Set<String>> hashes() async {
    final out = <String>{};
    for (final name in await files.names()) {
      if (name.endsWith('.weg')) out.add(name.substring(0, name.length - 4));
    }
    return out..addAll([for (final f in await list()) if (f.hash.isNotEmpty) f.hash]);
  }

  static Future<Finding> add(FindingKind kind, DateTime date, List<int> pdf) async {
    final f = Finding(id: MoveRepo.newId(), kind: kind, date: DateTime(date.year, date.month, date.day), hash: '${sha256.convert(pdf)}');
    await files.write(_pdf(f.id), pdf);
    await _save(f);
    return f;
  }

  /// Eine von Hand geteilte PDF ablegen. Gibt es sie schon, kommt der vorhandene Befund zurück.
  /// Früher Gelöschtes darf auf diesem Weg wieder herein.
  static Future<({Finding? added, Finding? existing})> addShared(FindingKind kind, DateTime date, List<int> pdf) async {
    final hash = '${sha256.convert(pdf)}';
    final old = (await list()).where((f) => f.hash == hash).firstOrNull;
    if (old != null) return (added: null, existing: old);
    if ((await files.names()).contains('$hash.weg')) await files.delete('$hash.weg');
    return (added: await add(kind, date, pdf), existing: null);
  }

  static Future<void> delete(String id) async {
    // Merken, damit die Datei aus dem Ordner nicht wieder übernommen wird.
    final hash = (await list()).where((f) => f.id == id).firstOrNull?.hash ?? '';
    if (hash.isNotEmpty) await files.write('$hash.weg', utf8.encode('1'));
    await files.delete('$id.json');
    await files.delete(_pdf(id));
  }

  /// Liest und entfernt die erste Zeile „DATUM: …“.
  static ({String text, DateTime? date}) splitDate(String answer) {
    final m = RegExp(r'^\s*DATUM:\s*([^\n]*)\n?').firstMatch(answer);
    if (m == null) return (text: answer, date: null);
    final d = DateTime.tryParse(m.group(1)!.trim());
    final ok = d != null && d.year > 2000 && !d.isAfter(DateTime.now().add(const Duration(days: 1)));
    return (text: answer.substring(m.end), date: ok ? d : null);
  }

  /// Trennt den Block „DATEN:“ eines Arztberichts ab.
  static ({String text, Map<String, Object?>? data}) splitData(String answer) {
    final at = answer.lastIndexOf('DATEN:');
    if (at < 0) return (text: answer, data: null);
    final rest = answer.substring(at + 6);
    // Eine dahinterstehende Werteliste gehört nicht zum Datenblock.
    final end = rest.indexOf('WERTE:');
    final block = end < 0 ? rest : rest.substring(0, end);
    final from = block.indexOf('{'), to = block.lastIndexOf('}');
    Map<String, Object?>? data;
    if (from >= 0 && to > from) {
      try {
        final j = jsonDecode(block.substring(from, to + 1));
        if (j is Map) data = {for (final e in j.entries) '${e.key}': e.value as Object?};
      } on FormatException {
        // ohne lesbare Daten bleibt nur der Text
      }
    }
    // Steht die Werteliste hinter dem Datenblock, bleibt sie erhalten.
    final values = rest.indexOf('WERTE:');
    return (text: '${answer.substring(0, at).trim()}${values < 0 ? '' : '\n${rest.substring(values)}'}', data: data);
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
      '${f.kind.label}, Datum ${f.stamp}.',
      if (f.kind == FindingKind.labor)
        for (final o in earlier) 'Früher (${o.stamp}): ${o.values.map((v) => v.text).join('; ')}',
    ].join('\n');
  }

  static Future<Finding> assess(Finding f) async {
    final pdf = await files.read(_pdf(f.id));
    if (pdf == null) throw const AiException('Die PDF ist auf diesem Gerät noch nicht angekommen oder gesperrt.');
    final all = await list();
    final names = {for (final o in all) for (final v in o.values) v.name};
    final answer = await ask(
      switch (f.kind) {
        FindingKind.labor => labSystem,
        FindingKind.ekg => ekgSystem,
        FindingKind.arzt => docSystem,
      },
      [
        request(f, all),
        ...await context(),
        // Gleiche Namen wie früher, damit sich die Werte vergleichen lassen.
        if (f.kind == FindingKind.labor && names.isNotEmpty) 'Benenne dieselben Messgrößen genau so: ${names.join(', ')}',
      ].join('\n'),
      [AiFile(pdf)],
    );
    final d = splitDate(answer);
    final extra = splitData(d.text);
    final p = parse(extra.text);
    final next = Finding(id: f.id, kind: f.kind, date: d.date ?? f.date, text: p.text, values: p.values, hash: f.hash, data: extra.data);
    await _save(next);
    return next;
  }

  static Future<Uint8List?> pdf(String id) => files.read(_pdf(id));

  /// Verlauf eines Laborwerts, alt nach neu.
  static List<(DateTime, double)> history(List<Finding> all, String name) => [
    for (final f in all.reversed)
      for (final v in f.values)
        if (v.name == name) (f.date, v.value),
  ];
}
