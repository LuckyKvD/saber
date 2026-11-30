import 'package:saber/data/sheet/sheet_formula.dart' show maxSheetCols;
import 'package:saber/data/sheet/sheet_model.dart';
import 'package:saber/data/spell_check.dart';

/// Ein Rechtschreibfund in einer Tabellenzelle.
class SpellHit {
  const SpellHit(this.col, this.row, this.issue);
  final int col, row;
  final SpellIssue issue;
}

typedef SpellChecker = Future<List<SpellIssue>> Function(String text);

/// Ob [raw] als Text geprüft werden soll (keine Formel, keine Zahl, kein Datum).
bool isSpellText(String raw) {
  if (raw.isEmpty || raw.startsWith('=')) return false;
  final t = raw.trim();
  if (t.isEmpty) return false;
  if (!RegExp(r'\p{L}', unicode: true).hasMatch(t)) return false;
  return true;
}

/// Prüft alle Textzellen im Bereich ([range]) oder im ganzen Blatt.
/// Gesperrte Zellen (Blattschutz) werden übersprungen und in [skippedLocked] gezählt.
Future<List<SpellHit>> scanSheet(
  Workbook wb,
  int si, {
  ({int c1, int r1, int c2, int r2})? range,
  required SpellChecker check,
  Set<String> ignore = const {},
  void Function(int skippedLocked)? onSkipped,
}) async {
  final sh = wb.sheets[si];
  final keys = sh.cells.keys.toList()..sort();
  final out = <SpellHit>[];
  var skipped = 0;
  for (final k in keys) {
    final col = k % maxSheetCols, row = k ~/ maxSheetCols;
    if (range != null && (col < range.c1 || col > range.c2 || row < range.r1 || row > range.r2)) continue;
    final raw = sh.cells[k]!.raw;
    if (!isSpellText(raw)) continue;
    final issues = await check(raw);
    final real = [for (final i in issues) if (!ignore.contains(i.word)) i];
    if (real.isEmpty) continue;
    if (wb.isLocked(si, col, row)) {
      skipped++;
      continue;
    }
    for (final i in real) {
      out.add(SpellHit(col, row, i));
    }
  }
  onSkipped?.call(skipped);
  return out;
}

/// Ersetzt den Fund durch [replacement]. `false`, wenn die Zelle sich inzwischen geändert hat
/// oder gesperrt ist.
bool replaceHit(Workbook wb, int si, SpellHit h, String replacement) {
  final raw = wb.rawAt(si, h.col, h.row);
  final s = h.issue.start, e = s + h.issue.length;
  if (e > raw.length || raw.substring(s, e) != h.issue.word) return false;
  if (wb.isLocked(si, h.col, h.row)) return false;
  wb.setInput(si, h.col, h.row, raw.replaceRange(s, e, replacement));
  return true;
}
