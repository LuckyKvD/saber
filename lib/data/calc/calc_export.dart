import 'package:saber/data/calc/calc_engine.dart';
import 'package:saber/data/documents.dart';
import 'package:saber/data/sheet/sheet_formula.dart';
import 'package:saber/data/sheet/sheet_format.dart';
import 'package:saber/data/sheet/sheet_model.dart';
import 'package:saber/data/sheets.dart';

String _stamp() {
  final n = DateTime.now();
  String two(int v) => v.toString().padLeft(2, '0');
  return '${two(n.day)}.${two(n.month)}.${n.year} ${two(n.hour)}:${two(n.minute)}';
}

/// Streifen als Text (je Zeile Zahl und Zeichen, rechtsbündig ausgerichtet).
String tapeAsText(CalcEngine c) {
  final lines = [
    for (final l in c.tape) (c.lineText(l), l.isError ? 'Fehler' : l.op),
  ];
  final w = lines.fold<int>(0, (m, e) => e.$1.length > m ? e.$1.length : m);
  return [
    for (final e in lines) '${e.$1.padLeft(w)} ${e.$2}'.trimRight(),
  ].join('\n');
}

/// Formeln für die Summenzeilen („=“) eines Streifens, Schlüssel = Index der Streifenzeile. Nur Reihen aus
/// Zahlen mit + und − werden zur Formel (z. B. `=B2+B3-B4`); alles andere (×, ÷, Klammern, %, Speicher) bleibt ein Wert.
/// [startRow] ist die Tabellenzeile (ab 0) der ersten Streifenzeile.
Map<int, String> tapeTotalFormulas(List<TapeLine> tape, {required int startRow}) {
  final out = <int, String>{};
  var terms = <String>[];
  var sign = '';
  var simple = true;
  for (var i = 0; i < tape.length; i++) {
    final l = tape[i];
    final row = startRow + i + 1; // Tabellenzeilen zählen ab 1
    if (l.isTotal) {
      if (simple && terms.length >= 2) out[i] = '=${terms.join()}';
      terms = [];
      sign = '';
      simple = true;
    } else if (l.op == 'C' || l.op == 'E') {
      terms = [];
      sign = '';
      simple = true;
    } else if (l.op == '' || l.op == '+' || l.op == '−') {
      if (l.value == null) {
        simple = false;
      } else {
        terms.add('${terms.isEmpty ? '' : (sign.isEmpty ? '+' : sign)}B$row');
        sign = l.op == '−' ? '-' : '+';
      }
    } else {
      simple = false;
    }
  }
  return out;
}

/// Schreibt den Streifen ab Zeile [startRow] in Blatt [si] (Spalte A: Zeichen,
/// Spalte B: Zahl). Gibt die nächste freie Zeile zurück.
int writeTapeToWorkbook(Workbook wb, int si, CalcEngine c, int startRow) {
  var r = startRow;
  wb.setRaw(si, 0, r, 'Tippstreifen ${_stamp()}');
  wb.setStyle(si, 0, r, const CellStyle(bold: true));
  r++;
  final fmt = NumFmt(FmtKind.number, decimals: c.neededDecimals());
  final formulas = tapeTotalFormulas(c.tape, startRow: r);
  for (var i = 0; i < c.tape.length; i++) {
    final l = c.tape[i];
    final op = l.isError ? 'Fehler' : l.op;
    if (op.isNotEmpty) {
      wb.setRaw(si, 0, r, op);
      if (l.isTotal) wb.setStyle(si, 0, r, const CellStyle(bold: true));
    }
    final v = l.value;
    if (v != null) {
      // Die Summe einer reinen Plus/Minus-Reihe wird zur Formel (ändert man eine Zahl, rechnet die Tabelle neu).
      wb.setRaw(si, 1, r, formulas[i] ?? rawNumber(v));
      wb.setStyle(si, 1, r, CellStyle(fmt: fmt, bold: l.isTotal));
    }
    r++;
  }
  return r;
}

/// Neue Tabelle [path] (ohne Endung) mit dem Streifen.
Future<void> tapeToNewSheet(CalcEngine c, String path) async {
  final wb = Workbook();
  writeTapeToWorkbook(wb, 0, c, 0);
  await Sheets.save(path, wb);
}

/// Legt den Streifen in einem **eigenen neuen Tabellenblatt** („Tippstreifen“, bei
/// Bedarf „Tippstreifen 2“ …) der vorhandenen Tabelle [path] ab. Vorhandene Blätter
/// bleiben unberührt; beim Öffnen steht das neue Blatt vorn. Gibt den Blattnamen zurück.
Future<String> tapeToExistingSheet(CalcEngine c, String path) async {
  final wb = await Sheets.load(path);
  final si = wb.addSheet(wb.uniqueSheetName('Tippstreifen'));
  writeTapeToWorkbook(wb, si, c, 0);
  wb.active = si;
  await Sheets.save(path, wb);
  return wb.sheets[si].name;
}

/// Delta-Operationen des Streifens (Überschrift, dann rechtsbündige Zeilen).
List<dynamic> tapeDelta(CalcEngine c) {
  final ops = <dynamic>[
    {
      'insert': 'Tippstreifen ${_stamp()}',
      'attributes': {'bold': true},
    },
    {'insert': '\n'},
  ];
  for (final l in c.tape) {
    final t = c.lineText(l);
    final op = l.isError ? 'Fehler' : l.op;
    final text = [t, op].where((e) => e.isNotEmpty).join('  ');
    if (text.isEmpty) continue;
    ops.add({
      'insert': text,
      if (l.isTotal) 'attributes': {'bold': true},
    });
    ops.add({
      'insert': '\n',
      'attributes': {'align': 'right'},
    });
  }
  return ops;
}

Future<void> tapeToNewDoc(CalcEngine c, String path) async {
  await Documents.save(path, FederDoc(delta: tapeDelta(c)));
}

Future<void> tapeToExistingDoc(CalcEngine c, String path) async {
  final doc = await Documents.load(path);
  final d = [...doc.delta];
  final hasText = d.any((op) => op is Map && op['insert'] is String && (op['insert'] as String).trim().isNotEmpty);
  if (hasText) {
    // Delta endet immer auf einem Zeilenumbruch; eine Leerzeile trennt.
    d.add({'insert': '\n'});
  }
  d.addAll(tapeDelta(c));
  doc.delta = d;
  await Documents.save(path, doc);
}
