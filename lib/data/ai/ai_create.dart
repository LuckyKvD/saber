import 'package:saber/data/sheet/sheet_format.dart';
import 'package:saber/data/sheet/sheet_formula.dart';
import 'package:saber/data/sheet/sheet_model.dart';

/// KI erstellt neue Inhalte (Tabellen, Briefe, Texte). Die Antwort der KI wird
/// nie ungeprüft übernommen: Tabellen werden in einer Wegwerf-Arbeitsmappe
/// berechnet, damit fehlerhafte Formeln vor dem Übernehmen sichtbar sind.
class AiCreate {
  AiCreate._();

  static const maxRows = 300;
  static const maxCols = 26;

  static const sheetSystem =
      'Du erstellst Tabellen für eine deutsche Tabellenkalkulation. Antworte ausschließlich mit '
      'der Tabelle, ohne Einleitung, Erklärung oder Markdown-Zäune. Format: eine Zeile je '
      'Tabellenzeile, die Spalten durch genau ein Tabulatorzeichen getrennt. Die Tabelle beginnt '
      'in Zelle A1; die erste Zeile enthält die Spaltenüberschriften. Zahlen mit Dezimalkomma '
      '(z. B. 12,5), Prozent als 5%, kein Tausenderpunkt. Berechnungen als Formeln, die mit = '
      'beginnen, in deutscher Schreibweise: Funktionsnamen auf Deutsch (SUMME, MITTELWERT, WENN, '
      'SVERWEIS, ANZAHL, RUNDEN, MIN, MAX), Argumente durch Semikolon getrennt, Bezüge wie B2 oder '
      'B2:B10 passend zur Lage in dieser Tabelle. Verwende nur Funktionen, die es sicher gibt. '
      'Keine Verweise auf andere Blätter. Erfinde keine konkreten Fakten, Namen oder Zahlen, die '
      'der Auftrag nicht nennt: setze Beispielwerte nur, wenn der Auftrag danach fragt, sonst '
      'leere Zellen. Höchstens $maxRows Zeilen und $maxCols Spalten.';

  static const sheetRepairSystem =
      'Du korrigierst eine Tabelle für eine deutsche Tabellenkalkulation. Du bekommst die Tabelle '
      '(Tabulator-getrennt) und eine Liste von Zellen, deren Formel einen Fehler ergibt. '
      'Korrigiere nur diese Formeln (deutsche Funktionsnamen, Argumente durch Semikolon, '
      'Dezimalkomma) und gib die komplette Tabelle im selben Format zurück, ohne Erklärung '
      'und ohne Markdown-Zäune. Alle anderen Zellen bleiben unverändert.';

  static const letterSystem =
      'Du schreibst deutsche Geschäftsbriefe und Texte. Antworte ausschließlich mit dem fertigen '
      'Text, ohne Einleitung, Erklärung oder Anführungszeichen drumherum. Aufbau eines Briefs: '
      'Betreffzeile, Anrede, Text in kurzen Absätzen, Grußformel, Name. Absätze trennst du durch '
      'eine Leerzeile. Verwende nur Angaben, die im Auftrag stehen. Wo eine Angabe fehlt (Name, '
      'Datum, Adresse, Betrag, Aktenzeichen), setze einen Platzhalter in eckigen Klammern, '
      'z. B. [Name des Empfängers]. Erfinde nichts. Schreibe sachlich und höflich, '
      'Sie-Form, wenn der Auftrag nichts anderes verlangt. Keine Markdown-Zeichen.';

  static const textSystem =
      'Du schreibst deutsche Texte nach Auftrag. Antworte ausschließlich mit dem fertigen Text, '
      'ohne Einleitung, Erklärung oder Anführungszeichen drumherum. Absätze trennst du durch eine '
      'Leerzeile. Erfinde keine Fakten, Zahlen oder Namen, die im Auftrag nicht stehen; setze '
      'dafür Platzhalter in eckigen Klammern. Keine Markdown-Zeichen.';

  /// Nutzernachricht für die Tabellenerstellung. [context] ist optional der
  /// markierte Zellinhalt (Tabulator-getrennt), auf den sich der Auftrag bezieht.
  static String request(String wish, {String context = ''}) {
    final w = wish.trim();
    return context.trim().isEmpty ? 'Auftrag: $w' : 'Auftrag: $w\n\nVorhandene Daten:\n$context';
  }

  /// Zerlegt die Antwort der KI in Zeilen und Spalten (rohe Zelltexte).
  static List<List<String>> parseTable(String answer) {
    var text = answer.replaceAll('\r\n', '\n').replaceAll('\r', '\n').trim();
    // Markdown-Zäune entfernen.
    final lines = <String>[
      for (final l in text.split('\n'))
        if (!l.trimLeft().startsWith('```')) l,
    ];
    while (lines.isNotEmpty && lines.first.trim().isEmpty) {
      lines.removeAt(0);
    }
    while (lines.isNotEmpty && lines.last.trim().isEmpty) {
      lines.removeLast();
    }
    if (lines.isEmpty) return const [];

    final hasTab = lines.any((l) => l.contains('\t'));
    final hasPipe = !hasTab && lines.any((l) => l.trimLeft().startsWith('|'));
    final rows = <List<String>>[];
    for (final l in lines) {
      List<String> cells;
      if (hasTab) {
        cells = l.split('\t');
      } else if (hasPipe) {
        var t = l.trim();
        if (t.startsWith('|')) t = t.substring(1);
        if (t.endsWith('|')) t = t.substring(0, t.length - 1);
        cells = t.split('|');
        if (cells.isNotEmpty && cells.every((c) => RegExp(r'^\s*:?-{2,}:?\s*$').hasMatch(c))) {
          continue;
        }
      } else {
        cells = [l];
      }
      rows.add([for (final c in cells) c.trim()]);
      if (rows.length >= maxRows) break;
    }
    var width = 0;
    for (final r in rows) {
      if (r.length > width) width = r.length;
    }
    if (width > maxCols) width = maxCols;
    return [
      for (final r in rows)
        [for (var c = 0; c < width; c++) c < r.length ? r[c] : ''],
    ];
  }

  /// Baut aus den Zeilen eine Wegwerf-Arbeitsmappe (Blatt 0, ab A1).
  static Workbook toWorkbook(List<List<String>> rows) {
    final wb = Workbook();
    for (var r = 0; r < rows.length; r++) {
      for (var c = 0; c < rows[r].length; c++) {
        final v = rows[r][c];
        if (v.isNotEmpty) wb.setInput(0, c, r, v);
      }
    }
    return wb;
  }

  /// Zellen mit Fehlerwert, z. B. `B7 (=SUMM(B2:B6)): #NAME?`.
  static List<String> formulaErrors(Workbook wb, List<List<String>> rows) {
    final out = <String>[];
    for (var r = 0; r < rows.length; r++) {
      for (var c = 0; c < rows[r].length; c++) {
        final raw = rows[r][c];
        if (!raw.startsWith('=') || raw.length < 2) continue;
        final v = wb.valueAt(0, c, r);
        if (v is SheetError) out.add('${cellName(c, r)} ($raw): ${v.code}');
      }
    }
    return out;
  }

  /// Tabelle wieder als Tabulator-Text (für die Korrekturanfrage).
  static String toTsv(List<List<String>> rows) =>
      rows.map((r) => r.map((c) => c.replaceAll('\t', ' ').replaceAll('\n', ' ')).join('\t')).join('\n');

  /// Nutzernachricht für die Korrektur fehlerhafter Formeln.
  static String repairRequest(List<List<String>> rows, List<String> errors) =>
      'Tabelle:\n${toTsv(rows)}\n\nFehlerhafte Formeln:\n${errors.join('\n')}';
}
