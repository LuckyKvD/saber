import 'dart:convert';

import 'package:saber/data/documents.dart';
import 'package:saber/data/pptx/pptx_model.dart';
import 'package:saber/data/pptx/pres_codec.dart';
import 'package:saber/data/pptx/pres_ops.dart';
import 'package:saber/data/sheet/sheet_model.dart';

/// Verweis eines Folienobjekts auf ein Feder-Dokument oder eine -Tabelle.
class PresLink {
  const PresLink({required this.sheet, required this.source, required this.name, this.tab = '', this.range = '', this.parts = const [], this.folder = ''});

  /// Ordner der Quelle, nur für die Auswahl (wird nicht gespeichert).
  final String folder;

  /// Tabelle statt Dokument.
  final bool sheet;

  /// `file:/…` (Pfad ohne Endung) oder `ablage:<Kennung>`.
  final String source;
  final String name;

  /// Blatt und Zellbereich (`A1:D8`) der Tabelle; leer = aktives Blatt, belegter Bereich.
  final String tab;
  final String range;

  /// Gewählte Absätze eines Dokuments als (Stelle, Text); leer = alle.
  final List<(int, String)> parts;

  String encode() => jsonEncode({'k': sheet ? 'sheet' : 'doc', 'src': source, 'n': name, if (tab.isNotEmpty) 'sh': tab, if (range.isNotEmpty) 'r': range, if (parts.isNotEmpty) 'p': [for (final (i, t) in parts) [i, t]]});

  static PresLink? decode(String s) {
    if (s.isEmpty) return null;
    try {
      final j = jsonDecode(s) as Map<String, dynamic>;
      return PresLink(sheet: j['k'] == 'sheet', source: j['src'] as String, name: j['n'] as String, tab: j['sh'] as String? ?? '', range: j['r'] as String? ?? '', parts: [for (final p in j['p'] as List? ?? const []) ((p as List)[0] as int, p[1] as String)]);
    } catch (_) {
      return null;
    }
  }
}

/// Woher verknüpfte Inhalte kommen.
abstract class PresSources {
  /// Alle Dokumente bzw. Tabellen zur Auswahl.
  Future<List<PresLink>> list({required bool sheet});

  /// Inhalt der Quelle (JSON) oder `null`, wenn es sie nicht mehr gibt.
  Future<String?> read(PresLink link);
}

abstract class PresLinks {
  static const maxRows = 30;
  static const maxCols = 12;

  /// Absätze eines Dokuments. Größe und Farbe kommen später vom Folienobjekt;
  /// Überschriften werden hier als 1,4-fach vermerkt.
  static List<PptxPara> docParas(FederDoc doc) {
    final out = <PptxPara>[];
    var runs = <PptxRun>[];
    for (final op in doc.delta) {
      if (op is! Map) continue;
      final insert = op['insert'];
      // Bilder, Tabellen und andere eingebettete Dinge bleiben im Dokument.
      if (insert is! String) continue;
      final a = op['attributes'] as Map? ?? const {};
      final parts = insert.split('\n');
      for (var i = 0; i < parts.length; i++) {
        if (parts[i].isNotEmpty) {
          runs.add(PptxRun(parts[i], size: 1, bold: a['bold'] == true, italic: a['italic'] == true, underline: a['underline'] == true));
        }
        if (i == parts.length - 1) continue;
        // Die Attribute des Zeilenendes gelten für den ganzen Absatz.
        final header = a['header'] is int;
        final list = a['list'] as String?;
        if (header) runs = [for (final r in runs) r.copyWith(bold: true, size: 1.4)];
        out.add(
          PptxPara(
            runs.isEmpty ? const [PptxRun('', size: 1)] : runs,
            align: switch (a['align']) { 'center' => 1, 'right' => 2, 'justify' => 3, _ => 0 },
            bullet: list == null ? null : (list == 'ordered' ? '1.' : '•'),
            level: (a['indent'] as int? ?? 0).clamp(0, 8),
          ),
        );
        runs = [];
      }
    }
    while (out.isNotEmpty && out.last.text.trim().isEmpty) {
      out.removeLast();
    }
    return PresOps.renumber(out);
  }

  /// Findet die gewählten Absätze im neuen Stand wieder: zuerst am Text, sonst
  /// (Absatz geändert) an der Stelle relativ zum vorigen Fund.
  static List<int> matchParts(List<String> texts, List<(int, String)> parts) {
    final out = <int>[];
    var shift = 0;
    for (final (at, text) in parts) {
      int? best;
      for (var i = 0; i < texts.length; i++) {
        if (texts[i] != text || out.contains(i)) continue;
        if (best == null || (i - at - shift).abs() < (best - at - shift).abs()) best = i;
      }
      final i = best ?? at + shift;
      if (i < 0 || i >= texts.length || out.contains(i)) continue;
      if (best != null) shift = i - at;
      out.add(i);
    }
    return out..sort();
  }

  static int _column(String letters) => letters.toUpperCase().codeUnits.fold(0, (a, c) => a * 26 + c - 64) - 1;

  /// `A1:D8` → Spalten und Zeilen ab 0; `null`, wenn unverständlich.
  static ({int c1, int r1, int c2, int r2})? parseRange(String s) {
    final m = RegExp(r'^\s*([A-Za-z]{1,3})(\d{1,6})\s*:\s*([A-Za-z]{1,3})(\d{1,6})\s*$').firstMatch(s);
    if (m == null) return null;
    final a = _column(m[1]!), b = int.parse(m[2]!) - 1, c = _column(m[3]!), d = int.parse(m[4]!) - 1;
    if (b < 0 || d < 0) return null;
    return (c1: a < c ? a : c, r1: b < d ? b : d, c2: a < c ? c : a, r2: b < d ? d : b);
  }

  /// Angezeigte Werte des Bereichs; `null`, wenn das Blatt fehlt oder leer ist.
  static List<List<(String, bool)>>? sheetValues(Workbook wb, {String tab = '', String range = ''}) {
    final si = tab.isEmpty ? wb.active.clamp(0, wb.sheets.length - 1) : wb.sheets.indexWhere((s) => s.name == tab);
    if (si < 0) return null;
    var area = parseRange(range);
    if (area == null) {
      final used = [for (final e in wb.sheets[si].cells.entries) if (e.value.raw.isNotEmpty) e.key];
      if (used.isEmpty) return null;
      final cols = used.map(Sheet.colOf), rows = used.map(Sheet.rowOf);
      int least(Iterable<int> l) => l.reduce((a, b) => a < b ? a : b);
      int most(Iterable<int> l) => l.reduce((a, b) => a > b ? a : b);
      area = (c1: least(cols), r1: least(rows), c2: most(cols), r2: most(rows));
    }
    return [
      for (var r = area.r1; r <= area.r2 && r < area.r1 + maxRows; r++)
        [for (var c = area.c1; c <= area.c2 && c < area.c1 + maxCols; c++) (wb.displayAt(si, c, r), wb.valueAt(si, c, r) is num)],
    ];
  }

  /// Übernimmt den Stand der Quelle. Lage, Schriftgröße, Farbe und Schriftart
  /// des Objekts bleiben. `null`, wenn die Quelle nichts Brauchbares liefert.
  static PptxShape? apply(PptxShape shape, PresLink link, String content) {
    if (!link.sheet) {
      final base = shape.paras.isEmpty || shape.paras.first.runs.isEmpty ? const PptxRun('') : shape.paras.first.runs.first;
      // Die erste Zeile kann eine vergrößerte Überschrift sein.
      final size = shape.paras.isEmpty ? base.size : shape.paras.map((p) => p.runs.isEmpty ? base.size : p.runs.first.size).reduce((a, b) => a < b ? a : b);
      var paras = docParas(FederDoc.fromJsonString(content));
      String? anchors;
      if (link.parts.isNotEmpty) {
        final at = matchParts([for (final p in paras) p.text], link.parts);
        if (at.isEmpty) return null;
        // Die Fundstellen merken, damit spätere Änderungen mitwandern.
        anchors = PresLink(sheet: false, source: link.source, name: link.name, parts: [for (final i in at) (i, paras[i].text)]).encode();
        paras = PresOps.renumber([for (final i in at) paras[i]]);
      }
      return shape.copyWith(
        link: anchors,
        paras: [
          for (final p in paras)
            PptxPara(
              [for (final r in p.runs) r.copyWith(size: size * r.size, color: base.color, font: base.font)],
              align: p.align,
              bullet: p.bullet,
              level: p.level,
            ),
        ],
      );
    }
    final values = sheetValues(Workbook.fromJsonString(content), tab: link.tab, range: link.range);
    if (values == null) return null;
    final old = shape.table;
    final first = old == null || old.rows.isEmpty ? null : old.rows.last.cells.firstOrNull?.paras.firstOrNull?.runs.firstOrNull;
    final base = first ?? const PptxRun('', size: 14);
    final cols = values.first.length;
    final same = old != null && old.colWidths.length == cols && old.rows.length == values.length;
    final rowHeight = old != null && old.rows.isNotEmpty ? old.rows.first.height : 30.0;
    final table = PptxTable(
      same ? old.colWidths : List.filled(cols, shape.w / cols),
      [
        for (var r = 0; r < values.length; r++)
          PptxRow(same ? old.rows[r].height : rowHeight, [
            for (final (c, (text, number)) in values[r].indexed)
              PptxCell(
                [PptxPara([base.copyWith(text: text, bold: r == 0)], align: number ? 2 : 0)],
                // Eine gewählte Gestaltung bleibt beim Aktualisieren erhalten.
                fill: same && c < old.rows[r].cells.length ? old.rows[r].cells[c].fill : (r == 0 ? 0xFFD6E4F5 : null),
              ),
          ]),
      ],
    );
    return shape.copyWith(table: table, h: table.rows.fold<double>(0, (a, r) => a + r.height));
  }

  static String _print(PptxShape s) => PresCodec.encode(PptxDeck(width: 1, height: 1, slides: [PptxSlide(shapes: [s])]));

  /// Holt für alle verknüpften Objekte den aktuellen Stand. Fehlt eine Quelle,
  /// bleibt der letzte Stand stehen; ihr Name steht in `missing`.
  static Future<({List<PptxSlide> slides, PptxSlide? master, bool changed, List<String> missing})> refresh(PptxDeck deck, PresSources sources) async {
    final cache = <String, String?>{};
    final missing = <String>{};
    var changed = false;
    Future<PptxSlide> slide(PptxSlide s) async {
      var touched = false;
      final shapes = List.of(s.shapes);
      for (var i = 0; i < shapes.length; i++) {
        final link = PresLink.decode(shapes[i].link);
        if (link == null) continue;
        PptxShape? next;
        try {
          final key = '${link.sheet}|${link.source}';
          if (!cache.containsKey(key)) cache[key] = await sources.read(link);
          final content = cache[key];
          if (content != null) next = apply(shapes[i], link, content);
        } catch (_) {
          next = null;
        }
        if (next == null) {
          missing.add(link.name);
        } else if (_print(next) != _print(shapes[i])) {
          shapes[i] = next;
          touched = true;
        }
      }
      if (!touched) return s;
      changed = true;
      return s.copyWith(shapes: shapes);
    }

    final slides = [for (final s in deck.slides) await slide(s)];
    final master = deck.master == null ? null : await slide(deck.master!);
    return (slides: slides, master: master, changed: changed, missing: missing.toList());
  }
}
