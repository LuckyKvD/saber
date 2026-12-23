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

  /// Text eines Feldes zum Bearbeiten: je Ebene zwei Leerzeichen davor.
  static String editText(List<PptxPara> paras) => paras.map((p) => '${'  ' * p.level}${p.text}').join('\n');

  /// Aus dem bearbeiteten Text wieder Absätze. Unveränderte Zeilen behalten
  /// ihre Formatierung, neue übernehmen die der Zeile an derselben Stelle.
  static List<PptxPara> applyText(List<PptxPara> old, String text) {
    final lines = text.split('\n');
    final out = <PptxPara>[];
    for (var n = 0; n < lines.length; n++) {
      var line = lines[n];
      var level = 0;
      while (line.startsWith('  ') && level < 8) {
        line = line.substring(2);
        level++;
      }
      final from = old.isEmpty ? null : old[n < old.length ? n : old.length - 1];
      if (from != null && n < old.length && from.text == line && from.level == level) {
        out.add(from);
        continue;
      }
      final r = from == null || from.runs.isEmpty ? const PptxRun('') : from.runs.first;
      out.add(
        PptxPara(
          [PptxRun(line, bold: r.bold, italic: r.italic, underline: r.underline, size: r.size, color: r.color)],
          align: from?.align ?? 0,
          // Eine neu ein- oder ausgerückte Nummer zählt auf ihrer Ebene neu.
          bullet: from != null && from.level != level && isNumbered(from) ? '1.' : from?.bullet,
          level: level,
        ),
      );
    }
    return renumber(out);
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
  static PptxTable scaleTable(PptxTable t, double fx, double fy) => PptxTable(
    [for (final w in t.colWidths) w * fx],
    [for (final r in t.rows) PptxRow(r.height * fy, r.cells)],
  );
}
