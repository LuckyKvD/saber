import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;
import 'package:saber/data/sheet/sheet_model.dart';

/// Alle `<table>`-Elemente eines HTML-Textes als Zeilen von Zellentexten (leere Tabellen entfallen).
/// Verschachtelte Tabellen werden übersprungen (Layout-Tabellen vieler Mails): Es zählen nur Tabellen,
/// die selbst keine Tabelle enthalten und mindestens zwei Zeilen oder zwei Spalten haben.
List<List<List<String>>> tablesFromHtml(String html) {
  final doc = html_parser.parse(html);
  final out = <List<List<String>>>[];
  for (final t in doc.querySelectorAll('table')) {
    if (t.querySelector('table') != null) continue;
    final rows = <List<String>>[];
    for (final tr in t.querySelectorAll('tr')) {
      final cells = <String>[];
      for (final c in tr.children) {
        if (c.localName != 'td' && c.localName != 'th') continue;
        cells.add(_cellText(c));
        final span = int.tryParse(c.attributes['colspan'] ?? '') ?? 1;
        for (var i = 1; i < span.clamp(1, 20); i++) {
          cells.add('');
        }
      }
      if (cells.any((c) => c.isNotEmpty)) rows.add(cells);
    }
    final cols = rows.fold<int>(0, (m, r) => r.length > m ? r.length : m);
    if (rows.isNotEmpty && (rows.length >= 2 || cols >= 2)) out.add(rows);
  }
  return out;
}

String _cellText(dom.Element e) {
  for (final br in e.querySelectorAll('br')) {
    br.replaceWith(dom.Text('\n'));
  }
  return e.text.replaceAll(RegExp(r'[ \t ]+'), ' ').replaceAll(RegExp(r'\s*\n\s*'), '\n').trim();
}

/// Erkennt eine Tabelle in reinem Text: Tabulator-, Semikolon- oder Mehrfach-Leerzeichen-getrennt
/// (mindestens zwei Spalten in mindestens 70 % der nichtleeren Zeilen, mindestens zwei Zeilen). Sonst null.
List<List<String>>? tableFromText(String text) {
  final lines = text.replaceAll('\r\n', '\n').split('\n').map((l) => l.trimRight()).where((l) => l.trim().isNotEmpty).toList();
  if (lines.length < 2) return null;
  for (final sep in [RegExp(r'\t'), RegExp(r';'), RegExp(r' {2,}')]) {
    final rows = [for (final l in lines) l.trim().split(sep).map((c) => c.trim()).toList()];
    final multi = rows.where((r) => r.length >= 2).length;
    if (multi >= 2 && multi / rows.length >= 0.7) return rows;
  }
  return null;
}

/// Zellen, die als Formel gelesen würden (`=`, `+`, `-`, `@` am Anfang mit Folgetext), bekommen ein
/// führendes Leerzeichen: Mailinhalt darf in Feder nie als Formel laufen.
String safeCell(String s) {
  final t = s.trim();
  if (t.length > 1 && t.startsWith(RegExp(r'[=@]'))) return ' $t';
  return t;
}

/// Baut aus Tabellen eine Arbeitsmappe (ein Blatt je Tabelle). Zahlen und Daten werden erkannt.
Workbook workbookFromTables(List<List<List<String>>> tables) {
  final wb = Workbook();
  for (var i = 0; i < tables.length; i++) {
    if (i >= wb.sheets.length) wb.sheets.add(Sheet('Tabelle${i + 1}'));
    final rows = tables[i];
    for (var r = 0; r < rows.length && r < 5000; r++) {
      for (var c = 0; c < rows[r].length && c < 200; c++) {
        final v = safeCell(rows[r][c]);
        if (v.isNotEmpty) wb.setInput(i, c, r, v);
      }
    }
  }
  return wb;
}

/// Reiner Text einer Tabelle (Spalten durch Tabulator), z. B. für Dokumente.
String tableAsText(List<List<String>> rows) => rows.map((r) => r.join('\t')).join('\n');

/// CSV lesen (Trennzeichen automatisch: Semikolon, Komma oder Tabulator; Anführungszeichen werden beachtet).
List<List<String>> parseCsv(String text) {
  final src = text.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
  final first = src.split('\n').firstWhere((l) => l.trim().isNotEmpty, orElse: () => '');
  int count(String c) => c.allMatches(first).length;
  final sep = [';', '\t', ','].reduce((a, b) => count(b) > count(a) ? b : a);
  final rows = <List<String>>[];
  var row = <String>[];
  final cell = StringBuffer();
  var quoted = false;
  for (var i = 0; i < src.length; i++) {
    final ch = src[i];
    if (quoted) {
      if (ch == '"') {
        if (i + 1 < src.length && src[i + 1] == '"') {
          cell.write('"');
          i++;
        } else {
          quoted = false;
        }
      } else {
        cell.write(ch);
      }
    } else if (ch == '"' && cell.isEmpty) {
      quoted = true;
    } else if (ch == sep) {
      row.add(cell.toString());
      cell.clear();
    } else if (ch == '\n') {
      row.add(cell.toString());
      cell.clear();
      if (row.any((c) => c.trim().isNotEmpty)) rows.add(row);
      row = <String>[];
    } else {
      cell.write(ch);
    }
  }
  row.add(cell.toString());
  if (row.any((c) => c.trim().isNotEmpty)) rows.add(row);
  return rows;
}
