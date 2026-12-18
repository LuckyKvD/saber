import 'package:dart_quill_delta/dart_quill_delta.dart';
import 'package:saber/data/sheet/sheet_format.dart';
import 'package:saber/data/sheet/sheet_formula.dart';
import 'package:saber/data/sheet/sheet_model.dart';

/// Änderungen der KI an den Absätzen eines Dokuments.
class DocEdits {
  DocEdits({Map<int, String>? replace, Set<int>? delete, Map<int, List<String>>? insertAfter})
    : replace = replace ?? {},
      delete = delete ?? {},
      insertAfter = insertAfter ?? {};

  /// Neuer Text je Absatznummer (0-basiert).
  final Map<int, String> replace;
  final Set<int> delete;

  /// Neue Absätze, die hinter dem Absatz stehen sollen.
  final Map<int, List<String>> insertAfter;

  bool get isEmpty => replace.isEmpty && delete.isEmpty && insertAfter.isEmpty;

  int get count => replace.length + delete.length + insertAfter.values.fold(0, (a, b) => a + b.length);
}

/// Eine geänderte Zelle beim Umarbeiten einer Tabelle.
class CellChange {
  const CellChange(this.col, this.row, this.before, this.after);
  final int col, row;
  final String before, after;
  String get name => cellName(col, row);
}

/// KI überarbeitet Vorhandenes (Dokumente, Tabellen). Die Antwort wird nie ungeprüft
/// übernommen: Dokumente absatzweise mit Vorschau, Tabellen in einer Kopie berechnet.
class AiRework {
  AiRework._();

  static const maxDocChars = 40000;
  static const maxSheetCells = 3000;
  static const lockedMark = '[Objekt]';
  static const deleteMark = '[LÖSCHEN]';

  static const docSystem =
      'Du überarbeitest ein deutsches Dokument nach Auftrag. Du bekommst die Absätze nummeriert, '
      'eine Zeile je Absatz im Format "[n] Text". Gib ausschließlich die Absätze zurück, die du ändern '
      'willst, im selben Format mit unveränderter Nummer; unveränderte Absätze lässt du weg. Einen Absatz '
      'entfernen: "[n] $deleteMark". Neue Absätze nach Absatz n: direkt unter der Zeile "[n] …" weitere '
      'Zeilen ohne Nummer, jede Zeile ein Absatz. Absätze mit $lockedMark (Bilder, Tabellen) änderst du '
      'nie. Antworte ohne Einleitung, Erklärung und ohne Markdown-Zeichen. Erfinde keine Fakten, Zahlen '
      'oder Namen, die im Dokument oder Auftrag nicht stehen; fehlende Angaben setzt du als [Platzhalter] ein.';

  static const sheetSystem =
      'Du arbeitest eine Tabelle einer deutschen Tabellenkalkulation nach Auftrag um. Du bekommst die '
      'Zellen (Spalten durch Tabulator, Zeilen durch Zeilenumbruch) genau so, wie sie in den Zellen stehen, '
      'Formeln beginnen mit =. Gib die komplette umgearbeitete Tabelle im selben Format zurück, beginnend '
      'in derselben Zelle wie die gelieferte. Regeln: Formeln in deutscher Schreibweise (SUMME, WENN, '
      'SVERWEIS, RUNDEN, AUFRUNDEN, ZÄHLENWENN, SUMMEWENN), Argumente durch Semikolon, Dezimalkomma. '
      'Alles, was sich berechnen lässt, steht als Formel und nicht als fester Wert; eine vorhandene Formel '
      'ersetzt du nie durch ihr Ergebnis. Bezüge passt du an die neue Lage an (fügst du Zeilen oder Spalten '
      'ein oder sortierst du, verschiebst du die Bezüge mit, Summenbereiche wachsen mit). Bezüge auf andere '
      'Blätter (z. B. \'Blatt 2\'!B4) und Zellen außerhalb der gelieferten Tabelle lässt du unverändert. '
      'Lösche nichts, was der Auftrag nicht verlangt, und erfinde keine Werte. Höchstens 300 Zeilen und '
      '26 Spalten. Antworte nur mit der Tabelle, ohne Einleitung, Erklärung oder Markdown-Zäune.';

  static const sheetRepairSystem =
      'Du korrigierst eine umgearbeitete Tabelle einer deutschen Tabellenkalkulation. Du bekommst die '
      'Tabelle (Tabulator-getrennt) und eine Liste von Zellen, deren Formel einen Fehler ergibt. Korrigiere '
      'nur diese Formeln (deutsche Funktionsnamen, Semikolon, Dezimalkomma) und gib die komplette Tabelle '
      'im selben Format zurück, ohne Erklärung und ohne Markdown-Zäune. Alle anderen Zellen bleiben unverändert.';

  // ---------------------------------------------------------------- Dokument

  /// Absätze eines Dokuments aus dem Klartext (letzter Zeilenumbruch gehört zum letzten Absatz).
  static List<String> paragraphsOf(String plain) {
    final p = plain.split('\n');
    if (p.isNotEmpty && p.last.isEmpty) p.removeLast();
    return p;
  }

  static bool isLocked(String paragraph) => paragraph.contains('\uFFFC');

  /// Nutzernachricht: Auftrag und nummerierte Absätze.
  static String docRequest(List<String> paras, String wish) {
    final b = StringBuffer('Auftrag: ${wish.trim()}\n\nDokument:\n');
    for (var i = 0; i < paras.length; i++) {
      final t = isLocked(paras[i]) ? lockedMark : paras[i];
      b.writeln('[${i + 1}] $t');
    }
    return b.toString();
  }

  static int docChars(List<String> paras) => paras.fold(0, (a, p) => a + p.length + 6);

  /// Liest die Antwort. Unbekannte Nummern, unveränderte und gesperrte Absätze werden ignoriert.
  static DocEdits parseDoc(String answer, List<String> paras) {
    final edits = DocEdits();
    final seen = <int>{};
    int? cur;
    var curKnown = false;
    final re = RegExp(r'^\s*\[(\d{1,6})\]\s?(.*)$');
    for (final raw in answer.replaceAll('\r\n', '\n').replaceAll('\r', '\n').split('\n')) {
      if (raw.trimLeft().startsWith('```')) continue;
      final m = re.firstMatch(raw);
      if (m != null) {
        final n = int.parse(m.group(1)!) - 1;
        final text = m.group(2)!.trim();
        curKnown = n >= 0 && n < paras.length && !isLocked(paras[n]) && seen.add(n);
        cur = n;
        if (!curKnown) continue;
        if (text == deleteMark) {
          edits.delete.add(n);
        } else if (text.isNotEmpty && text != paras[n].trim() && text != lockedMark) {
          edits.replace[n] = text;
        }
        continue;
      }
      final t = raw.trim();
      if (t.isEmpty || cur == null || !curKnown) continue;
      (edits.insertAfter[cur] ??= []).add(t);
    }
    return edits;
  }

  /// Ein Delta, das die Änderungen in einem Zug ausführt. Zeichenformate im geänderten Absatz gehen
  /// verloren, Absatzformate (Überschrift, Liste) bleiben, weil der Zeilenumbruch stehen bleibt.
  static Delta docDelta(List<String> paras, DocEdits e) {
    final d = Delta();
    var pos = 0; // Stand im Originaltext
    var start = 0;
    void retainTo(int target) {
      if (target > pos) {
        d.retain(target - pos);
        pos = target;
      }
    }

    for (var i = 0; i < paras.length; i++) {
      final len = paras[i].length;
      final isLast = i == paras.length - 1;
      final inserts = e.insertAfter[i] ?? const <String>[];
      if (e.delete.contains(i) && !isLast) {
        retainTo(start);
        d.delete(len + 1);
        pos = start + len + 1;
        for (final t in inserts) {
          d.insert('$t\n');
        }
      } else {
        final neu = e.delete.contains(i) ? '' : e.replace[i];
        if (neu != null && neu != paras[i]) {
          retainTo(start);
          if (neu.isNotEmpty) d.insert(neu);
          if (len > 0) d.delete(len);
          pos = start + len;
        }
        if (inserts.isNotEmpty && isLast) {
          // Hinter dem Schlussumbruch darf nichts stehen: vor ihm einen Umbruch plus Text einfügen.
          retainTo(start + len);
          for (final t in inserts) {
            d.insert('\n$t');
          }
        } else if (inserts.isNotEmpty) {
          retainTo(start + len + 1);
          for (final t in inserts) {
            d.insert('$t\n');
          }
        }
      }
      start += len + 1;
    }
    return d;
  }

  // ----------------------------------------------------------------- Tabelle

  /// Nutzernachricht: Lage der Tabelle, Auftrag und die Zellen.
  static String sheetRequest(String wish, {required String sheetName, required int col, required int row, required List<List<String>> rows}) =>
      'Auftrag: ${wish.trim()}\n\nBlatt "$sheetName", die Tabelle beginnt in Zelle ${cellName(col, row)}:\n${tsv(rows)}';

  static String tsv(List<List<String>> rows) =>
      rows.map((r) => r.map((c) => c.replaceAll('\t', ' ').replaceAll('\n', ' ')).join('\t')).join('\n');

  /// Auf einen rechteckigen Block (Zeilen × Spalten) bringen; null bei leerer Antwort.
  static List<List<String>>? parseSheet(String answer) {
    final text = answer.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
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
    if (lines.isEmpty) return null;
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
        if (cells.isNotEmpty && cells.every((c) => RegExp(r'^\s*:?-{2,}:?\s*$').hasMatch(c))) continue;
      } else {
        cells = [l];
      }
      rows.add([for (final c in cells) c.trim()]);
      if (rows.length >= 300) break;
    }
    var w = 0;
    for (final r in rows) {
      if (r.length > w) w = r.length;
    }
    if (w > 26) w = 26;
    if (rows.isEmpty || w == 0) return null;
    return [
      for (final r in rows) [for (var c = 0; c < w; c++) c < r.length ? r[c] : ''],
    ];
  }

  /// Schreibt die neue Tabelle ab ([col],[row]) in [wb]: der alte Bereich ([oldH]×[oldW]) wird
  /// geleert, geänderte Zellen werden gesetzt, gleiche bleiben unangetastet (Formate bleiben).
  /// Gibt die geänderten Zellen zurück.
  static List<CellChange> apply(
    Workbook wb,
    int si,
    int col,
    int row,
    int oldH,
    int oldW,
    List<List<String>> rows,
  ) {
    final newH = rows.length;
    final newW = rows.isEmpty ? 0 : rows.first.length;
    final h = oldH > newH ? oldH : newH;
    final w = oldW > newW ? oldW : newW;
    final out = <CellChange>[];
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        final before = wb.rawAt(si, col + x, row + y);
        final after = y < newH && x < newW ? rows[y][x] : '';
        if (before == after) continue;
        wb.setInput(si, col + x, row + y, after);
        out.add(CellChange(col + x, row + y, before, after));
      }
    }
    return out;
  }

  /// Zellen mit Formel, die nach dem Umarbeiten einen Fehler zeigen (und vorher keinen zeigten).
  static List<String> newErrors(Workbook after, int si, List<CellChange> changes) {
    final out = <String>[];
    for (final c in changes) {
      if (!c.after.startsWith('=') || c.after.length < 2) continue;
      final v = after.valueAt(si, c.col, c.row);
      if (v is! SheetError) continue;
      if (c.before == c.after) continue;
      out.add('${c.name} (${c.after}): ${v.code}');
    }
    return out;
  }
}
