import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:saber/data/odf/odf_common.dart';
import 'package:saber/data/sheet/sheet_format.dart';
import 'package:saber/data/sheet/sheet_formula.dart';
import 'package:saber/data/sheet/sheet_image.dart';
import 'package:saber/data/sheet/sheet_model.dart';
import 'package:saber/data/sheet/xlsx_io.dart';
import 'package:xml/xml.dart';

const odsMime = 'application/vnd.oasis.opendocument.spreadsheet';

// Umrechnung: Feder-Bildschirmpunkte ↔ Zentimeter / Punkt (wie beim Excel-Import: 1 Excel-Pixel = 1,5 Feder-Punkte bei 96 dpi).
double _cmToColPx(double cm) => cm / 2.54 * 96 * 1.5;
double _colPxToCm(double px) => px / 1.5 / 96 * 2.54;
double _ptToRowPx(double pt) => pt * 2;
double _rowPxToPt(double px) => px / 2;

// ---------------------------------------------------------------- Formeln

final _stringOrRef = RegExp(
  r'"(?:[^"]|"")*"' // Textkonstante
  r"|(?:(?:'[^']+'|[A-Za-z_À-ɏ][\w.À-ɏ]*)!)?" // Blattname!
  r'\$?[A-Za-z]{1,3}\$?\d+(?::\$?[A-Za-z]{1,3}\$?\d+)?(?![\w(])',
);

/// Feder-/Excel-Formel (englische Namen, Komma) → ODF `of:=…` (eckige Bezüge, Semikolon).
String toOdfFormula(String english) {
  final out = StringBuffer();
  var pos = 0;
  for (final m in _stringOrRef.allMatches(english)) {
    final before = m.start == 0 ? '' : english[m.start - 1];
    final s = m.group(0)!;
    final isString = s.startsWith('"');
    // Funktionsnamen wie LOG10 oder Namensteile sind keine Bezüge
    if (!isString && RegExp(r'[\w.$]').hasMatch(before)) continue;
    out.write(_commaToSemi(english.substring(pos, m.start)));
    if (isString) {
      out.write(s);
    } else {
      out.write(_refToOdf(s));
    }
    pos = m.end;
  }
  out.write(_commaToSemi(english.substring(pos)));
  return 'of:=$out';
}

String _commaToSemi(String s) => s.replaceAll(',', ';');

String _refToOdf(String ref) {
  String? sheet;
  var rest = ref;
  final bang = ref.lastIndexOf('!');
  if (bang >= 0) {
    sheet = ref.substring(0, bang);
    rest = ref.substring(bang + 1);
    if (sheet.startsWith("'")) {
      sheet = sheet.substring(1, sheet.length - 1).replaceAll("''", "'");
    }
  }
  final parts = rest.split(':');
  final head = sheet == null ? '.' : (RegExp(r'^[\w]+$').hasMatch(sheet) ? '\$$sheet.' : "\$'${sheet.replaceAll("'", "''")}'.");
  final tail = parts.length > 1 ? ':.${parts[1].toUpperCase()}' : '';
  return '[$head${parts[0].toUpperCase()}$tail]';
}

final _odfBrackets = RegExp(r'"(?:[^"]|"")*"|\[([^\]]*)\]');

/// ODF-Formel (`of:=SUM([.A1:.B2];1)`) → englische Excel-Schreibweise für den Formelleser. `null`, wenn nicht lesbar.
String? fromOdfFormula(String f) {
  var t = f.trim();
  if (t.startsWith('of:')) {
    t = t.substring(3);
  } else if (t.contains(':=') && !t.startsWith('=')) {
    return null; // fremde Formelsprache (oooc:, msoxl: …)
  }
  if (!t.startsWith('=')) return null;
  t = t.substring(1);
  final out = StringBuffer();
  var pos = 0;
  for (final m in _odfBrackets.allMatches(t)) {
    out.write(_semiToComma(t.substring(pos, m.start)));
    final inner = m.group(1);
    if (inner == null) {
      out.write(m.group(0));
    } else {
      final r = _odfRef(inner);
      if (r == null) return null;
      out.write(r);
    }
    pos = m.end;
  }
  out.write(_semiToComma(t.substring(pos)));
  return out.toString();
}

String _semiToComma(String s) => s.replaceAll(';', ',');

String? _odfRef(String inner) {
  // [$Blatt.A1:.B2] oder [.A1] oder [$'Mein Blatt'.A1:.B2]
  final m = RegExp(r"^(?:\$?('(?:[^']|'')+'|[^.\s:]+))?\.(\$?[A-Za-z]{1,3}\$?\d+)(?::(?:\$?(?:'(?:[^']|'')+'|[^.\s:]+))?\.(\$?[A-Za-z]{1,3}\$?\d+))?$").firstMatch(inner.trim());
  if (m == null) return null;
  var sheet = m.group(1);
  final a = m.group(2)!;
  final b = m.group(3);
  var prefix = '';
  if (sheet != null) {
    if (sheet.startsWith("'")) sheet = sheet.substring(1, sheet.length - 1).replaceAll("''", "'");
    prefix = RegExp(r'^[A-Za-z_][\w]*$').hasMatch(sheet) ? '$sheet!' : "'${sheet.replaceAll("'", "''")}'!";
  }
  return b == null ? '$prefix$a' : '$prefix$a:$b';
}

// ================================================================== Import

/// Liest .ods-Dateien (OpenDocument-Tabelle, LibreOffice/OpenOffice) in eine [Workbook].
abstract class OdsImport {
  static XlsxImportResult parse(Uint8List bytes) {
    final pkg = OdfPackage.open(bytes, kind: 'spreadsheet', label: 'OpenDocument-Tabelle (.ods)');
    try {
      return _OdsReader(pkg).run();
    } on OdfException {
      rethrow;
    } catch (e) {
      throw OdfException('Die Datei ließ sich nicht lesen: $e');
    }
  }
}

class _Sty {
  String? parent;
  String? dataStyle;
  final cell = <String, String>{};
  final text = <String, String>{};
  final para = <String, String>{};
}

class _OdsReader {
  _OdsReader(this.pkg);
  final OdfPackage pkg;
  final notes = <String>[];
  final cellStyles = <String, _Sty>{};
  final colWidths = <String, double>{};
  final rowHeights = <String, double>{};
  final numFmts = <String, NumFmt>{};
  final _resolved = <String, CellStyle>{};
  var _fallbacks = 0;
  var _merged = 0;
  final _graphicStyles = <String, ({String? clip, bool mirror})>{};
  /// Bilder mit ihrer Ankerzelle (null = frei auf dem Blatt).
  final _frames = <(XmlElement, int?, int?)>[];
  final _unsupported = <String>{};

  XlsxImportResult run() {
    final content = pkg.xml('content.xml');
    if (content == null) throw OdfException('content.xml ist nicht lesbar.');
    _loadStyles(pkg.xml('styles.xml'));
    _loadStyles(content);
    final body = odfChild(odfChild(content, 'body'), 'spreadsheet');
    if (body == null) throw OdfException('Die Datei enthält keine Tabelle.');

    final wb = Workbook();
    wb.sheets.clear();
    for (final t in odfChildren(body, 'table')) {
      final raw = odfAttr(t, 'name') ?? 'Tabelle${wb.sheets.length + 1}';
      final name = wb.uniqueSheetName(raw.length > 31 ? raw.substring(0, 31) : raw);
      final sh = Sheet(name);
      wb.sheets.add(sh);
      _frames.clear();
      for (final f in odfChildren(odfChild(t, 'shapes'), 'frame')) {
        _frames.add((f, null, null));
      }
      _readSheet(sh, t);
      _placeImages(sh);
    }
    if (wb.sheets.isEmpty) wb.sheets.add(Sheet('Tabelle1'));
    for (final d in content.descendantElements) {
      final n = d.name.local;
      if (n == 'conditional-formats') _unsupported.add('bedingte Formatierung');
      if (n == 'content-validations') _unsupported.add('Gültigkeitsregeln');
      if (n == 'chart' || (n == 'object' && odfAttr(d, 'href') != null)) _unsupported.add('Diagramme');
      if (n == 'database-ranges') _unsupported.add('Datenbereiche und Filter');
      if (n == 'named-expressions') _unsupported.add('benannte Bereiche');
    }
    if (_unsupported.isNotEmpty) notes.add('Nicht übernommen: ${(_unsupported.toList()..sort()).join(', ')}.');
    if (_fallbacks > 0) notes.add('$_fallbacks Formel(n) ließen sich nicht übernehmen; stattdessen steht der zuletzt berechnete Wert in der Zelle.');
    if (_merged > 0) notes.add('$_merged verbundene Bereiche wurden übernommen.');
    var total = 0, filled = 0;
    for (final sh in wb.sheets) {
      for (final c in sh.cells.values) {
        if (c.raw.isNotEmpty) total++;
        if (c.style.fill != null) filled++;
      }
    }
    final summary = '${wb.sheets.length} Blatt/Blätter, $total Zellen mit Inhalt, $filled Zellen mit Füllfarbe.';
    return XlsxImportResult(wb, notes, summary: summary);
  }

  // ---------------------------------------------------------------- Stile

  void _loadStyles(XmlElement? root) {
    if (root == null) return;
    for (final s in root.descendantElements) {
      if (s.name.local != 'style' || odfAttr(s, 'family') != 'graphic') continue;
      final props = odfChild(s, 'graphic-properties');
      final name = odfAttr(s, 'name');
      if (name != null) _graphicStyles[name] = (clip: odfAttr(props, 'clip'), mirror: odfAttr(props, 'mirror')?.contains('horizontal') ?? false);
    }
    for (final grp in root.childElements) {
      final g = grp.name.local;
      if (g != 'styles' && g != 'automatic-styles') continue;
      for (final s in grp.childElements) {
        final n = s.name.local;
        final name = odfAttr(s, 'name');
        if (name == null) continue;
        switch (n) {
          case 'style':
            final fam = odfAttr(s, 'family');
            if (fam == 'table-column') {
              final w = odfCm(odfAttr(odfChild(s, 'table-column-properties'), 'column-width'));
              if (w != null) colWidths[name] = _cmToColPx(w);
            } else if (fam == 'table-row') {
              final h = odfPt(odfAttr(odfChild(s, 'table-row-properties'), 'row-height'));
              if (h != null) rowHeights[name] = _ptToRowPx(h);
            } else if (fam == 'table-cell') {
              final st = _Sty()
                ..parent = odfAttr(s, 'parent-style-name')
                ..dataStyle = odfAttr(s, 'data-style-name');
              for (final a in odfChild(s, 'table-cell-properties')?.attributes ?? const <XmlAttribute>[]) {
                st.cell[a.name.local] = a.value;
              }
              for (final a in odfChild(s, 'text-properties')?.attributes ?? const <XmlAttribute>[]) {
                st.text[a.name.local] = a.value;
              }
              for (final a in odfChild(s, 'paragraph-properties')?.attributes ?? const <XmlAttribute>[]) {
                st.para[a.name.local] = a.value;
              }
              cellStyles[name] = st;
            }
          case 'number-style' || 'percentage-style' || 'currency-style' || 'date-style':
            numFmts[name] = _numFmt(s);
        }
      }
    }
  }

  NumFmt _numFmt(XmlElement s) {
    final num = odfChild(s, 'number');
    final decimals = (int.tryParse(odfAttr(num, 'decimal-places') ?? '') ?? 2).clamp(0, 10);
    final thousands = odfAttr(num, 'grouping') == 'true';
    switch (s.name.local) {
      case 'percentage-style':
        return NumFmt(FmtKind.percent, decimals: decimals, thousands: thousands);
      case 'currency-style':
        final sym = odfChild(s, 'currency-symbol')?.innerText.trim() ?? '€';
        final code = sheetCurrencies.where((c) => c.symbol == sym || c.code == sym).firstOrNull?.code ?? 'EUR';
        return NumFmt(FmtKind.currency, decimals: decimals, thousands: thousands, currency: code);
      case 'date-style':
        return const NumFmt(FmtKind.date);
      default:
        return NumFmt(FmtKind.number, decimals: decimals, thousands: thousands);
    }
  }

  CellStyle _style(String? name) {
    if (name == null || name.isEmpty) return CellStyle.none;
    return _resolved.putIfAbsent(name, () => _buildStyle(name));
  }

  CellStyle _buildStyle(String name) {
    final cell = <String, String>{}, text = <String, String>{}, para = <String, String>{};
    String? data;
    final chain = <_Sty>[];
    var cur = name;
    var guard = 0;
    while (guard++ < 20) {
      final st = cellStyles[cur];
      if (st == null) break;
      chain.insert(0, st);
      if (st.parent == null) break;
      cur = st.parent!;
    }
    for (final st in chain) {
      cell.addAll(st.cell);
      text.addAll(st.text);
      para.addAll(st.para);
      data = st.dataStyle ?? data;
    }
    var s = CellStyle.none;
    final align = switch (para['text-align']) {
      'start' || 'left' => 1,
      'center' => 2,
      'end' || 'right' => 3,
      _ => 0,
    };
    final auto = cell['text-align-source'] == 'value-type' || para['text-align'] == null;
    final fillS = odfColor(cell['background-color']);
    final colS = odfColor(text['color']);
    final w = text['font-weight'];
    final sz = odfPt(text['font-size']);
    final u = text['text-underline-style'];
    final st = text['text-line-through-style'];
    s = s.copyWith(
      align: auto ? 0 : align,
      bold: w == 'bold' || (int.tryParse(w ?? '') ?? 0) >= 600,
      italic: text['font-style'] == 'italic' || text['font-style'] == 'oblique',
      underline: u == null || u == 'none' ? 0 : (text['text-underline-type'] == 'double' ? 2 : 1),
      strike: st != null && st != 'none',
      wrap: cell['wrap-option'] == 'wrap',
      fill: fillS == null ? null : 0xFF000000 | int.parse(fillS.substring(1), radix: 16),
      color: colS == null || colS == '#000000' ? null : 0xFF000000 | int.parse(colS.substring(1), radix: 16),
      size: sz != null && (sz - 11).abs() > 0.01 ? sz : null,
      fmt: data == null ? null : numFmts[data],
    );
    // Rahmen
    int? borderColor;
    void side(String attr, int shift) {
      final v = cell[attr] ?? cell['border'];
      if (v == null || v == 'none') return;
      final m = RegExp(r'^\s*([\d.]+\w*)\s+(\w+)\s+(#[0-9a-fA-F]{6})').firstMatch(v);
      if (m == null) return;
      final wpt = odfPt(m.group(1)) ?? 0.5;
      final width = wpt < 0.8 ? 1 : (wpt < 1.6 ? 2 : 3);
      s = s.withSide(shift, width);
      borderColor ??= 0xFF000000 | int.parse(m.group(3)!.substring(1), radix: 16);
    }

    side('border-top', CellStyle.top);
    side('border-right', CellStyle.right);
    side('border-bottom', CellStyle.bottom);
    side('border-left', CellStyle.left);
    if (s.border != 0 && borderColor != null && borderColor != 0xFF000000) s = s.copyWith(borderColor: borderColor);
    return s;
  }

  // --------------------------------------------------------------- Blätter

  void _readSheet(Sheet sh, XmlElement table) {
    var col = 0;
    void cols(XmlElement parent) {
      for (final c in parent.childElements) {
        final n = c.name.local;
        if (n == 'table-column') {
          final rep = int.tryParse(odfAttr(c, 'number-columns-repeated') ?? '') ?? 1;
          final w = colWidths[odfAttr(c, 'style-name')];
          for (var i = 0; i < rep && col < maxSheetCols; i++) {
            if (w != null && col < 200) sh.colWidths[col] = w;
            col++;
          }
        } else if (n == 'table-columns' || n == 'table-header-columns' || n == 'table-column-group') {
          cols(c);
        }
      }
    }

    cols(table);
    var row = 0;
    void rows(XmlElement parent) {
      for (final r in parent.childElements) {
        final n = r.name.local;
        if (n == 'table-row') {
          final rep = int.tryParse(odfAttr(r, 'number-rows-repeated') ?? '') ?? 1;
          final isEmpty = !r.childElements.any((c) => c.attributes.any((a) => a.name.local == 'value-type') || odfAttr(c, 'style-name') != null || odfAttr(c, 'formula') != null || odfChild(c, 'frame') != null);
          if (isEmpty) {
            row += rep;
            continue;
          }
          final reps = math.min(rep, 200);
          for (var k = 0; k < reps; k++) {
            _readRow(sh, r, row + k);
          }
          row += rep;
        } else if (n == 'table-row-group' || n == 'table-rows' || n == 'table-header-rows') {
          rows(r);
        }
      }
    }

    rows(table);
  }

  void _readRow(Sheet sh, XmlElement tr, int row) {
    final h = rowHeights[odfAttr(tr, 'style-name')];
    if (h != null) sh.rowHeights[row] = h;
    if (odfAttr(tr, 'visibility') == 'collapse' || odfAttr(tr, 'visibility') == 'filter') sh.hiddenRows.add(row);
    var col = 0;
    for (final tc in tr.childElements) {
      final n = tc.name.local;
      if (n != 'table-cell' && n != 'covered-table-cell') continue;
      final rep = int.tryParse(odfAttr(tc, 'number-columns-repeated') ?? '') ?? 1;
      for (final f in odfChildren(tc, 'frame')) {
        _frames.add((f, col, row));
      }
      if (n == 'covered-table-cell') {
        col += rep;
        continue;
      }
      final hasValue = odfAttr(tc, 'value-type') != null || odfAttr(tc, 'formula') != null;
      final styleName = odfAttr(tc, 'style-name');
      if (!hasValue && (styleName == null || rep > 64 || _style(styleName).isDefault)) {
        col += rep;
        continue;
      }
      final cs = int.tryParse(odfAttr(tc, 'number-columns-spanned') ?? '') ?? 1;
      final rs = int.tryParse(odfAttr(tc, 'number-rows-spanned') ?? '') ?? 1;
      for (var k = 0; k < math.min(rep, 64); k++) {
        final c = col + k;
        if (c >= maxSheetCols) break;
        final raw = hasValue ? _raw(tc) : '';
        final st = _style(styleName);
        // Prozent, Währung und Datum ohne eigenes Zahlenformat aus dem Werttyp ableiten
        var style = st;
        final vt = odfAttr(tc, 'value-type');
        if (style.fmt == null) {
          if (vt == 'percentage') style = style.copyWith(fmt: const NumFmt(FmtKind.percent));
          if (vt == 'date') style = style.copyWith(fmt: const NumFmt(FmtKind.date));
          if (vt == 'currency') {
            final cur = odfAttr(tc, 'currency');
            style = style.copyWith(fmt: NumFmt(FmtKind.currency, currency: sheetCurrencies.any((x) => x.code == cur) ? cur! : 'EUR'));
          }
        }
        if (raw.isNotEmpty || !style.isDefault) {
          sh.cells[Sheet.key(c, row)] = SheetCell(raw, style);
        }
        if ((cs > 1 || rs > 1) && k == 0) {
          sh.merges.add(MergeRange(c, row, math.min(c + cs - 1, maxSheetCols - 1), row + rs - 1));
          _merged++;
        }
      }
      col += rep;
    }
  }

  void _placeImages(Sheet sh) {
    double start(Map<int, double> sizes, int index, double fallback) {
      var v = 0.0;
      for (var i = 0; i < index; i++) {
        v += sizes[i] ?? fallback;
      }
      return v;
    }

    // Länge (cm, mm, in, pt) in Blattpunkte.
    double px(String? v) => (odfPt(v) ?? 0) * 2;
    for (final (frame, col, row) in _frames) {
      final href = odfAttr(odfChild(frame, 'image'), 'href');
      if (href == null) continue;
      final path = href.startsWith('./') ? href.substring(2) : href;
      final bytes = pkg.files[path];
      if (bytes == null || bytes.isEmpty) continue;
      final ext = path.substring(path.lastIndexOf('.') + 1).toLowerCase();
      final w = px(odfAttr(frame, 'width')), h = px(odfAttr(frame, 'height'));
      if (w <= 0 || h <= 0) continue;
      var x = px(odfAttr(frame, 'x')), y = px(odfAttr(frame, 'y')), rot = 0.0;
      final transform = odfAttr(frame, 'transform');
      if (transform != null) {
        // ODF dreht um die linke obere Ecke (gegen den Uhrzeigersinn) und verschiebt danach.
        final turn = double.tryParse(RegExp(r'rotate\s*\(([^)]*)\)').firstMatch(transform)?.group(1)?.trim() ?? '') ?? 0;
        final move = RegExp(r'translate\s*\(\s*(\S+)[\s,]+([^)\s]+)').firstMatch(transform);
        final a = -turn;
        final cx = w / 2 * math.cos(a) - h / 2 * math.sin(a) + px(move?.group(1));
        final cy = w / 2 * math.sin(a) + h / 2 * math.cos(a) + px(move?.group(2));
        x = cx - w / 2;
        y = cy - h / 2;
        rot = a * 180 / math.pi % 360;
      }
      if (col != null) x += start(sh.colWidths, col, 96);
      if (row != null) y += start(sh.rowHeights, row, 30);
      final style = _graphicStyles[odfAttr(frame, 'style-name')];
      final image = SheetImage(bytes: Uint8List.fromList(bytes), ext: RegExp(r'^[a-z0-9]{1,5}$').hasMatch(ext) ? ext : 'bin', x: x, y: y, w: w, h: h, rot: rot, flipH: style?.mirror ?? false);
      final natural = image.naturalCm;
      final clip = RegExp(r'rect\(([^)]*)\)').firstMatch(style?.clip ?? '')?.group(1)?.split(RegExp(r'[,\s]+')).where((e) => e.isNotEmpty).toList();
      if (natural != null && clip != null && clip.length == 4) {
        double part(String v, double full) => ((odfCm(v) ?? 0) / full).clamp(0.0, 0.95).toDouble();
        image
          ..cropT = part(clip[0], natural.$2)
          ..cropR = part(clip[1], natural.$1)
          ..cropB = part(clip[2], natural.$2)
          ..cropL = part(clip[3], natural.$1);
      }
      sh.images.add(image);
    }
  }

  String _cellText(XmlElement tc) {
    final paras = <String>[];
    for (final p in tc.childElements) {
      final n = p.name.local;
      if (n != 'p' && n != 'h') continue;
      final b = StringBuffer();
      void walk(XmlNode node) {
        if (node is XmlText) {
          b.write(node.value);
        } else if (node is XmlElement) {
          switch (node.name.local) {
            case 's':
              b.write(' ' * (int.tryParse(odfAttr(node, 'c') ?? '') ?? 1));
            case 'tab':
              b.write('\t');
            case 'line-break':
              b.write('\n');
            case 'annotation':
              break;
            default:
              node.children.forEach(walk);
          }
        }
      }

      p.children.forEach(walk);
      paras.add(b.toString());
    }
    return paras.join('\n');
  }

  /// Text, der wie eine Eingabe aussähe (Zahl, Formel, …), wird als Text markiert.
  static String _asText(String s) {
    if (s.isEmpty) return s;
    if (s.startsWith('=') || s.startsWith("'") || parseLiteral(s).value is! String) return "'$s";
    return s;
  }

  String _raw(XmlElement tc) {
    final vt = odfAttr(tc, 'value-type');
    final formula = odfAttr(tc, 'formula');
    if (formula != null) {
      final en = fromOdfFormula(formula);
      if (en != null) {
        try {
          final node = swapTextFormatSeparators(FormulaParser.parse(en, english: true));
          if (formulaSupported(node)) return '=${formulaText(node)}';
        } catch (_) {
          // fällt auf den berechneten Wert zurück
        }
      }
      _fallbacks++;
    }
    switch (vt) {
      case 'float' || 'percentage' || 'currency':
        final v = double.tryParse(odfAttr(tc, 'value') ?? '');
        return v == null ? '' : rawNumber(v);
      case 'date':
        final d = DateTime.tryParse(odfAttr(tc, 'date-value') ?? '');
        return d == null ? '' : rawNumber(dateToSerial(d));
      case 'time':
        return _cellText(tc);
      case 'boolean':
        return odfAttr(tc, 'boolean-value') == 'true' ? 'WAHR' : 'FALSCH';
      case 'string':
        final s = odfAttr(tc, 'string-value') ?? _cellText(tc);
        return _asText(s);
      default:
        final t = _cellText(tc);
        return t.isEmpty ? '' : _asText(t);
    }
  }
}

// ================================================================== Export

/// Schreibt eine [Workbook] als .ods.
abstract class OdsExport {
  static Uint8List build(Workbook wb) {
    final w = _OdsWriter(wb);
    final sheets = [for (var i = 0; i < wb.sheets.length; i++) w.sheet(i)];
    final content =
        '$odfXmlHead<office:document-content $odfNs xmlns:calcext="urn:org:documentfoundation:names:experimental:calc:xmlns:calcext:1.0" office:version="1.3">'
        '<office:automatic-styles>${w.autoStyles()}</office:automatic-styles>'
        '<office:body><office:spreadsheet>${sheets.join()}</office:spreadsheet></office:body></office:document-content>';
    final styles =
        '$odfXmlHead<office:document-styles $odfNs office:version="1.3"><office:styles>'
        '<style:default-style style:family="table-cell"><style:text-properties fo:font-family="Arial" fo:font-size="11pt"/></style:default-style>'
        '<style:style style:name="Default" style:family="table-cell"/>'
        '</office:styles></office:document-styles>';
    final parts = <String, List<int>>{
      'content.xml': utf8.encode(content),
      'styles.xml': utf8.encode(styles),
      'meta.xml': utf8.encode(
        '$odfXmlHead<office:document-meta $odfNs office:version="1.3"><office:meta><meta:generator>Feder</meta:generator></office:meta></office:document-meta>',
      ),
    };
    parts.addAll(w.pictures);
    parts['META-INF/manifest.xml'] = utf8.encode(odfManifest(odsMime, parts.keys));
    return OdfPackage.build(odsMime, parts);
  }
}

class _OdsWriter {
  _OdsWriter(this.wb);
  final Workbook wb;
  final _cellStyles = <String, String>{};
  final _cellStyleXml = <String>[];
  final _numStyles = <NumFmt, String>{};
  final _colStyles = <double, String>{};
  final _rowStyles = <double, String>{};
  final _graphicStyles = <String>[];
  final pictures = <String, List<int>>{};

  /// Bilder frei auf dem Blatt, mit Drehung und Zuschnitt.
  String _shapes(int si) {
    final images = wb.sheets[si].images;
    if (images.isEmpty) return '';
    String cm(double px) => '${(px / 2 * 2.54 / 72).toStringAsFixed(4)}cm';
    final b = StringBuffer('<table:shapes>');
    for (var n = 0; n < images.length; n++) {
      final i = images[n];
      final name = 'Pictures/img${si + 1}_${n + 1}.${i.ext}';
      pictures[name] = i.bytes;
      var style = '';
      final natural = i.naturalCm;
      if ((i.cropped && natural != null) || i.flipH) {
        style = 'gr${_graphicStyles.length + 1}';
        String part(double f, double full) => '${(f * full).toStringAsFixed(4)}cm';
        final clip = i.cropped && natural != null ? ' fo:clip="rect(${part(i.cropT, natural.$2)}, ${part(i.cropR, natural.$1)}, ${part(i.cropB, natural.$2)}, ${part(i.cropL, natural.$1)})"' : '';
        _graphicStyles.add('<style:style style:name="$style" style:family="graphic"><style:graphic-properties$clip${i.flipH ? ' style:mirror="horizontal"' : ''}/></style:style>');
      }
      final String place;
      if (i.rot % 360 == 0) {
        place = 'svg:x="${cm(i.x)}" svg:y="${cm(i.y)}"';
      } else {
        final a = i.rot % 360 * math.pi / 180;
        final tx = i.x + i.w / 2 - (i.w / 2 * math.cos(a) - i.h / 2 * math.sin(a));
        final ty = i.y + i.h / 2 - (i.w / 2 * math.sin(a) + i.h / 2 * math.cos(a));
        place = 'draw:transform="rotate (${(-a).toStringAsFixed(6)}) translate (${cm(tx)} ${cm(ty)})"';
      }
      b.write(
        '<draw:frame draw:name="Bild ${n + 1}" draw:z-index="$n"${style.isEmpty ? '' : ' draw:style-name="$style"'} svg:width="${cm(i.w)}" svg:height="${cm(i.h)}" $place>'
        '<draw:image xlink:href="$name" xlink:type="simple" xlink:show="embed" xlink:actuate="onLoad"/></draw:frame>',
      );
    }
    b.write('</table:shapes>');
    return b.toString();
  }

  static String _hex(int argb) => '#${(argb & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';
  static String _n(double v) => v == v.roundToDouble() ? '${v.round()}' : v.toStringAsFixed(3);

  String _numStyle(NumFmt f) => _numStyles.putIfAbsent(f, () => 'N${_numStyles.length + 1}');

  String _colStyle(double px) => _colStyles.putIfAbsent(px, () => 'co${_colStyles.length + 1}');
  String _rowStyle(double px) => _rowStyles.putIfAbsent(px, () => 'ro${_rowStyles.length + 1}');

  String? _cellStyle(CellStyle s) {
    if (s.isDefault) return null;
    final key = jsonEncode(s.toJson());
    final hit = _cellStyles[key];
    if (hit != null) return hit;
    final name = 'ce${_cellStyles.length + 1}';
    _cellStyles[key] = name;
    final f = s.fmt;
    final data = f == null || f.kind == FmtKind.general ? '' : ' style:data-style-name="${_numStyle(f)}"';
    final cellProps = StringBuffer();
    if (s.fill != null) cellProps.write(' fo:background-color="${_hex(s.fill!)}"');
    if (s.wrap) cellProps.write(' fo:wrap-option="wrap"');
    if (s.border != 0) {
      final color = _hex(s.borderColor ?? s.color ?? 0xFF000000);
      String b(int shift, String attr) {
        final w = s.side(shift);
        if (w == 0) return '';
        final pt = switch (w) { 1 => '0.5pt', 2 => '1.5pt', _ => '2.5pt' };
        return ' fo:border-$attr="$pt solid $color"';
      }

      cellProps
        ..write(b(CellStyle.top, 'top'))
        ..write(b(CellStyle.right, 'right'))
        ..write(b(CellStyle.bottom, 'bottom'))
        ..write(b(CellStyle.left, 'left'));
    }
    final text = StringBuffer();
    if (s.bold) text.write(' fo:font-weight="bold"');
    if (s.italic) text.write(' fo:font-style="italic"');
    if (s.underline > 0) {
      text.write(' style:text-underline-style="solid" style:text-underline-width="auto" style:text-underline-color="font-color"');
      if (s.underline == 2) text.write(' style:text-underline-type="double"');
    }
    if (s.strike) text.write(' style:text-line-through-style="solid"');
    if (s.size != null) text.write(' fo:font-size="${_n(s.size!)}pt"');
    if (s.color != null) text.write(' fo:color="${_hex(s.color!)}"');
    if (s.font != null) text.write(' fo:font-family="${odfEsc(s.font!)}"');
    final align = switch (s.align) { 1 => 'start', 2 => 'center', 3 => 'end', _ => '' };
    _cellStyleXml.add(
      '<style:style style:name="$name" style:family="table-cell" style:parent-style-name="Default"$data>'
      '${cellProps.isEmpty ? '' : '<style:table-cell-properties$cellProps/>'}'
      '${align.isEmpty ? '' : '<style:paragraph-properties fo:text-align="$align"/>'}'
      '${text.isEmpty ? '' : '<style:text-properties$text/>'}'
      '</style:style>',
    );
    return name;
  }

  String _numberXml(NumFmt f, String name) {
    final digits = '<number:number number:decimal-places="${f.decimals}" number:min-integer-digits="1"${f.thousands ? ' number:grouping="true"' : ''}/>';
    switch (f.kind) {
      case FmtKind.percent:
        return '<number:percentage-style style:name="$name">$digits<number:text>%</number:text></number:percentage-style>';
      case FmtKind.currency:
        final c = currencyOf(f.currency);
        return '<number:currency-style style:name="$name">$digits<number:text> </number:text><number:currency-symbol>${odfEsc(c.symbol)}</number:currency-symbol></number:currency-style>';
      case FmtKind.date:
        return '<number:date-style style:name="$name"><number:day number:style="long"/><number:text>.</number:text><number:month number:style="long"/><number:text>.</number:text><number:year number:style="long"/></number:date-style>';
      default:
        return '<number:number-style style:name="$name">$digits</number:number-style>';
    }
  }

  String autoStyles() {
    final b = StringBuffer();
    for (final e in _numStyles.entries) {
      b.write(_numberXml(e.key, e.value));
    }
    for (final e in _colStyles.entries) {
      b.write('<style:style style:name="${e.value}" style:family="table-column"><style:table-column-properties style:column-width="${_n(_colPxToCm(e.key))}cm"/></style:style>');
    }
    for (final e in _rowStyles.entries) {
      b.write('<style:style style:name="${e.value}" style:family="table-row"><style:table-row-properties style:row-height="${_n(_rowPxToPt(e.key))}pt" style:use-optimal-row-height="false"/></style:style>');
    }
    b.writeAll(_cellStyleXml);
    b.writeAll(_graphicStyles);
    return b.toString();
  }

  String sheet(int si) {
    final sh = wb.sheets[si];
    final b = StringBuffer('<table:table table:name="${odfEsc(sh.name)}"');
    if (sh.protected) b.write(' table:protected="true"');
    b.write('>');
    b.write(_shapes(si));
    final maxCol = sh.maxCol;
    final maxRow = sh.maxRow;
    final hidden = wb.hiddenRowSet(si);
    if (maxCol < 0 && maxRow < 0 && sh.colWidths.isEmpty) {
      b.write('<table:table-column table:default-cell-style-name="Default"/><table:table-row><table:table-cell/></table:table-row></table:table>');
      return b.toString();
    }
    final lastCol = math.max(maxCol, sh.colWidths.keys.fold<int>(-1, math.max));
    for (var c = 0; c <= lastCol; c++) {
      final w = sh.colWidths[c];
      b.write('<table:table-column${w == null ? '' : ' table:style-name="${_colStyle(w)}"'} table:default-cell-style-name="Default"/>');
    }
    // Verbundene Bereiche: Hauptzelle → Ausdehnung; übrige Zellen → verdeckt
    final master = <int, MergeRange>{};
    final covered = <int>{};
    for (final m in sh.merges) {
      master[Sheet.key(m.c1, m.r1)] = m;
      for (var r = m.r1; r <= m.r2; r++) {
        for (var c = m.c1; c <= m.c2; c++) {
          if (r != m.r1 || c != m.c1) covered.add(Sheet.key(c, r));
        }
      }
    }
    final lastRow = math.max(maxRow, sh.merges.fold<int>(-1, (a, m) => math.max(a, m.r2)));
    var gapRows = 0;
    void flushGap() {
      if (gapRows > 0) {
        b.write('<table:table-row${gapRows > 1 ? ' table:number-rows-repeated="$gapRows"' : ''}><table:table-cell table:number-columns-repeated="${lastCol + 1}"/></table:table-row>');
        gapRows = 0;
      }
    }

    for (var r = 0; r <= lastRow; r++) {
      final keys = <int>[
        for (var c = 0; c <= lastCol; c++)
          if (sh.cells.containsKey(Sheet.key(c, r)) || covered.contains(Sheet.key(c, r)) || master.containsKey(Sheet.key(c, r))) c,
      ];
      final h = sh.rowHeights[r];
      if (keys.isEmpty && h == null && !hidden.contains(r)) {
        gapRows++;
        continue;
      }
      flushGap();
      b.write('<table:table-row');
      if (h != null) b.write(' table:style-name="${_rowStyle(h)}"');
      if (hidden.contains(r)) b.write(' table:visibility="collapse"');
      b.write('>');
      var c = 0;
      for (final k in keys) {
        if (k > c) {
          b.write('<table:table-cell${k - c > 1 ? ' table:number-columns-repeated="${k - c}"' : ''}/>');
        }
        final key = Sheet.key(k, r);
        if (covered.contains(key)) {
          b.write('<table:covered-table-cell/>');
        } else {
          b.write(_cell(si, sh, k, r, master[key]));
        }
        c = k + 1;
      }
      if (c <= lastCol) {
        b.write('<table:table-cell${lastCol + 1 - c > 1 ? ' table:number-columns-repeated="${lastCol + 1 - c}"' : ''}/>');
      }
      b.write('</table:table-row>');
    }
    flushGap();
    b.write('</table:table>');
    return b.toString();
  }

  String _cell(int si, Sheet sh, int c, int r, MergeRange? m) {
    final cell = sh.at(c, r) ?? SheetCell('');
    final style = _cellStyle(cell.style);
    final attrs = StringBuffer();
    if (style != null) attrs.write(' table:style-name="$style"');
    if (m != null) {
      final cs = m.c2 - m.c1 + 1, rs = m.r2 - m.r1 + 1;
      if (cs > 1) attrs.write(' table:number-columns-spanned="$cs"');
      if (rs > 1) attrs.write(' table:number-rows-spanned="$rs"');
    }
    if (cell.raw.isEmpty) return '<table:table-cell$attrs/>';
    final p = cell.parsed;
    final fmt = cell.style.fmt ?? parseLiteral(cell.raw).fmt ?? NumFmt.general;
    final shown = wb.displayAt(si, c, r);
    String paras(String t) => t.split('\n').map((l) => '<text:p>${odfText(l)}</text:p>').join();
    Object? value;
    String? formula;
    if (p.formula != null) {
      value = wb.valueAt(si, c, r);
      formula = toOdfFormula(formulaText(swapTextFormatSeparators(p.formula!), english: true));
    } else if (p.error != null) {
      value = cell.raw;
    } else {
      value = p.value;
    }
    final f = formula == null ? '' : ' table:formula="${odfEsc(formula)}"';
    if (value is SheetError) {
      return '<table:table-cell$attrs$f office:value-type="string" office:string-value="" calcext:value-type="error"><text:p>${odfText(value.code)}</text:p></table:table-cell>';
    }
    if (value is bool) {
      return '<table:table-cell$attrs$f office:value-type="boolean" office:boolean-value="$value" calcext:value-type="boolean">${paras(shown)}</table:table-cell>';
    }
    if (value is num) {
      final v = value.toDouble();
      final lit = v == v.roundToDouble() && v.abs() < 1e15 ? '${v.toInt()}' : '$v';
      if (fmt.kind == FmtKind.percent) {
        return '<table:table-cell$attrs$f office:value-type="percentage" office:value="$lit" calcext:value-type="percentage">${paras(shown)}</table:table-cell>';
      }
      if (fmt.kind == FmtKind.currency) {
        return '<table:table-cell$attrs$f office:value-type="currency" office:currency="${fmt.currency}" office:value="$lit" calcext:value-type="currency">${paras(shown)}</table:table-cell>';
      }
      if (fmt.kind == FmtKind.date && v >= 0 && v <= 2958465) {
        final d = serialToDate(v);
        String two(int n) => n.toString().padLeft(2, '0');
        return '<table:table-cell$attrs$f office:value-type="date" office:date-value="${d.year.toString().padLeft(4, '0')}-${two(d.month)}-${two(d.day)}" calcext:value-type="date">${paras(shown)}</table:table-cell>';
      }
      return '<table:table-cell$attrs$f office:value-type="float" office:value="$lit" calcext:value-type="float">${paras(shown)}</table:table-cell>';
    }
    if (value == null) return '<table:table-cell$attrs$f/>';
    return '<table:table-cell$attrs$f office:value-type="string" calcext:value-type="string">${paras('$value')}</table:table-cell>';
  }
}
