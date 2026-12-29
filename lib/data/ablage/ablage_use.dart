import 'dart:convert';
import 'dart:typed_data';

import 'package:saber/data/documents.dart';
import 'package:saber/data/mail/mail_extract.dart';
import 'package:saber/data/sheet/sheet_formula.dart';
import 'package:saber/data/sheet/sheet_model.dart';

/// Wohin eine Datei aus der Ablage wandern kann. Mail, Aufgabe und Termin nehmen jede Datei,
/// Dokument und Tabelle nur, was sich sinnvoll einfügen lässt.
abstract class AblageUse {
  static const images = {'jpg', 'jpeg', 'png', 'gif', 'bmp', 'webp'};
  static const texts = {'txt', 'md', 'log', 'csv', 'tsv', 'json', 'xml', 'ics', 'vcf'};

  static bool intoDoc(String ext) => images.contains(ext) || texts.contains(ext) || const {'pdf', 'docx', 'odt', 'fdoc'}.contains(ext);

  static bool intoSheet(String ext) => images.contains(ext) || texts.contains(ext) || const {'pdf', 'xlsx', 'ods', 'ftab'}.contains(ext);

  static String decodeText(Uint8List bytes) {
    try {
      return utf8.decode(bytes);
    } on FormatException {
      return latin1.decode(bytes);
    }
  }

  /// Hängt Text als Absätze an.
  static void appendText(FederDoc doc, String text) {
    final clean = text.replaceAll('\r\n', '\n').replaceAll('\r', '\n').replaceAll('\u0000', '').trimRight();
    if (clean.isEmpty) return;
    doc.delta = [..._closed(doc.delta), {'insert': '$clean\n'}];
  }

  /// Hängt ein Bild als eigenen Absatz an.
  static void appendImage(FederDoc doc, String id, DocImage image) {
    doc.images[id] = image;
    doc.delta = [
      ..._closed(doc.delta),
      {
        'insert': {docImageEmbed: id},
      },
      {'insert': '\n'},
    ];
  }

  /// Hängt den Inhalt eines anderen Dokuments an (Text, Bilder, Tabellen; ohne Kopf- und Fußzeile).
  static void appendDoc(FederDoc doc, FederDoc other) {
    doc.images.addAll(other.images);
    doc.delta = [..._closed(doc.delta), ..._closed(other.delta)];
  }

  /// Ein leeres Dokument besteht aus höchstens einem Zeilenumbruch; der fällt vor dem Anhängen weg.
  static List<dynamic> _closed(List<dynamic> delta) {
    if (delta.isEmpty || (delta.length == 1 && delta.first is Map && (delta.first as Map)['insert'] == '\n')) return [];
    final last = delta.last;
    if (last is Map && last['insert'] is String && (last['insert'] as String).endsWith('\n')) return delta;
    return [...delta, {'insert': '\n'}];
  }

  /// Schreibt Zeilen unter den vorhandenen Inhalt. Werte, die wie eine Formel aussehen,
  /// bleiben Text (fremde Dateien sollen nichts ausrechnen lassen).
  static void appendRows(Sheet sheet, List<List<String>> rows) {
    final first = sheet.maxRow < 0 ? 0 : sheet.maxRow + 2;
    for (var r = 0; r < rows.length; r++) {
      for (var c = 0; c < rows[r].length && c < maxSheetCols; c++) {
        var v = rows[r][c];
        if (v.isEmpty) continue;
        if (v.startsWith('=')) v = "'$v";
        sheet.cells[Sheet.key(c, first + r)] = SheetCell(v);
      }
    }
    sheet.dirty();
  }

  /// CSV/TSV nach Spalten, anderer Text eine Zelle je Zeile.
  static List<List<String>> rowsOf(String ext, String text) => ext == 'csv' || ext == 'tsv'
      ? parseCsv(text)
      : [
          for (final l in text.replaceAll('\r\n', '\n').split('\n')) [l],
        ];

  /// Alle Blätter von [other] als zusätzliche Blätter; gleiche Namen bekommen eine Nummer.
  static void appendSheets(Workbook wb, Workbook other) {
    final taken = {for (final s in wb.sheets) s.name.toLowerCase()};
    for (final s in other.sheets) {
      var name = s.name;
      for (var n = 2; taken.contains(name.toLowerCase()); n++) {
        name = '${s.name} ($n)';
      }
      taken.add(name.toLowerCase());
      s.name = name;
      wb.sheets.add(s);
    }
  }
}
