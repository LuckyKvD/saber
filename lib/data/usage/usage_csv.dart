/// Import der CSV-Datei einer Zähler-App (Semikolon, Dezimalkomma, Windows-1252 oder UTF-8).
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:saber/data/usage/usage_model.dart';

/// Die Zeichen 0x80–0x9F, in denen sich Windows-1252 von Latin-1 unterscheidet.
const _cp1252 = [
  0x20AC, 0x81, 0x201A, 0x192, 0x201E, 0x2026, 0x2020, 0x2021, 0x2C6, 0x2030, 0x160, 0x2039, 0x152, 0x8D, 0x17D, 0x8F, //
  0x90, 0x2018, 0x2019, 0x201C, 0x201D, 0x2022, 0x2013, 0x2014, 0x2DC, 0x2122, 0x161, 0x203A, 0x153, 0x9D, 0x17E, 0x178,
];

String decodeCsv(Uint8List bytes) {
  try {
    final text = utf8.decode(bytes);
    return text.startsWith('\uFEFF') ? text.substring(1) : text;
  } on FormatException {
    return String.fromCharCodes([for (final b in bytes) b >= 0x80 && b < 0xA0 ? _cp1252[b - 0x80] : b]);
  }
}

List<List<String>> csvRows(String text) {
  final rows = <List<String>>[];
  var row = <String>[];
  final cell = StringBuffer();
  var quoted = false;
  void end() {
    row.add(cell.toString());
    cell.clear();
  }

  for (var i = 0; i < text.length; i++) {
    final c = text[i];
    if (quoted) {
      if (c == '"') {
        if (i + 1 < text.length && text[i + 1] == '"') {
          cell.write('"');
          i++;
        } else {
          quoted = false;
        }
      } else {
        cell.write(c);
      }
    } else if (c == '"' && cell.isEmpty) {
      quoted = true;
    } else if (c == ';') {
      end();
    } else if (c == '\n') {
      end();
      rows.add(row);
      row = [];
    } else if (c != '\r') {
      cell.write(c);
    }
  }
  if (cell.isNotEmpty || row.isNotEmpty) {
    end();
    rows.add(row);
  }
  return rows;
}

class CsvRow {
  const CsvRow(this.day, this.minute, this.value, this.note);
  final DateTime day;
  final int? minute;
  final double value;
  final String note;
}

/// Ein Zähler, wie er in der Datei steht.
class CsvMeter {
  CsvMeter({required this.id, required this.number, required this.kind, required this.unit, required this.unitAdded});
  final String id, number, unit;

  /// Vorgeschlagene Zuordnung.
  final UsageMeter? kind;
  final bool unitAdded;
  String successor = '0';
  final rows = <CsvRow>[];

  /// Abstände zwischen zwei Ständen über 75 Tage.
  int get gaps {
    var n = 0;
    for (var i = 1; i < rows.length; i++) {
      if (rows[i].day.difference(rows[i - 1].day).inDays > 75) n++;
    }
    return n;
  }
}

class CsvFile {
  CsvFile(this.meters, this.problems);
  final List<CsvMeter> meters;

  /// Auffälligkeiten (nur Zeilennummern, keine Inhalte).
  final List<String> problems;

  static const _required = ['Verbrauchsart', 'Zähler-ID', 'Datum', 'Zählerstand'];

  /// Wirft [FormatException], wenn die Kopfzeile nicht passt.
  static CsvFile parse(Uint8List bytes) {
    final rows = csvRows(decodeCsv(bytes));
    if (rows.isEmpty) throw const FormatException('Die Datei ist leer.');
    final head = [for (final h in rows.first) h.trim()];
    for (final name in _required) {
      if (!head.contains(name)) throw FormatException('Die Spalte „$name“ fehlt.');
    }
    final meters = <String, CsvMeter>{};
    final problems = <String>[];
    for (var i = 1; i < rows.length; i++) {
      final row = rows[i];
      if (row.every((c) => c.trim().isEmpty)) continue;
      String cell(String name) {
        final n = head.indexOf(name);
        return n < 0 || n >= row.length ? '' : row[n].trim();
      }

      final date = RegExp(r'^(\d{1,2})\.(\d{1,2})\.(\d{4})$').firstMatch(cell('Datum'));
      final value = parseReadingValue(cell('Zählerstand'));
      final id = cell('Zähler-ID');
      DateTime? day;
      if (date != null) {
        final d = int.parse(date[1]!), m = int.parse(date[2]!), y = int.parse(date[3]!);
        final full = usageDay(y, m, d);
        if (full.day == d && full.month == m) day = full;
      }
      if (day == null || value == null || id.isEmpty) {
        problems.add('Zeile ${i + 1} ist unvollständig oder beschädigt und wird ausgelassen.');
        continue;
      }
      final meter = meters.putIfAbsent(id, () {
        final kind = switch (cell('Verbrauchsart')) {
          '1' => UsageMeter.draw,
          '2' => UsageMeter.water,
          '3' => UsageMeter.gas,
          _ => null,
        };
        final unit = cell('Maßeinheit');
        final number = cell('Zählernummer');
        return CsvMeter(
          id: id,
          number: number.isEmpty ? 'Zähler $id' : number,
          kind: kind,
          unit: unit.isEmpty ? (kind?.unit ?? '') : unit,
          unitAdded: unit.isEmpty && kind != null,
        );
      });
      final next = cell('Austauschzähler-ID');
      if (next.isNotEmpty) meter.successor = next;
      final time = RegExp(r'^(\d{1,2}):(\d{2})').firstMatch(cell('Uhrzeit'));
      meter.rows.add(CsvRow(day, time == null ? null : int.parse(time[1]!) * 60 + int.parse(time[2]!), value, cell('Bemerkung')));
    }
    for (final m in meters.values) {
      m.rows.sort((a, b) => usageTime(a.day, a.minute).compareTo(usageTime(b.day, b.minute)));
    }
    return CsvFile(meters.values.toList(), problems);
  }
}

/// Was ein Import tun würde; gespeichert wird erst nach „Übernehmen“.
class ImportPlan {
  final add = <Reading>[];

  /// Schon vorhanden (gleicher Zähler, Tag und Uhrzeit, gleicher Stand).
  var same = 0;

  /// Vorhanden, aber mit anderem Stand: (bisher, aus der Datei).
  final conflicts = <(Reading, Reading)>[];

  static ImportPlan of(CsvFile file, Map<String, UsageMeter?> mapping, List<Reading> existing, {required String importId, required String Function() newId}) {
    final plan = ImportPlan();
    String key(UsageMeter m, DateTime d, int? minute) => '${m.name}|${dayKey(d)}|${minute ?? ''}';
    final have = {for (final r in existing) key(r.meter, r.day, r.minute): r};
    final seen = <String>{};
    for (final meter in file.meters) {
      final target = mapping[meter.id];
      if (target == null) continue;
      for (final row in meter.rows) {
        final k = key(target, row.day, row.minute);
        final incoming = Reading(
          id: newId(),
          meter: target,
          day: row.day,
          minute: row.minute,
          value: row.value,
          note: row.note,
          number: meter.number,
          imported: importId,
        );
        final old = have[k];
        if (old != null) {
          if ((old.value - row.value).abs() < 1e-6) {
            plan.same++;
          } else {
            plan.conflicts.add((old, incoming));
          }
        } else if (seen.add('$k|${meter.number}')) {
          plan.add.add(incoming);
        }
      }
    }
    return plan;
  }
}
