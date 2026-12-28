import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:saber/data/odf/odf_common.dart';
import 'package:saber/data/odf/ods_features.dart';
import 'package:saber/data/sheet/sheet_cond.dart';
import 'package:saber/data/sheet/sheet_filter.dart';
import 'package:saber/data/sheet/sheet_validation.dart';
import 'package:saber/data/sheet/sheet_format.dart';
import 'package:saber/data/sheet/sheet_formula.dart';
import 'package:saber/data/sheet/sheet_image.dart';
import 'package:saber/data/sheet/sheet_model.dart';
import 'package:saber/data/sheet/sheet_pivot.dart';
import 'package:saber/data/sheet/sheet_page.dart';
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
  final rowBreakStyles = <String>{};
  final colBreakStyles = <String>{};
  final validationRules = <String, DataValidation>{};
  /// Zellstreifen je Gültigkeitsregel des Blatts, das gerade gelesen wird.
  final _validationRuns = <String, List<OdsRange>>{};
  final _filterRows = <Sheet, Set<int>>{};
  var _condSkipped = 0, _chartsSkipped = 0, _lockedByPassword = 0;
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
    _loadPages(pkg.xml('styles.xml'));
    _loadPages(content);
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
      _readPage(sh, t);
      for (final f in odfChildren(odfChild(t, 'shapes'), 'frame')) {
        _frames.add((f, null, null));
      }
      if (odfAttr(t, 'protected') == 'true') {
        sh.protected = true;
        final key = odfAttr(t, 'protection-key');
        if (key != null) {
          final bytes = base64Decode(key);
          if (bytes.length == 2) {
            sh.protectHash = ((bytes[0] << 8) | bytes[1]).toRadixString(16).toUpperCase().padLeft(4, '0');
          } else {
            _lockedByPassword++;
          }
        }
      }
      _validationRuns.clear();
      _readSheet(sh, t);
      _placeImages(sh);
      _condSkipped += readConditions(sh, t, _condFmt);
      for (final e in _validationRuns.entries) {
        final rule = validationRules[e.key];
        if (rule == null) continue;
        for (final r in mergeRuns(e.value)) {
          sh.validations.add(rule.copyAt(r.c1, r.r1, r.c2, r.r2));
        }
      }
    }
    if (wb.sheets.isEmpty) wb.sheets.add(Sheet('Tabelle1'));
    final namesSkipped = readNamedRanges(wb, body);
    _readFilters(wb, body);
    _readPivots(wb, body);
    readFreeze(wb, pkg.xml('settings.xml'));
    if (_condSkipped > 0) notes.add('$_condSkipped bedingte Formatierung(en) wurden nicht übernommen.');
    if (_chartsSkipped > 0) notes.add('$_chartsSkipped Diagramm(e) wurden nicht übernommen (Art oder Datenbereich wird nicht unterstützt).');
    if (namesSkipped > 0) notes.add('$namesSkipped benannte(r) Bereich(e) wurden nicht übernommen.');
    if (_lockedByPassword > 0) notes.add('Der Blattschutz bleibt, sein Kennwort wurde nicht übernommen.');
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

  CondFmt _condFmt(String style) {
    final s = _style(style);
    return CondFmt(fill: s.fill, color: s.color, bold: s.bold, italic: s.italic, strike: s.strike, underline: s.underline > 0);
  }

  final _pageLayouts = <String, XmlElement>{};
  final _masters = <String, XmlElement>{};
  final _tableMasters = <String, String>{};

  void _loadPages(XmlNode? doc) {
    if (doc == null) return;
    for (final e in doc.descendantElements) {
      final name = odfAttr(e, 'name');
      if (name == null) continue;
      if (e.name.local == 'page-layout') {
        _pageLayouts[name] = e;
      } else if (e.name.local == 'master-page') {
        _masters[name] = e;
      } else if (e.name.local == 'style' && odfAttr(e, 'family') == 'table') {
        final m = odfAttr(e, 'master-page-name');
        if (m != null) _tableMasters[name] = m;
      }
    }
  }

  void _readPage(Sheet sh, XmlElement table) {
    final areas = parseOdsAddresses(odfAttr(table, 'print-ranges'));
    final a = areas.firstOrNull;
    if (a != null) (sh.page ??= SheetPage()).area = MergeRange(a.c1, a.r1, a.c2, a.r2);
    final master = _masters[_tableMasters[odfAttr(table, 'style-name')]];
    if (master == null) return;
    final props = odfChild(_pageLayouts[odfAttr(master, 'page-layout-name')], 'page-layout-properties');
    String bar(String kind) {
      final e = odfChild(master, kind);
      if (e == null || odfAttr(e, 'display') == 'false') return '';
      String text(XmlElement? region) {
        if (region == null) return '';
        final b = StringBuffer();
        void walk(XmlNode n) {
          if (n is XmlText) {
            if (n.parentElement?.name.local == 'p' || n.parentElement?.name.local == 'span') b.write(n.value);
            return;
          }
          if (n is! XmlElement) return;
          switch (n.name.local) {
            case 'page-number':
              b.write('{Seite}');
            case 'page-count':
              b.write('{Seiten}');
            case 'sheet-name':
              b.write('{Blatt}');
            case 'date':
              b.write('{Datum}');
            case 'time':
              b.write('{Zeit}');
            case 's':
              b.write(' ' * (int.tryParse(odfAttr(n, 'c') ?? '') ?? 1).clamp(1, 80));
            default:
              n.children.forEach(walk);
          }
        }

        for (final p in odfChildren(region, 'p')) {
          if (b.isNotEmpty) b.write(' ');
          walk(p);
        }
        return b.toString().replaceAll('|', '/').trim();
      }

      final l = text(odfChild(e, 'region-left')), r = text(odfChild(e, 'region-right'));
      final c = odfChild(e, 'region-center');
      return SheetPage.join(l, c == null && l.isEmpty && r.isEmpty ? text(e) : text(c), r);
    }

    final header = bar('header'), footer = bar('footer');
    if (props == null && header.isEmpty && footer.isEmpty) return;
    final p = sh.page ??= SheetPage();
    p
      ..header = header
      ..footer = footer;
    if (props == null) return;
    double pt(String n, double d) => odfPt(odfAttr(props, n)) ?? d;
    final w = pt('page-width', 595.28), h = pt('page-height', 841.89);
    final all = odfPt(odfAttr(props, 'margin'));
    p
      ..paper = SheetPage.paperFor(w, h)
      ..landscape = w > h
      ..left = pt('margin-left', all ?? p.left)
      ..right = pt('margin-right', all ?? p.right)
      ..top = pt('margin-top', all ?? p.top)
      ..bottom = pt('margin-bottom', all ?? p.bottom);
    double barHeight(String kind) {
      final s = odfChild(odfChild(_pageLayouts[odfAttr(master, 'page-layout-name')], kind), 'header-footer-properties');
      return odfPt(odfAttr(s, 'min-height')) ?? odfPt(odfAttr(s, 'height')) ?? 21.6;
    }

    if (header.isNotEmpty) {
      p.headerDist = p.top;
      p.top += barHeight('header-style');
    }
    if (footer.isNotEmpty) {
      p.footerDist = p.bottom;
      p.bottom += barHeight('footer-style');
    }
    final scale = int.tryParse((odfAttr(props, 'scale-to') ?? '').replaceAll('%', ''));
    if (scale != null) p.scale = scale.clamp(10, 400);
    final pages = int.tryParse(odfAttr(props, 'scale-to-pages') ?? '');
    final x = int.tryParse(odfAttr(props, 'scale-to-X') ?? ''), y = int.tryParse(odfAttr(props, 'scale-to-Y') ?? '');
    if (pages != null && pages > 0) {
      p
        ..fit = true
        ..fitW = 1
        ..fitH = pages;
    } else if (x != null || y != null) {
      p
        ..fit = true
        ..fitW = x ?? 0
        ..fitH = y ?? 0;
    }
    final print = (odfAttr(props, 'print') ?? '').split(' ');
    final center = odfAttr(props, 'table-centering') ?? '';
    p
      ..gridlines = print.contains('grid')
      ..headings = print.contains('headers')
      ..centerH = center == 'horizontal' || center == 'both'
      ..centerV = center == 'vertical' || center == 'both';
  }

  void _readPivots(Workbook wb, XmlElement body) {
    var lost = 0;
    for (final t in odfChildren(odfChild(body, 'data-pilot-tables'), 'data-pilot-table')) {
      final to = parseOdsAddresses(odfAttr(t, 'target-range-address')).firstOrNull;
      final from = parseOdsAddresses(odfAttr(odfChild(t, 'source-cell-range'), 'cell-range-address')).firstOrNull;
      final si = to == null ? -1 : wb.sheets.indexWhere((s) => s.name == to.sheet);
      if (to == null || from == null || si < 0 || from.sheet == null || wb.sheetIndexByName(from.sheet!) == null) {
        lost++;
        continue;
      }
      final names = pivotFieldNames(wb, from.sheet!, from.c1, from.r1, from.c2);
      final rows = <int>[];
      final cols = <int>[];
      final values = <PivotValue>[];
      var ok = t.descendantElements.every((e) => e.name.local != 'filter');
      for (final f in odfChildren(t, 'data-pilot-field')) {
        final orientation = odfAttr(f, 'orientation');
        if (odfAttr(f, 'is-data-layout-field') == 'true' || orientation == 'hidden') continue;
        final i = names.indexOf(odfAttr(f, 'source-field-name') ?? '');
        if (i < 0) {
          ok = false;
        } else if (orientation == 'row') {
          rows.add(i);
        } else if (orientation == 'column') {
          cols.add(i);
        } else if (orientation == 'data') {
          final agg = odfAttr(f, 'function') ?? 'sum';
          values.add(PivotValue(i, agg == 'auto' ? 'sum' : agg));
        } else {
          ok = false;
        }
      }
      final p = SheetPivot(
        source: from.sheet!,
        c1: from.c1,
        r1: from.r1,
        c2: from.c2,
        r2: from.r2,
        col: to.c1,
        row: to.r1,
        outW: to.c2 - to.c1 + 1,
        outH: to.r2 - to.r1 + 1,
        rows: rows,
        column: cols.firstOrNull,
        values: values,
      );
      if (ok && cols.length <= 1 && p.valid) {
        wb.sheets[si].pivots.add(p);
      } else {
        lost++;
      }
    }
    if (lost > 0) {
      notes.add('$lost Pivot-Tabelle(n) mit Filtern oder Sonderfunktionen: ihre Werte stehen als feste Zahlen im Blatt.');
    }
  }

  void _readFilters(Workbook wb, XmlElement body) {
    for (final d in odfChildren(odfChild(body, 'database-ranges'), 'database-range')) {
      final r = parseOdsAddresses(odfAttr(d, 'target-range-address')).firstOrNull;
      final si = r == null ? -1 : wb.sheets.indexWhere((s) => s.name == r.sheet);
      if (r == null || si < 0 || odfAttr(d, 'display-filter-buttons') != 'true') continue;
      final filter = SheetFilter(r.c1, r.r1, r.c2, r.r2);
      for (final c in d.descendantElements.where((e) => e.name.local == 'filter-condition')) {
        final col = r.c1 + (int.tryParse(odfAttr(c, 'field-number') ?? '') ?? -1);
        if (col < r.c1 || col > r.c2 || odfAttr(c, 'operator') != '=') {
          _unsupported.add('besondere Filterbedingungen');
          continue;
        }
        final shown = {for (final i in odfChildren(c, 'filter-set-item')) odfAttr(i, 'value') ?? ''};
        if (shown.isEmpty) shown.add(odfAttr(c, 'value') ?? '');
        final hide = <String>{};
        for (var row = r.r1 + 1; row <= math.min(r.r2, wb.sheets[si].maxRow); row++) {
          final t = wb.displayAt(si, col, row);
          if (!shown.contains(t)) hide.add(t);
        }
        if (hide.isNotEmpty) filter.hide[col] = hide;
      }
      wb.sheets[si].filter = filter;
    }
    // Vom Filter ausgeblendete Zeilen bleiben nur ohne Filter von Hand ausgeblendet.
    for (final e in _filterRows.entries) {
      if (e.key.filter == null || !e.key.filter!.active) e.key.hiddenRows.addAll(e.value);
    }
  }

  // ---------------------------------------------------------------- Stile

  void _loadStyles(XmlElement? root) {
    if (root == null) return;
    for (final v in root.descendantElements.where((e) => e.name.local == 'content-validation')) {
      final name = odfAttr(v, 'name');
      final rule = validationFromXml(v);
      if (name == null) continue;
      if (rule == null) {
        _unsupported.add('einzelne Gültigkeitsregeln');
      } else {
        validationRules[name] = rule;
      }
    }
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
              if (odfAttr(odfChild(s, 'table-column-properties'), 'break-before') == 'page') colBreakStyles.add(name);
            } else if (fam == 'table-row') {
              final h = odfPt(odfAttr(odfChild(s, 'table-row-properties'), 'row-height'));
              if (h != null) rowHeights[name] = _ptToRowPx(h);
              if (odfAttr(odfChild(s, 'table-row-properties'), 'break-before') == 'page') rowBreakStyles.add(name);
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
              final shown = odfAttr(s, 'display-name');
              if (shown != null) cellStyles[shown] = st;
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
      unlocked: cell['cell-protect'] == 'none',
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
          if (col > 0 && colBreakStyles.contains(odfAttr(c, 'style-name'))) sh.colBreaks.add(col);
          for (var i = 0; i < rep && col < maxSheetCols; i++) {
            if (w != null && col < 200) sh.colWidths[col] = w;
            col++;
          }
        } else if (n == 'table-columns' || n == 'table-header-columns' || n == 'table-column-group') {
          final from = col;
          cols(c);
          if (n == 'table-header-columns' && col > from) (sh.page ??= SheetPage()).repeatCols = (from, col - 1);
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
          _noteValidations(r, row, rep);
          if (row > 0 && rowBreakStyles.contains(odfAttr(r, 'style-name'))) sh.rowBreaks.add(row);
          final isEmpty = !r.childElements.any((c) => c.attributes.any((a) => a.name.local == 'value-type') || odfAttr(c, 'style-name') != null || odfAttr(c, 'formula') != null || odfChild(c, 'frame') != null || odfChild(c, 'annotation') != null || c.descendantElements.any((e) => e.name.local == 'a'));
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
          final from = row;
          rows(r);
          if (n == 'table-header-rows' && row > from) (sh.page ??= SheetPage()).repeatRows = (from, row - 1);
        }
      }
    }

    rows(table);
  }

  void _noteValidations(XmlElement tr, int row, int rows) {
    var col = 0;
    for (final tc in tr.childElements) {
      final rep = int.tryParse(odfAttr(tc, 'number-columns-repeated') ?? '') ?? 1;
      final name = odfAttr(tc, 'content-validation-name');
      if (name != null && col < maxSheetCols && row < maxSheetRows) {
        (_validationRuns[name] ??= []).add((
          sheet: null,
          c1: col,
          r1: row,
          c2: math.min(col + rep, maxSheetCols) - 1,
          r2: math.min(row + rows, maxSheetRows) - 1,
        ));
      }
      col += rep;
    }
  }

  void _readRow(Sheet sh, XmlElement tr, int row) {
    final h = rowHeights[odfAttr(tr, 'style-name')];
    if (h != null) sh.rowHeights[row] = h;
    if (odfAttr(tr, 'visibility') == 'collapse') sh.hiddenRows.add(row);
    if (odfAttr(tr, 'visibility') == 'filter') (_filterRows[sh] ??= {}).add(row);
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
      final note = _note(tc);
      final anchor = odfChildren(tc, 'p').expand((p) => p.descendantElements).where((e) => e.name.local == 'a').firstOrNull;
      final link = anchor == null ? null : linkFromOdf(odfAttr(anchor, 'href') ?? '');
      if (!hasValue && link == null && note == null && (styleName == null || rep > 64 || _style(styleName).isDefault)) {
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
        if (link != null) sh.links[Sheet.key(c, row)] = link;
        if (note != null && k == 0) sh.notes[Sheet.key(c, row)] = note;
        if ((cs > 1 || rs > 1) && k == 0) {
          sh.merges.add(MergeRange(c, row, math.min(c + cs - 1, maxSheetCols - 1), row + rs - 1));
          _merged++;
        }
      }
      col += rep;
    }
  }

  SheetNote? _note(XmlElement tc) {
    final a = odfChild(tc, 'annotation');
    if (a == null) return null;
    final text = _cellText(a).trimRight();
    if (text.isEmpty) return null;
    return SheetNote(text, odfChild(a, 'creator')?.innerText ?? '');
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
      final object = odfAttr(odfChild(frame, 'object'), 'href');
      if (object != null) {
        _placeChart(sh, frame, object, px(odfAttr(frame, 'x')) + (col == null ? 0 : start(sh.colWidths, col, 96)), px(odfAttr(frame, 'y')) + (row == null ? 0 : start(sh.rowHeights, row, 30)), px);
        continue;
      }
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

  void _placeChart(Sheet sh, XmlElement frame, String href, double x, double y, double Function(String?) px) {
    final dir = href.startsWith('./') ? href.substring(2) : href;
    final doc = pkg.xml('$dir/content.xml');
    final chart = doc == null ? null : chartFromXml(doc, sh.name);
    if (chart == null) {
      _chartsSkipped++;
      return;
    }
    final w = px(odfAttr(frame, 'width')), h = px(odfAttr(frame, 'height'));
    chart
      ..x = x
      ..y = y;
    if (w > 0 && h > 0) {
      chart
        ..w = w
        ..h = h;
    }
    sh.charts.add(chart);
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

/// Pivot-Tabellen als `table:data-pilot-tables`.
String _pivotTablesXml(Workbook wb) {
  final b = StringBuffer();
  var no = 0;
  for (var si = 0; si < wb.sheets.length; si++) {
    final sh = wb.sheets[si];
    for (final p in sh.pivots) {
      if (!p.valid || p.outW == 0 || wb.sheetIndexByName(p.source) == null) continue;
      final names = pivotFieldNames(wb, p.source, p.c1, p.r1, p.c2);
      String field(int f, String orientation, [String? function]) =>
          '<table:data-pilot-field table:source-field-name="${odfEsc(names[f])}" table:orientation="$orientation"${function == null ? '' : ' table:function="$function"'}/>';
      b.write(
        '<table:data-pilot-table table:name="Pivot${++no}" table:target-range-address="${odfEsc(odsAddress(sh.name, p.col, p.row, p.col + p.outW - 1, p.row + p.outH - 1))}">'
        '<table:source-cell-range table:cell-range-address="${odfEsc(odsAddress(p.source, p.c1, p.r1, p.c2, p.r2))}"/>'
        '${[for (final f in p.rows) field(f, 'row')].join()}'
        '${p.column == null ? '' : field(p.column!, 'column')}'
        '${p.values.length < 2 ? '' : '<table:data-pilot-field table:source-field-name="" table:is-data-layout-field="true" table:orientation="column"/>'}'
        '${[for (final v in p.values) field(v.field, 'data', v.agg)].join()}'
        '</table:data-pilot-table>',
      );
    }
  }
  return b.isEmpty ? '' : '<table:data-pilot-tables>$b</table:data-pilot-tables>';
}

/// Schreibt eine [Workbook] als .ods.
abstract class OdsExport {
  static Uint8List build(Workbook wb) {
    final w = _OdsWriter(wb);
    final sheets = [for (var i = 0; i < wb.sheets.length; i++) w.sheet(i)];
    final tail = '${namedRangesXml(wb)}${databaseRangesXml(wb)}${_pivotTablesXml(wb)}';
    final content =
        '$odfXmlHead<office:document-content $odfNs xmlns:calcext="urn:org:documentfoundation:names:experimental:calc:xmlns:calcext:1.0" office:version="1.3">'
        '<office:automatic-styles>${w.autoStyles()}</office:automatic-styles>'
        '<office:body><office:spreadsheet>${w.validationsXml()}${sheets.join()}$tail</office:spreadsheet></office:body></office:document-content>';
    final styles =
        '$odfXmlHead<office:document-styles $odfNs office:version="1.3"><office:styles>'
        '<style:default-style style:family="table-cell"><style:text-properties fo:font-family="Arial" fo:font-size="11pt"/></style:default-style>'
        '<style:style style:name="Default" style:family="table-cell"/>'
        '${w.condStyles()}'
        '</office:styles>${w.pageStylesXml()}</office:document-styles>';
    final parts = <String, List<int>>{
      'content.xml': utf8.encode(content),
      'styles.xml': utf8.encode(styles),
      'meta.xml': utf8.encode(
        '$odfXmlHead<office:document-meta $odfNs office:version="1.3"><office:meta><meta:generator>Feder</meta:generator></office:meta></office:document-meta>',
      ),
    };
    parts.addAll(w.pictures);
    parts.addAll(w.objects);
    parts['settings.xml'] = utf8.encode(settingsXml(wb));
    var manifest = odfManifest(odsMime, parts.keys);
    if (w.objectDirs.isNotEmpty) {
      final dirs = [for (final d in w.objectDirs) '<manifest:file-entry manifest:full-path="$d/" manifest:media-type="application/vnd.oasis.opendocument.chart"/>'].join();
      manifest = manifest.replaceFirst('</manifest:manifest>', '$dirs</manifest:manifest>');
    }
    parts['META-INF/manifest.xml'] = utf8.encode(manifest);
    return OdfPackage.build(odsMime, parts);
  }
}

class _OdsWriter {
  _OdsWriter(this.wb);
  final Workbook wb;
  final _cellStyles = <String, String>{};
  final _cellStyleXml = <String>[];
  final _numStyles = <NumFmt, String>{};
  final _colStyles = <(double?, bool), String>{};
  final _rowStyles = <(double?, bool), String>{};
  final _condStyles = <String, (String, CondFmt)>{};
  final _validations = <String>[];
  final objects = <String, List<int>>{};
  final objectDirs = <String>[];

  String _condStyle(CondFmt f) => _condStyles.putIfAbsent(jsonEncode(f.toJson()), () => ('cf${_condStyles.length + 1}', f)).$1;

  String condStyles() {
    final b = StringBuffer();
    for (final (name, f) in _condStyles.values) {
      final text = StringBuffer();
      if (f.color != null) text.write(' fo:color="${_hex(f.color!)}"');
      if (f.bold) text.write(' fo:font-weight="bold"');
      if (f.italic) text.write(' fo:font-style="italic"');
      if (f.underline) text.write(' style:text-underline-style="solid"');
      if (f.strike) text.write(' style:text-line-through-style="solid"');
      b.write(
        '<style:style style:name="$name" style:family="table-cell" style:parent-style-name="Default">'
        '${f.fill == null ? '' : '<style:table-cell-properties fo:background-color="${_hex(f.fill!)}"/>'}'
        '${text.isEmpty ? '' : '<style:text-properties$text/>'}</style:style>',
      );
    }
    return b.toString();
  }

  String validationsXml() => _validations.isEmpty ? '' : '<table:content-validations>${_validations.join()}</table:content-validations>';

  /// Diagramme als eingebettete Objekte.
  String _chartFrames(int si) {
    final b = StringBuffer();
    String cm(double px) => '${(px / 2 * 2.54 / 72).toStringAsFixed(4)}cm';
    for (final c in wb.sheets[si].charts) {
      final dir = 'Object ${objectDirs.length + 1}';
      objectDirs.add(dir);
      objects['$dir/content.xml'] = utf8.encode(chartContentXml(wb, si, c));
      objects['$dir/styles.xml'] = utf8.encode('$odfXmlHead<office:document-styles $odfNs office:version="1.3"/>');
      b.write(
        '<draw:frame draw:name="Diagramm ${objectDirs.length}" svg:x="${cm(c.x)}" svg:y="${cm(c.y)}" svg:width="${cm(c.w)}" svg:height="${cm(c.h)}">'
        '<draw:object xlink:href="./$dir" xlink:type="simple" xlink:show="embed" xlink:actuate="onLoad"/></draw:frame>',
      );
    }
    return b.toString();
  }
  final _graphicStyles = <String>[];
  final pictures = <String, List<int>>{};

  /// Bilder frei auf dem Blatt, mit Drehung und Zuschnitt.
  String _shapes(int si) {
    final images = wb.sheets[si].images;
    final charts = _chartFrames(si);
    if (images.isEmpty && charts.isEmpty) return '';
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
    b.write(charts);
    b.write('</table:shapes>');
    return b.toString();
  }

  static String _hex(int argb) => '#${(argb & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';
  static String _n(double v) => v == v.roundToDouble() ? '${v.round()}' : v.toStringAsFixed(3);

  String _numStyle(NumFmt f) => _numStyles.putIfAbsent(f, () => 'N${_numStyles.length + 1}');

  String _colStyle(double? px, bool brk) => _colStyles.putIfAbsent((px, brk), () => 'co${_colStyles.length + 1}');
  String _rowStyle(double? px, bool brk) => _rowStyles.putIfAbsent((px, brk), () => 'ro${_rowStyles.length + 1}');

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
    if (s.unlocked) cellProps.write(' style:cell-protect="none"');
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

  /// Seitenvorlagen der Blätter mit eigenem Layout (für `styles.xml`).
  String pageStylesXml() {
    final layouts = StringBuffer(), masters = StringBuffer();
    String cm(double pt) => '${_n(pt * 2.54 / 72)}cm';
    for (var i = 0; i < wb.sheets.length; i++) {
      final p = wb.sheets[i].page;
      if (p == null) continue;
      final (pw, ph) = SheetPage.papers[p.paper] ?? SheetPage.papers['A4']!;
      final hasH = p.header.isNotEmpty, hasF = p.footer.isNotEmpty;
      final print = ['objects', 'charts', 'drawings', 'zero-values', if (p.gridlines) 'grid', if (p.headings) 'headers'];
      final center = p.centerH && p.centerV ? 'both' : (p.centerH ? 'horizontal' : (p.centerV ? 'vertical' : null));
      String barStyle(String tag, bool has, double height) =>
          has ? '<style:$tag><style:header-footer-properties fo:min-height="${cm(height < 0 ? 0 : height)}"/></style:$tag>' : '<style:$tag/>';
      layouts.write(
        '<style:page-layout style:name="pm$i"><style:page-layout-properties '
        'fo:page-width="${cm(p.landscape ? ph : pw)}" fo:page-height="${cm(p.landscape ? pw : ph)}" style:print-orientation="${p.landscape ? 'landscape' : 'portrait'}" '
        'fo:margin-left="${cm(p.left)}" fo:margin-right="${cm(p.right)}" fo:margin-top="${cm(hasH ? p.headerDist : p.top)}" fo:margin-bottom="${cm(hasF ? p.footerDist : p.bottom)}"'
        '${p.fit ? ' style:scale-to-X="${p.fitW}" style:scale-to-Y="${p.fitH}"' : ' style:scale-to="${p.scale}%"'}'
        '${center == null ? '' : ' style:table-centering="$center"'} style:print="${print.join(' ')}"/>'
        '${barStyle('header-style', hasH, p.top - p.headerDist)}${barStyle('footer-style', hasF, p.bottom - p.footerDist)}</style:page-layout>',
      );
      String text(String s) {
        var o = odfText(s);
        const fields = {
          '{Seite}': '<text:page-number>1</text:page-number>',
          '{Seiten}': '<text:page-count>1</text:page-count>',
          '{Blatt}': '<text:sheet-name>?</text:sheet-name>',
          '{Datum}': '<text:date/>',
          '{Zeit}': '<text:time/>',
        };
        for (final e in fields.entries) {
          o = o.replaceAll(e.key, e.value);
        }
        return '<text:p>$o</text:p>';
      }

      String bar(String tag, String s) {
        if (s.isEmpty) return '<style:$tag style:display="false"/>';
        final (l, m, r) = SheetPage.split(s);
        return '<style:$tag>${[
          if (l.isNotEmpty) '<style:region-left>${text(l)}</style:region-left>',
          '<style:region-center>${m.isEmpty ? '' : text(m)}</style:region-center>',
          if (r.isNotEmpty) '<style:region-right>${text(r)}</style:region-right>',
        ].join()}</style:$tag>';
      }

      masters.write('<style:master-page style:name="Seite$i" style:page-layout-name="pm$i">${bar('header', p.header)}${bar('footer', p.footer)}</style:master-page>');
    }
    if (masters.isEmpty) return '';
    return '<office:automatic-styles>$layouts</office:automatic-styles><office:master-styles>$masters</office:master-styles>';
  }

  String autoStyles() {
    final b = StringBuffer();
    for (var i = 0; i < wb.sheets.length; i++) {
      if (wb.sheets[i].page != null) {
        b.write('<style:style style:name="ta$i" style:family="table" style:master-page-name="Seite$i"><style:table-properties table:display="true"/></style:style>');
      }
    }
    for (final e in _numStyles.entries) {
      b.write(_numberXml(e.key, e.value));
    }
    for (final e in _colStyles.entries) {
      final (px, brk) = e.key;
      b.write(
        '<style:style style:name="${e.value}" style:family="table-column"><style:table-column-properties'
        '${brk ? ' fo:break-before="page"' : ''}${px == null ? '' : ' style:column-width="${_n(_colPxToCm(px))}cm"'}/></style:style>',
      );
    }
    for (final e in _rowStyles.entries) {
      final (px, brk) = e.key;
      b.write(
        '<style:style style:name="${e.value}" style:family="table-row"><style:table-row-properties'
        '${brk ? ' fo:break-before="page"' : ''}${px == null ? '' : ' style:row-height="${_n(_rowPxToPt(px))}pt" style:use-optimal-row-height="false"'}/></style:style>',
      );
    }
    b.writeAll(_cellStyleXml);
    b.writeAll(_graphicStyles);
    return b.toString();
  }

  String sheet(int si) {
    final sh = wb.sheets[si];
    final b = StringBuffer('<table:table table:name="${odfEsc(sh.name)}"');
    final page = sh.page;
    if (page != null) {
      b.write(' table:style-name="ta$si"');
      final a = page.area;
      if (a != null) {
        final q = "'${sh.name.replaceAll("'", "''")}'";
        b.write(' table:print-ranges="${odfEsc('$q.${colNameOf(a.c1)}${a.r1 + 1}:$q.${colNameOf(a.c2)}${a.r2 + 1}')}"');
      }
    }
    if (sh.protected) {
      b.write(' table:protected="true"');
      final key = protectionKey(sh.protectHash);
      if (key != null) {
        b.write(' table:protection-key="$key" table:protection-key-digest-algorithm="http://docs.oasis-open.org/office/ns/table/legacy-hash-excel"');
      }
    }
    b.write('>');
    b.write(_shapes(si));
    final maxCol = sh.maxCol;
    final maxRow = sh.maxRow;
    final hidden = wb.hiddenRowSet(si);
    if (maxCol < 0 && maxRow < 0 && sh.colWidths.isEmpty && sh.validations.isEmpty && sh.links.isEmpty) {
      b.write('<table:table-column table:default-cell-style-name="Default"/><table:table-row><table:table-cell/></table:table-row>');
      b.write(condXml(sh, _condStyle));
      b.write('</table:table>');
      return b.toString();
    }
    // Gültigkeitsregeln: je Zelle vermerkt; sehr große Bereiche werden begrenzt.
    final rules = <(DataValidation, int, String)>[];
    for (final v in sh.validations) {
      final condition = validationCondition(v);
      if (condition == null) continue;
      final name = 'val${_validations.length + 1}';
      final base = "'${sh.name.replaceAll("'", "''")}'.${colNameOf(v.c1)}${v.r1 + 1}";
      _validations.add(
        '<table:content-validation table:name="$name" table:condition="${odfEsc(condition)}" table:allow-empty-cell="${v.allowBlank}" table:base-cell-address="${odfEsc(base)}">'
        '<table:error-message table:message-type="${v.stop ? 'stop' : 'warning'}" table:display="true">'
        '${v.message.isEmpty ? '' : '<text:p>${odfText(v.message)}</text:p>'}</table:error-message></table:content-validation>',
      );
      rules.add((v, math.min(v.r2, math.max(maxRow, v.r1) + 999), name));
    }
    String? ruleAt(int c, int r) {
      for (final (v, last, name) in rules) {
        if (c >= v.c1 && c <= v.c2 && r >= v.r1 && r <= last) return name;
      }
      return null;
    }

    var lastCol = math.max(maxCol, sh.colWidths.keys.fold<int>(-1, math.max));
    lastCol = sh.notes.keys.fold(lastCol, (a, k) => math.max(a, Sheet.colOf(k)));
    lastCol = sh.links.keys.fold(lastCol, (a, k) => math.max(a, Sheet.colOf(k)));
    lastCol = sh.colBreaks.fold(lastCol, math.max);
    lastCol = rules.fold(lastCol, (a, r) => math.max(a, math.min(r.$1.c2, a + 200)));
    final headCols = page?.repeatCols, headRows = page?.repeatRows;
    if (headCols != null) lastCol = math.max(lastCol, headCols.$2);
    for (var c = 0; c <= lastCol; c++) {
      final w = sh.colWidths[c];
      final brk = sh.colBreaks.contains(c);
      if (c == headCols?.$1) b.write('<table:table-header-columns>');
      b.write('<table:table-column${w == null && !brk ? '' : ' table:style-name="${_colStyle(w, brk)}"'} table:default-cell-style-name="Default"/>');
      if (c == headCols?.$2) b.write('</table:table-header-columns>');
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
    var lastRow = math.max(maxRow, sh.merges.fold<int>(-1, (a, m) => math.max(a, m.r2)));
    lastRow = sh.notes.keys.fold(lastRow, (a, k) => math.max(a, Sheet.rowOf(k)));
    lastRow = sh.links.keys.fold(lastRow, (a, k) => math.max(a, Sheet.rowOf(k)));
    lastRow = sh.rowBreaks.fold(lastRow, math.max);
    if (headRows != null) lastRow = math.max(lastRow, headRows.$2);
    lastRow = rules.fold(lastRow, (a, r) => math.max(a, r.$2));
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
          if (sh.cells.containsKey(Sheet.key(c, r)) || covered.contains(Sheet.key(c, r)) || master.containsKey(Sheet.key(c, r)) || sh.links.containsKey(Sheet.key(c, r)) || sh.notes.containsKey(Sheet.key(c, r)) || ruleAt(c, r) != null) c,
      ];
      final h = sh.rowHeights[r];
      final brk = sh.rowBreaks.contains(r);
      // Wiederholungszeilen stehen in einem eigenen Block; davor und danach darf nicht zusammengefasst werden.
      final inHead = headRows != null && r >= headRows.$1 && r <= headRows.$2;
      if (headRows != null && (r == headRows.$1 || r == headRows.$2 + 1)) {
        flushGap();
        b.write(r == headRows.$1 ? '<table:table-header-rows>' : '</table:table-header-rows>');
      }
      if (keys.isEmpty && h == null && !brk && !hidden.contains(r) && !inHead) {
        gapRows++;
        continue;
      }
      flushGap();
      b.write('<table:table-row');
      if (h != null || brk) b.write(' table:style-name="${_rowStyle(h, brk)}"');
      if (hidden.contains(r)) b.write(' table:visibility="${sh.hiddenRows.contains(r) ? 'collapse' : 'filter'}"');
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
          b.write(_cell(si, sh, k, r, master[key], ruleAt(k, r)));
        }
        c = k + 1;
      }
      if (c <= lastCol) {
        b.write('<table:table-cell${lastCol + 1 - c > 1 ? ' table:number-columns-repeated="${lastCol + 1 - c}"' : ''}/>');
      }
      b.write('</table:table-row>');
    }
    flushGap();
    if (headRows != null && headRows.$2 == lastRow) b.write('</table:table-header-rows>');
    b.write(condXml(sh, _condStyle));
    b.write('</table:table>');
    return b.toString();
  }

  String _cell(int si, Sheet sh, int c, int r, MergeRange? m, String? rule) {
    final cell = sh.at(c, r) ?? SheetCell('');
    final style = _cellStyle(cell.style);
    final attrs = StringBuffer();
    if (style != null) attrs.write(' table:style-name="$style"');
    if (rule != null) attrs.write(' table:content-validation-name="$rule"');
    final link = sh.links[Sheet.key(c, r)];
    String anchor(String t) => link == null ? odfText(t) : '<text:a xlink:type="simple" xlink:href="${odfEsc(linkToOdf(link))}">${odfText(t)}</text:a>';
    if (m != null) {
      final cs = m.c2 - m.c1 + 1, rs = m.r2 - m.r1 + 1;
      if (cs > 1) attrs.write(' table:number-columns-spanned="$cs"');
      if (rs > 1) attrs.write(' table:number-rows-spanned="$rs"');
    }
    final note = sh.notes[Sheet.key(c, r)];
    final memo = note == null
        ? ''
        : '<office:annotation>${note.author.isEmpty ? '' : '<dc:creator>${odfText(note.author)}</dc:creator>'}${note.text.split('\n').map((l) => '<text:p>${odfText(l)}</text:p>').join()}</office:annotation>';
    if (cell.raw.isEmpty) {
      if (link == null) return memo.isEmpty ? '<table:table-cell$attrs/>' : '<table:table-cell$attrs>$memo</table:table-cell>';
      return '<table:table-cell$attrs>$memo<text:p>${anchor(link)}</text:p></table:table-cell>';
    }
    final p = cell.parsed;
    final fmt = cell.style.fmt ?? parseLiteral(cell.raw).fmt ?? NumFmt.general;
    final shown = wb.displayAt(si, c, r);
    String paras(String t) => '$memo${t.split('\n').map((l) => '<text:p>${anchor(l)}</text:p>').join()}';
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
      return '<table:table-cell$attrs$f office:value-type="string" office:string-value="" calcext:value-type="error">$memo<text:p>${odfText(value.code)}</text:p></table:table-cell>';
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
    if (value == null) return memo.isEmpty ? '<table:table-cell$attrs$f/>' : '<table:table-cell$attrs$f>$memo</table:table-cell>';
    return '<table:table-cell$attrs$f office:value-type="string" calcext:value-type="string">${paras('$value')}</table:table-cell>';
  }
}
