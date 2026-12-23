import 'package:flutter/painting.dart';
import 'package:saber/data/pptx/pptx_model.dart';

/// Rechnen an Absätzen und Tabellen, ohne Oberfläche.
abstract class PresOps {
  static final _number = RegExp(r'^(\d+)\.$');

  static bool isNumbered(PptxPara p) => p.bullet != null && _number.hasMatch(p.bullet!);
  static bool isBulleted(PptxPara p) => p.bullet != null && !isNumbered(p);

  static PptxPara _para(PptxPara p, {String? bullet, int? level}) => PptxPara(p.runs, align: p.align, bullet: bullet, level: level ?? p.level);

  /// Zählt nummerierte Absätze je Ebene durch. Die erste Nummer einer Liste bleibt.
  static List<PptxPara> renumber(List<PptxPara> paras) {
    final count = <int, int>{};
    return [
      for (final p in paras)
        () {
          count.removeWhere((level, _) => level > p.level);
          if (!isNumbered(p)) {
            count.remove(p.level);
            return p;
          }
          final last = count[p.level];
          final n = last == null ? int.parse(_number.firstMatch(p.bullet!)!.group(1)!) : last + 1;
          count[p.level] = n;
          return _para(p, bullet: '$n.');
        }(),
    ];
  }

  /// Aufzählungspunkte für alle Absätze, bei erneutem Aufruf wieder weg.
  static List<PptxPara> toggleBullets(List<PptxPara> paras) {
    final off = paras.every(isBulleted);
    return [for (final p in paras) _para(p, bullet: off ? null : '•')];
  }

  static List<PptxPara> toggleNumbers(List<PptxPara> paras) {
    final off = paras.every(isNumbered);
    return renumber([for (final p in paras) _para(p, bullet: off ? null : '1.')]);
  }

  /// Neue Tabelle mit hervorgehobener Kopfzeile.
  static PptxShape table(int rows, int cols, {required double slideWidth, required double slideHeight}) {
    final w = slideWidth * 0.8;
    const rowHeight = 36.0;
    final h = rows * rowHeight;
    return PptxShape(
      kind: PptxKind.table,
      x: (slideWidth - w) / 2,
      y: h < slideHeight * 0.7 ? (slideHeight - h) / 2 : slideHeight * 0.15,
      w: w,
      h: h,
      table: PptxTable(
        List.filled(cols, w / cols),
        [
          for (var r = 0; r < rows; r++)
            PptxRow(rowHeight, [
              for (var c = 0; c < cols; c++) PptxCell([PptxPara([PptxRun('', bold: r == 0)])], fill: r == 0 ? 0xFFD6E4F5 : null),
            ]),
        ],
      ),
    );
  }

  static bool hasMergedCells(PptxTable t) => t.rows.any((r) => r.cells.any((c) => c.skip || c.span > 1));

  /// Tabelle auf eine neue Größe strecken.
  static double _rowNeed(List<double> widths, PptxRow row) {
    var need = 0.0, col = 0;
    for (final c in row.cells) {
      final span = c.span < 1 ? 1 : c.span;
      if (!c.skip) {
        var w = 0.0;
        for (var k = col; k < col + span && k < widths.length; k++) {
          w += widths[k];
        }
        var h = 0.0;
        for (final p in c.paras) {
          final text = TextPainter(
            text: TextSpan(children: [for (final r in p.runs) TextSpan(text: r.text.isEmpty ? ' ' : r.text, style: TextStyle(fontSize: r.size, height: 1.2, fontFamily: r.font, fontWeight: r.bold ? FontWeight.bold : FontWeight.normal))]),
            textDirection: TextDirection.ltr,
          )..layout(maxWidth: (w - 10).clamp(1.0, double.infinity));
          h += text.height;
          text.dispose();
        }
        if (h + 6 > need) need = h + 6;
      }
      col++;
    }
    return need;
  }

  /// [next] mit passender Höhe: Luft, die die Zeile [old] zusätzlich hatte, bleibt.
  static PptxRow rowFor(List<double> widths, PptxRow old, PptxRow next) {
    final spare = old.height - _rowNeed(widths, old);
    return PptxRow(_rowNeed(widths, next) + (spare > 0 ? spare : 0), next.cells);
  }

  /// Hält ein Objekt auf dem Blatt: nie größer und nie darüber hinaus.
  static PptxShape fit(PptxShape s, double width, double height) {
    final w = s.w > width ? width : s.w, h = s.h > height ? height : s.h;
    final x = s.x.clamp(0.0, width - w), y = s.y.clamp(0.0, height - h);
    if (w == s.w && h == s.h && x == s.x && y == s.y) return s;
    final t = s.table;
    return s.copyWith(x: x, y: y, w: w, h: h, table: t == null || (w == s.w && h == s.h) ? null : scaleTable(t, w / s.w, h / s.h));
  }

  /// Gestaltungen: Name, Kopfzeile, ungerade und gerade Zeile (bzw. Spalte), spaltenweise.
  static const tableStyles = <String, ({String label, int head, int odd, int even, bool columns})>{
    'grey': (label: 'Zeilen grau / weiß', head: 0xFFBFBFBF, odd: 0xFFE7E6E6, even: 0xFFFFFFFF, columns: false),
    'blue': (label: 'Zeilen blau / weiß', head: 0xFF9DC3E6, odd: 0xFFDEEBF7, even: 0xFFFFFFFF, columns: false),
    'green': (label: 'Zeilen grün / weiß', head: 0xFFA9D18E, odd: 0xFFE2F0D9, even: 0xFFFFFFFF, columns: false),
    'orange': (label: 'Zeilen orange / weiß', head: 0xFFF4B183, odd: 0xFFFBE5D6, even: 0xFFFFFFFF, columns: false),
    'cols': (label: 'Spalten grau / weiß', head: 0xFFBFBFBF, odd: 0xFFE7E6E6, even: 0xFFFFFFFF, columns: true),
    'plain': (label: 'Alles weiß', head: 0xFFFFFFFF, odd: 0xFFFFFFFF, even: 0xFFFFFFFF, columns: false),
  };

  /// Färbt die Zellen nach [style]; die erste Zeile ist die Kopfzeile.
  static PptxTable styleTable(PptxTable t, String style) {
    final s = tableStyles[style]!;
    return PptxTable(t.colWidths, [
      for (var r = 0; r < t.rows.length; r++)
        PptxRow(t.rows[r].height, [
          for (var c = 0; c < t.rows[r].cells.length; c++)
            PptxCell(
              t.rows[r].cells[c].paras,
              fill: r == 0 ? s.head : ((s.columns ? c : r - 1).isEven ? s.odd : s.even),
              span: t.rows[r].cells[c].span,
              skip: t.rows[r].cells[c].skip,
            ),
        ]),
    ]);
  }

  static PptxTable scaleTable(PptxTable t, double fx, double fy) => PptxTable(
    [for (final w in t.colWidths) w * fx],
    [for (final r in t.rows) PptxRow(r.height * fy, r.cells)],
  );
}
