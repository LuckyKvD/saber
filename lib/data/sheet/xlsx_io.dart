import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:saber/data/sheet/sheet_chart.dart';
import 'package:saber/data/sheet/sheet_image.dart';
import 'package:saber/data/sheet/sheet_cond.dart';
import 'package:saber/data/sheet/sheet_filter.dart';
import 'package:saber/data/sheet/sheet_format.dart';
import 'package:saber/data/sheet/sheet_formula.dart';
import 'package:saber/data/sheet/sheet_link.dart';
import 'package:saber/data/sheet/sheet_model.dart';
import 'package:saber/data/sheet/sheet_pivot.dart';
import 'package:saber/data/sheet/xlsx_pivot.dart';
import 'package:saber/data/sheet/sheet_page.dart';
import 'package:saber/data/sheet/sheet_validation.dart';
import 'package:xml/xml.dart';

class XlsxException implements Exception {
  XlsxException(this.message);
  final String message;
  @override
  String toString() => message;
}

class XlsxImportResult {
  XlsxImportResult(this.workbook, this.notes, {this.summary = ''});
  final Workbook workbook;
  final List<String> notes;

  /// Kurze Bilanz des Imports (Blätter, Zellen, Füllfarben).
  final String summary;
}

// Umrechnung Excel -> Feder: Spaltenbreite (Zeichen) und Zeilenhöhe (Punkt).
double _colPx(double chars) => (chars * 7 + 5) * 1.5;
double _rowPx(double pt) => pt * 2;
double _pxCols(double px) => math.max(1, (px / 1.5 - 5) / 7);
double _pxRow(double px) => px / 2;

String? _a(XmlElement? e, String name) {
  if (e == null) return null;
  for (final x in e.attributes) {
    if (x.name.local == name) return x.value;
  }
  return null;
}

XmlElement? _c(XmlElement? e, String name) {
  if (e == null) return null;
  for (final x in e.childElements) {
    if (x.name.local == name) return x;
  }
  return null;
}

Iterable<XmlElement> _all(XmlNode n, String local) =>
    n.descendantElements.where((e) => e.name.local == local);

Iterable<XmlElement> _cs(XmlElement? e, String name) =>
    e == null ? const [] : e.childElements.where((x) => x.name.local == name);

bool _on(XmlElement? e) {
  if (e == null) return false;
  final v = _a(e, 'val');
  return !(v == '0' || v == 'false');
}

String _esc(String s) => s
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;');

// ================================================================= Import

const _officeTheme = <int>[
  0xFFFFFFFF, 0xFF000000, 0xFFE7E6E6, 0xFF44546A, 0xFF4472C4, 0xFFED7D31,
  0xFFA5A5A5, 0xFFFFC000, 0xFF5B9BD5, 0xFF70AD47,
];

const _indexed = <int>[
  0xFF000000, 0xFFFFFFFF, 0xFFFF0000, 0xFF00FF00, 0xFF0000FF, 0xFFFFFF00,
  0xFFFF00FF, 0xFF00FFFF, 0xFF000000, 0xFFFFFFFF, 0xFFFF0000, 0xFF00FF00,
  0xFF0000FF, 0xFFFFFF00, 0xFFFF00FF, 0xFF00FFFF, 0xFF800000, 0xFF008000,
  0xFF000080, 0xFF808000, 0xFF800080, 0xFF008080, 0xFFC0C0C0, 0xFF808080,
];

int _tint(int argb, double tint) {
  if (tint == 0) return argb;
  int ch(int v) {
    final r = tint < 0 ? v * (1 + tint) : v + (255 - v) * tint;
    return r.round().clamp(0, 255);
  }

  return 0xFF000000 |
      (ch((argb >> 16) & 0xFF) << 16) |
      (ch((argb >> 8) & 0xFF) << 8) |
      ch(argb & 0xFF);
}

NumFmt? _builtinFmt(int id) {
  switch (id) {
    case 0:
      return null;
    case 1:
      return const NumFmt(FmtKind.number, decimals: 0, thousands: false);
    case 2:
      return const NumFmt(FmtKind.number, thousands: false);
    case 3:
      return const NumFmt(FmtKind.number, decimals: 0);
    case 4:
      return const NumFmt(FmtKind.number);
    case 9:
      return const NumFmt(FmtKind.percent, decimals: 0);
    case 10:
      return const NumFmt(FmtKind.percent);
    case 37 || 38:
      return const NumFmt(FmtKind.number, decimals: 0);
    case 39 || 40:
      return const NumFmt(FmtKind.number);
    case 14 || 15 || 16 || 17 || 22:
      return const NumFmt(FmtKind.date);
  }
  return null;
}

/// Excel-Schriftname → eingebaute Schriftfamilie (null = Standardschrift).
String? _fontFamilyOf(String? name) {
  if (name == null) return null;
  final n = name.toLowerCase();
  if (n.contains('courier') || n.contains('consolas') || n.contains('mono')) return 'LiberationMono';
  if (n.contains('times') || n.contains('cambria') || n.contains('georgia')) return 'LiberationSerif';
  if (n.contains('arial') || n.contains('helvetica') || n.contains('liberation sans')) return 'LiberationSans';
  return null;
}

const _fontNames = {
  'LiberationSans': 'Arial',
  'LiberationSerif': 'Times New Roman',
  'LiberationMono': 'Courier New',
};

NumFmt? _customFmt(String code) {
  // Abschnitte, Farben, Gebietsschema-Angaben entfernen
  var c = code.split(';').first;
  final cur = RegExp(r'\[\$([^\]-]*)(?:-[^\]]*)?\]').firstMatch(c);
  final curText = cur?.group(1) ?? '';
  c = c.replaceAll(RegExp(r'\[[^\]]*\]'), '');
  final quoted = RegExp(r'"([^"]*)"').allMatches(c).map((m) => m.group(1)!).join();
  final bare = c.replaceAll(RegExp(r'"[^"]*"'), '').replaceAll(RegExp(r'\\.'), '');
  final lower = bare.toLowerCase();
  final hasDigit = bare.contains('0') || bare.contains('#');
  if (!hasDigit && RegExp(r'[dmy]').hasMatch(lower)) return const NumFmt(FmtKind.date);
  if (!hasDigit) return null;
  final dot = bare.indexOf('.');
  var dec = 0;
  if (dot >= 0) {
    for (var i = dot + 1; i < bare.length; i++) {
      if (bare[i] == '0' || bare[i] == '#' || bare[i] == '?') {
        dec++;
      } else {
        break;
      }
    }
  }
  final thousands = bare.contains('#,#') || bare.contains(',0') || bare.contains('0,0');
  if (bare.contains('%')) return NumFmt(FmtKind.percent, decimals: dec);
  final all = '$curText$quoted${c.replaceAll(RegExp(r'[0#.,?\s_*\\\-()]'), '')}';
  String? code2;
  if (all.contains('€') || all.toUpperCase().contains('EUR')) {
    code2 = 'EUR';
  } else if (all.contains('£') || all.toUpperCase().contains('GBP')) {
    code2 = 'GBP';
  } else if (all.toUpperCase().contains('CHF')) {
    code2 = 'CHF';
  } else if (all.contains('zł') || all.toUpperCase().contains('PLN')) {
    code2 = 'PLN';
  } else if (all.contains('Kč') || all.toUpperCase().contains('CZK')) {
    code2 = 'CZK';
  } else if (all.contains('Ft') || all.toUpperCase().contains('HUF')) {
    code2 = 'HUF';
  } else if (all.toUpperCase().contains('SEK')) {
    code2 = 'SEK';
  } else if (all.toUpperCase().contains('NOK')) {
    code2 = 'NOK';
  } else if (all.toUpperCase().contains('DKK')) {
    code2 = 'DKK';
  } else if (all.contains(r'$') || all.toUpperCase().contains('USD')) {
    code2 = 'USD';
  }
  if (code2 != null) {
    return NumFmt(FmtKind.currency, decimals: dec, thousands: thousands, currency: code2);
  }
  return NumFmt(FmtKind.number, decimals: dec, thousands: thousands);
}

/// Liest .xlsx-Dateien in eine [Workbook].
abstract class XlsxImport {
  static XlsxImportResult parse(Uint8List bytes) {
    final Archive zip;
    try {
      zip = ZipDecoder().decodeBytes(bytes);
    } catch (_) {
      throw XlsxException('Die Datei ist keine gültige Excel-Datei (.xlsx).');
    }
    final files = <String, List<int>>{};
    for (final f in zip) {
      if (!f.isFile) continue;
      final c = f.content;
      if (c is List<int>) files[f.name.replaceAll('\\', '/')] = c;
    }
    if (!files.containsKey('xl/workbook.xml')) {
      throw XlsxException('Die Datei enthält keine Excel-Arbeitsmappe (xl/workbook.xml fehlt).');
    }
    try {
      return _XlsxReader(files).run();
    } on XlsxException {
      rethrow;
    } catch (e) {
      throw XlsxException('Die Datei ließ sich nicht lesen: $e');
    }
  }
}

bool _truth(String? v) => v == '1' || v == 'true';

class _XlsxReader {
  _XlsxReader(this.files);

  final Map<String, List<int>> files;
  final notes = <String>[];
  var _fallbacks = 0;
  var _sheetNames = <String>[];
  var _chartsRead = 0;
  var _chartsSkipped = 0;
  var _imagesSkipped = 0;
  var _merged = 0;
  var _condSkipped = 0;
  var _protected = 0;
  var _pwKept = 0;
  final Map<String, String> _names = {};
  Set<String> get _nameSet => {for (final k in _names.keys) k.toUpperCase()};
  final _dxfs = <CondFmt>[];
  final _shared = <String>[];
  final _themeColors = <int>[..._officeTheme];
  final _numFmts = <int, String>{};
  final _fonts = <({bool b, bool i, int? color, int u, bool strike, double? sz, String? name})>[];
  final _fills = <int?>[];
  final _xfs = <CellStyle>[];
  final _borders = <({int mask, int? color})>[];

  XmlDocument? _docUtf8(String path) {
    final b = files[path];
    if (b == null) return null;
    var bytes = b;
    if (bytes.length >= 3 && bytes[0] == 0xEF && bytes[1] == 0xBB && bytes[2] == 0xBF) {
      bytes = bytes.sublist(3);
    }
    return XmlDocument.parse(utf8.decode(bytes, allowMalformed: true));
  }

  int? _color(XmlElement? e) {
    if (e == null) return null;
    final tint = double.tryParse(_a(e, 'tint') ?? '') ?? 0;
    final rgb = _a(e, 'rgb');
    if (rgb != null && rgb.length >= 6) {
      final v = int.tryParse(rgb.substring(rgb.length - 6), radix: 16);
      if (v == null) return null;
      return _tint(0xFF000000 | v, tint);
    }
    final th = int.tryParse(_a(e, 'theme') ?? '');
    if (th != null && th >= 0 && th < _themeColors.length) {
      return _tint(_themeColors[th], tint);
    }
    final ix = int.tryParse(_a(e, 'indexed') ?? '');
    if (ix != null && ix >= 0 && ix < _indexed.length) return _tint(_indexed[ix], tint);
    return null;
  }

  void _readTheme() {
    final d = _docUtf8('xl/theme/theme1.xml');
    if (d == null) return;
    final scheme = _all(d, 'clrScheme').firstOrNull;
    if (scheme == null) return;
    int? of(String name) {
      final e = _c(scheme, name);
      final x = e?.childElements.firstOrNull;
      final v = _a(x, 'val') ?? _a(x, 'lastClr');
      if (v == null || v.length < 6) return null;
      final n = int.tryParse(v.substring(v.length - 6), radix: 16);
      return n == null ? null : 0xFF000000 | n;
    }

    const order = ['lt1', 'dk1', 'lt2', 'dk2', 'accent1', 'accent2', 'accent3', 'accent4', 'accent5', 'accent6'];
    for (var i = 0; i < order.length; i++) {
      final c = of(order[i]);
      if (c != null) _themeColors[i] = c;
    }
  }

  void _readShared() {
    final d = _docUtf8('xl/sharedStrings.xml');
    if (d == null) return;
    for (final si in _all(d, 'si')) {
      final b = StringBuffer();
      for (final ch in si.childElements) {
        if (ch.name.local == 't') {
          b.write(ch.innerText);
        } else if (ch.name.local == 'r') {
          for (final t in _cs(ch, 't')) {
            b.write(t.innerText);
          }
        }
      }
      _shared.add(b.toString());
    }
  }

  void _readStyles() {
    final d = _docUtf8('xl/styles.xml');
    if (d == null) return;
    final root = d.rootElement;
    for (final n in _cs(_c(root, 'numFmts'), 'numFmt')) {
      final id = int.tryParse(_a(n, 'numFmtId') ?? '');
      final code = _a(n, 'formatCode');
      if (id != null && code != null) _numFmts[id] = code;
    }
    for (final f in _cs(_c(root, 'fonts'), 'font')) {
      var col = _color(_c(f, 'color'));
      if (col == 0xFF000000) col = null;
      final uEl = _c(f, 'u');
      final uVal = _a(uEl, 'val');
      final u = uEl == null || uVal == 'none' ? 0 : (uVal == 'double' || uVal == 'doubleAccounting' ? 2 : 1);
      final sz = double.tryParse(_a(_c(f, 'sz'), 'val') ?? '');
      _fonts.add((
        b: _on(_c(f, 'b')),
        i: _on(_c(f, 'i')),
        color: col,
        u: uEl == null ? 0 : u,
        strike: _on(_c(f, 'strike')),
        sz: sz == null || (sz - 11).abs() < 0.01 ? null : sz.clamp(6.0, 96.0),
        name: _fontFamilyOf(_a(_c(f, 'name'), 'val')),
      ));
    }
    for (final f in _cs(_c(root, 'fills'), 'fill')) {
      final p = _c(f, 'patternFill');
      final grad = _c(f, 'gradientFill');
      if (p != null && _a(p, 'patternType') == 'solid') {
        _fills.add(_color(_c(p, 'fgColor')) ?? _color(_c(p, 'bgColor')));
      } else if (grad != null) {
        // Farbverlauf: erste Stützfarbe als Vollfarbe
        _fills.add(_color(_c(_cs(grad, 'stop').firstOrNull, 'color')));
      } else {
        _fills.add(null);
      }
    }
    for (final d in _cs(_c(root, 'dxfs'), 'dxf')) {
      final font = _c(d, 'font');
      final p = _c(_c(d, 'fill'), 'patternFill');
      int? fill;
      if (p != null && _a(p, 'patternType') != 'none') {
        fill = _color(_c(p, 'bgColor')) ?? _color(_c(p, 'fgColor'));
      }
      final u = _c(font, 'u');
      _dxfs.add(
        CondFmt(
          fill: fill,
          color: _color(_c(font, 'color')),
          bold: _on(_c(font, 'b')),
          italic: _on(_c(font, 'i')),
          strike: _on(_c(font, 'strike')),
          underline: u != null && _a(u, 'val') != 'none',
        ),
      );
    }
    for (final bd in _cs(_c(root, 'borders'), 'border')) {
      var mask = 0;
      int? col;
      void side(String name, int shift) {
        final e = _c(bd, name);
        final w = switch (_a(e, 'style')) {
          null || 'none' => 0,
          'medium' || 'mediumDashed' || 'mediumDashDot' || 'mediumDashDotDot' || 'slantDashDot' => 2,
          'thick' || 'double' => 3,
          _ => 1,
        };
        if (w == 0) return;
        mask |= w << shift;
        col ??= _color(_c(e, 'color'));
      }

      side('top', CellStyle.top);
      side('right', CellStyle.right);
      side('bottom', CellStyle.bottom);
      side('left', CellStyle.left);
      _borders.add((mask: mask, color: col == 0xFF000000 ? null : col));
    }
    for (final x in _cs(_c(root, 'cellXfs'), 'xf')) {
      final bid = int.tryParse(_a(x, 'borderId') ?? '') ?? 0;
      final bo = bid < _borders.length ? _borders[bid] : null;
      final nf = int.tryParse(_a(x, 'numFmtId') ?? '') ?? 0;
      final font = int.tryParse(_a(x, 'fontId') ?? '') ?? 0;
      final fill = int.tryParse(_a(x, 'fillId') ?? '') ?? 0;
      final h = _a(_c(x, 'alignment'), 'horizontal');
      final align = switch (h) {
        'left' => 1,
        'center' || 'centerContinuous' => 2,
        'right' => 3,
        _ => 0,
      };
      final wrap = _a(_c(x, 'alignment'), 'wrapText') == '1' || _a(_c(x, 'alignment'), 'wrapText') == 'true';
      final fmt = _numFmts.containsKey(nf) ? _customFmt(_numFmts[nf]!) : _builtinFmt(nf);
      final fo = font < _fonts.length ? _fonts[font] : null;
      _xfs.add(
        CellStyle(
          align: align,
          fill: fill < _fills.length ? _fills[fill] : null,
          color: fo?.color,
          bold: fo?.b ?? false,
          italic: fo?.i ?? false,
          fmt: fmt,
          wrap: wrap,
          underline: fo?.u ?? 0,
          strike: fo?.strike ?? false,
          size: fo?.sz,
          font: fo?.name,
          border: bo?.mask ?? 0,
          borderColor: bo == null || bo.mask == 0 ? null : bo.color,
          unlocked: _a(_c(x, 'protection'), 'locked') == '0' || _a(_c(x, 'protection'), 'locked') == 'false',
        ),
      );
    }
  }

  XlsxImportResult run() {
    _readTheme();
    _readShared();
    _readStyles();
    final wbDoc = _docUtf8('xl/workbook.xml')!;
    final rels = <String, String>{};
    final relDoc = _docUtf8('xl/_rels/workbook.xml.rels');
    if (relDoc != null) {
      for (final r in _all(relDoc, 'Relationship')) {
        final id = _a(r, 'Id');
        final t = _a(r, 'Target');
        if (id != null && t != null) {
          rels[id] = t.startsWith('/') ? t.substring(1) : 'xl/$t';
        }
      }
    }
    final wb = Workbook();
    wb.sheets.clear();
    var skippedNames = 0;
    final sheetNames = [for (final s in _all(wbDoc, 'sheet')) _a(s, 'name') ?? ''];
    _sheetNames = sheetNames;
    for (final dn in _all(wbDoc, 'definedName')) {
      final nm = _a(dn, 'name') ?? '';
      if (nm.startsWith('_xlnm') || _a(dn, 'localSheetId') != null || _truth(_a(dn, 'hidden'))) continue;
      try {
        final n = FormulaParser.parse(_unXlfn(dn.innerText.trim()), english: true);
        if (!Workbook.validName(nm) || (n is! RefNode && n is! RangeNode)) throw const FormatException();
        final first = n is RefNode ? n : (n as RangeNode).a;
        if (first.sheet == null || !sheetNames.contains(first.sheet)) throw const FormatException();
        _names[nm] = formulaText(n);
      } catch (_) {
        skippedNames++;
      }
    }
    for (final s in _all(wbDoc, 'sheet')) {
      final name = _a(s, 'name') ?? 'Tabelle${wb.sheets.length + 1}';
      final rid = _a(s, 'id');
      final path = rid == null ? null : rels[rid];
      final sh = Sheet(wb.uniqueSheetName(name.length > 31 ? name.substring(0, 31) : name));
      wb.sheets.add(sh);
      final doc = path == null ? null : _docUtf8(path);
      if (doc == null) {
        notes.add('Blatt „$name“ konnte nicht gelesen werden.');
        continue;
      }
      _readSheet(sh, doc.rootElement);
      _readLinks(sh, doc.rootElement, path!);
      _readNotes(sh, path);
      _readTables(sh, path);
      _readCharts(sh, name, doc.rootElement, path);
    }
    // Diagramme anderer Blätter auf die (vielleicht angepassten) Namen lenken.
    for (final sh in wb.sheets) {
      for (final ch in sh.charts) {
        final i = ch.src == null ? -1 : sheetNames.indexOf(ch.src!);
        if (i >= 0 && i < wb.sheets.length) ch.src = wb.sheets[i].name;
      }
    }
    _readPrintNames(wb, wbDoc);
    final lostPivots = _readPivots(wb, wbDoc, rels);
    if (wb.sheets.isEmpty) wb.sheets.add(Sheet('Tabelle1'));
    _names.forEach((k, v) {
      // Blattnamen können durch Umbenennen beim Import abweichen; Bezug nur übernehmen, wenn das Blatt existiert.
      wb.names[k] = v;
    });
    if (_protected > 0) {
      notes.add(
        '$_protected Blatt/Blätter waren in Excel geschützt. '
        '${_pwKept > 0 ? '$_pwKept mit Kennwort (wird übernommen und beim Aufheben abgefragt). ' : 'Ohne Kennwort. '}'
        'Excel-Kennwörter sind schwach gesichert; das ist kein Schutz vor Absicht.',
      );
    }
    if (skippedNames > 0) {
      notes.add('$skippedNames benannte Bereiche (Formeln, Konstanten, nur für ein Blatt gültig) wurden nicht übernommen.');
    }
    if (_fallbacks > 0) {
      notes.add(
        '$_fallbacks Formel${_fallbacks == 1 ? '' : 'n'} nutzen Funktionen, die Feder nicht kennt '
        '(oder Bezüge auf andere Dateien); dort steht der zuletzt berechnete Wert.',
      );
    }
    if (_chartsRead > 0) {
      notes.add('$_chartsRead Diagramm${_chartsRead == 1 ? '' : 'e'} aus der Excel-Datei übernommen (bleiben mit den Zellen verbunden).');
    }
    if (_imagesSkipped > 0) notes.add('$_imagesSkipped Bild${_imagesSkipped == 1 ? '' : 'er'} fehlten in der Datei oder waren nur verknüpft.');
    if (_chartsSkipped > 0) {
      notes.add(
        '$_chartsSkipped Diagramm${_chartsSkipped == 1 ? '' : 'e'} konnten nicht übernommen werden '
        '(Streu-/Netz-/Kombidiagramme oder Daten aus verstreuten Zellen; in Feder neu anlegen).',
      );
    }
    if (_merged > 0) notes.add('$_merged verbundene Bereiche konnten nicht übernommen werden.');
    if (_linksSkipped > 0) notes.add('$_linksSkipped Hyperlinks mit unbekanntem oder unerlaubtem Ziel wurden nicht übernommen.');
    if (_condSkipped > 0) {
      notes.add(
        '$_condSkipped Regeln der bedingten Formatierung (z. B. Symbolsätze, '
        'Datumsregeln) werden noch nicht unterstützt.',
      );
    }
    if (lostPivots > 0) {
      notes.add('$lostPivots Pivot-Tabelle(n) mit Filtern oder Sonderfunktionen: ihre Werte stehen als feste Zahlen im Blatt.');
    }
    var filled = 0;
    var total = 0;
    for (final sh in wb.sheets) {
      for (final c in sh.cells.values) {
        if (c.raw.isNotEmpty) total++;
        if (c.style.fill != null) filled++;
      }
    }
    final summary = '${wb.sheets.length} Blatt/Blätter, $total Zellen mit Inhalt, $filled Zellen mit Füllfarbe.';
    return XlsxImportResult(wb, notes, summary: summary);
  }

  void _readSheet(Sheet sh, XmlElement root) {
    final colStyles = <int, CellStyle>{};
    final rowStyles = <int, CellStyle>{};
    for (final col in _cs(_c(root, 'cols'), 'col')) {
      final min = int.tryParse(_a(col, 'min') ?? '');
      final max = int.tryParse(_a(col, 'max') ?? '');
      final w = double.tryParse(_a(col, 'width') ?? '');
      if (min == null || max == null) continue;
      final xs = int.tryParse(_a(col, 'style') ?? '');
      final xst = xs != null && xs > 0 && xs < _xfs.length && !_xfs[xs].isDefault ? _xfs[xs] : null;
      for (var c = min - 1; c < math.min(max, min + 200); c++) {
        if (c < 0 || c >= maxSheetCols) continue;
        if (w != null) sh.colWidths[c] = _colPx(w).roundToDouble();
        if (xst != null) colStyles[c] = xst;
      }
    }
    final pane = _c(_c(_c(root, 'sheetViews'), 'sheetView'), 'pane');
    if (pane != null && (_a(pane, 'state') ?? '').startsWith('frozen')) {
      sh.freezeCols = (double.tryParse(_a(pane, 'xSplit') ?? '') ?? 0).toInt().clamp(0, 200);
      sh.freezeRows = (double.tryParse(_a(pane, 'ySplit') ?? '') ?? 0).toInt().clamp(0, 200);
    }
    final sp = _c(root, 'sheetProtection');
    final protectedFlag = sp != null && _truth(_a(sp, 'sheet'));
    if (protectedFlag) _protected++;
    final pwAttr = sp == null ? null : _a(sp, 'password');
    if (protectedFlag && pwAttr != null && RegExp(r'^[0-9A-Fa-f]{1,4}$').hasMatch(pwAttr)) {
      sh.protectHash = pwAttr.toUpperCase().padLeft(4, '0');
      _pwKept++;
    }
    final af = _c(root, 'autoFilter');
    if (af != null) {
      final parts = (_a(af, 'ref') ?? '').split(':');
      final a = parseCellRef(parts.first);
      final b = parseCellRef(parts.length > 1 ? parts[1] : parts.first);
      if (a != null && b != null && b.row > a.row && b.col >= a.col) {
        sh.filter = SheetFilter(a.col, a.row, b.col, b.row);
      }
    }
    final seen = <int>{};
    var usedR = -1;
    var usedC = -1;
    final masters = <String, ({int c, int r, Node node})>{};
    for (final row in _cs(_c(root, 'sheetData'), 'row')) {
      final rn = int.tryParse(_a(row, 'r') ?? '');
      final ht = double.tryParse(_a(row, 'ht') ?? '');
      if (rn != null && ht != null && _truth(_a(row, 'customHeight')) && rn - 1 < maxSheetRows) {
        sh.rowHeights[rn - 1] = _rowPx(ht).roundToDouble();
      }
      if (rn != null && _truth(_a(row, 'hidden')) && rn - 1 < maxSheetRows) sh.hiddenRows.add(rn - 1);
      final rs = int.tryParse(_a(row, 's') ?? '');
      if (rn != null && rs != null && rs > 0 && rs < _xfs.length && _truth(_a(row, 'customFormat')) && !_xfs[rs].isDefault) {
        rowStyles[rn - 1] = _xfs[rs];
      }
      for (final cell in _cs(row, 'c')) {
        final ref = parseCellRef(_a(cell, 'r') ?? '');
        if (ref == null) continue;
        seen.add(Sheet.key(ref.col, ref.row));
        if (ref.row > usedR) usedR = ref.row;
        if (ref.col > usedC) usedC = ref.col;
        _readCell(sh, cell, ref.col, ref.row, masters);
      }
    }
    // Zeilen- und Spaltenformate gelten für Zellen, die nicht einzeln vorkommen.
    void paint(int c, int r, CellStyle st) {
      final k = Sheet.key(c, r);
      if (!seen.add(k)) return;
      (sh.cells[k] ?? (sh.cells[k] = SheetCell(''))).style = st;
    }
    for (final e in rowStyles.entries) {
      for (var c = 0; c <= usedC; c++) {
        paint(c, e.key, e.value);
      }
    }
    for (final e in colStyles.entries) {
      for (var r = 0; r <= usedR; r++) {
        paint(e.key, r, e.value);
      }
    }
    _readMerges(sh, root);
    _readBreaks(sh, root);
    _readPage(sh, root);
    _readCond(sh, root);
    _readValidations(sh, root);
    sh.protected = protectedFlag;
    sh.dirty();
  }

  /// „Als Tabelle formatiert“: Überschrift und Streifen werden als feste
  /// Farben übernommen. Zellen mit eigener Füllung bleiben, wie sie sind.
  void _readTables(Sheet sh, String sheetPath) {
    final slash = sheetPath.lastIndexOf('/');
    final dir = sheetPath.substring(0, slash + 1);
    final rels = _docUtf8('${dir}_rels/${sheetPath.substring(slash + 1)}.rels');
    if (rels == null) return;
    for (final r in _all(rels, 'Relationship')) {
      final t = _a(r, 'Target');
      if (t == null || !(_a(r, 'Type') ?? '').endsWith('/table')) continue;
      final path = t.startsWith('/')
          ? t.substring(1)
          : Uri.parse(dir).resolve(t).path;
      final table = _docUtf8(path)?.rootElement;
      if (table != null) _paintTable(sh, table);
    }
  }

  void _paintTable(Sheet sh, XmlElement table) {
    final parts = (_a(table, 'ref') ?? '').split(':');
    final a = parseCellRef(parts.first);
    final b = parseCellRef(parts.last);
    if (a == null || b == null) return;
    if ((b.row - a.row + 1) * (b.col - a.col + 1) > 200000) return;
    final info = _c(table, 'tableStyleInfo');
    final m = RegExp(r'^TableStyle(Light|Medium|Dark)(\d+)$')
        .firstMatch(_a(info, 'name') ?? '');
    if (m == null) return;
    // Je Siebenergruppe: neutral, dann die sechs Akzentfarben des Designs.
    final k = (int.parse(m.group(2)!) - 1) % 7;
    final base = k == 0 ? _themeColors[1] : _themeColors[3 + k];
    final kind = m.group(1)!;
    final head = (_a(table, 'headerRowCount') ?? '1') != '0';
    final total = (int.tryParse(_a(table, 'totalsRowCount') ?? '') ?? 0) > 0;
    final stripes = _truth(_a(info, 'showRowStripes'));
    for (var r = a.row; r <= b.row; r++) {
      final isHead = head && r == a.row;
      final isTotal = total && r == b.row;
      final odd = (r - a.row - (head ? 1 : 0)).isEven;
      int? fill;
      int? color;
      var bold = isHead || isTotal;
      if (isHead && kind != 'Light') {
        fill = kind == 'Dark' ? _themeColors[1] : base;
        color = 0xFFFFFFFF;
      } else if (stripes && !isHead && !isTotal && odd) {
        fill = _tint(base, kind == 'Dark' ? 0.6 : 0.8);
      }
      if (fill == null && !bold) continue;
      for (var c = a.col; c <= b.col; c++) {
        final key = Sheet.key(c, r);
        final cell = sh.cells[key] ?? (sh.cells[key] = SheetCell(''));
        final st = cell.style;
        // Eigene Füllung der Zelle geht vor, samt ihrer Schriftfarbe.
        if (st.fill != null) continue;
        cell.style = st.copyWith(
          fill: fill,
          color: st.color ?? color,
          bold: st.bold || bold,
        );
      }
    }
    if (sh.filter == null && head && _c(table, 'autoFilter') != null) {
      if (b.row > a.row) sh.filter = SheetFilter(a.col, a.row, b.col, b.row);
    }
    sh.dirty();
  }

  String? _boundText(String kind, String f) {
    final v = double.tryParse(f.trim());
    if (v == null) return null;
    if (kind == 'date') {
      final d = serialToDate(v);
      return '${d.day.toString().padLeft(2, '0')}.${d.month.toString().padLeft(2, '0')}.${d.year}';
    }
    return v == v.roundToDouble() ? v.toInt().toString() : v.toString().replaceAll('.', ',');
  }

  String? _boundOrFormula(String kind, String f) {
    final t = _boundText(kind, f);
    if (t != null || f.trim().isEmpty) return t;
    try {
      return '=${formulaText(FormulaParser.parse(_unXlfn(f.trim()), english: true))}';
    } catch (_) {
      return null;
    }
  }

  void _readValidations(Sheet sh, XmlElement root) {
    const ops = {
      'between': 'between',
      'notBetween': 'notBetween',
      'equal': 'eq',
      'notEqual': 'ne',
      'greaterThan': 'gt',
      'lessThan': 'lt',
      'greaterThanOrEqual': 'ge',
      'lessThanOrEqual': 'le',
    };
    for (final d in _cs(_c(root, 'dataValidations'), 'dataValidation')) {
      final kind = switch (_a(d, 'type')) {
        'list' => 'list',
        'whole' => 'whole',
        'decimal' => 'decimal',
        'date' => 'date',
        'textLength' => 'len',
        _ => null,
      };
      if (kind == null) continue;
      final f1 = (_c(d, 'formula1')?.innerText ?? '').trim();
      final f2 = (_c(d, 'formula2')?.innerText ?? '').trim();
      final op = ops[_a(d, 'operator') ?? 'between'] ?? 'between';
      String? a;
      var b = '';
      if (kind == 'list') {
        if (f1.length >= 2 && f1.startsWith('"') && f1.endsWith('"')) {
          a = f1
              .substring(1, f1.length - 1)
              .replaceAll('""', '"')
              .split(',')
              .map((e) => e.trim())
              .where((e) => e.isNotEmpty)
              .join(';');
        } else {
          try {
            final n = FormulaParser.parse(_unXlfn(f1), english: true);
            if (n is RefNode || n is RangeNode) {
              a = '=${formulaText(n)}';
            } else if (n is CallNode) {
              a = '=${formulaText(n)}';
            } else if (RegExp(r'^[A-Za-z_][A-Za-z0-9_.]*$').hasMatch(f1)) {
              a = '=$f1';
            }
          } catch (_) {
            if (RegExp(r'^[A-Za-z_][A-Za-z0-9_.]*$').hasMatch(f1)) a = '=$f1';
          }
        }
      } else {
        a = _boundOrFormula(kind, f1);
        if (op == 'between' || op == 'notBetween') {
          final t = _boundOrFormula(kind, f2);
          if (t == null) a = null;
          b = t ?? '';
        }
      }
      if (a == null || a.isEmpty) continue;
      final style = _a(d, 'errorStyle');
      final showErr = _truth(_a(d, 'showErrorMessage'));
      final stop = showErr && (style == null || style == 'stop');
      final msg = _a(d, 'error') ?? '';
      for (final part in (_a(d, 'sqref') ?? '').split(RegExp(r'\s+'))) {
        if (part.isEmpty) continue;
        final ab = part.split(':');
        final p1 = parseCellRef(ab.first);
        final p2 = parseCellRef(ab.length > 1 ? ab[1] : ab.first);
        if (p1 == null || p2 == null) continue;
        sh.validations.add(
          DataValidation(
            c1: math.min(p1.col, p2.col),
            r1: math.min(p1.row, p2.row),
            c2: math.max(p1.col, p2.col),
            r2: math.max(p1.row, p2.row),
            kind: kind,
            op: op,
            a: a,
            b: b,
            allowBlank: _truth(_a(d, 'allowBlank')),
            stop: stop,
            message: msg,
          ),
        );
      }
    }
  }

  String? _condFormula(String f, int dc, int dr) {
    try {
      var n = FormulaParser.parse(_unXlfn(f), english: true);
      if (!formulaSupported(n, names: _nameSet)) return null;
      if (dc != 0 || dr != 0) n = shiftFormula(n, dc, dr);
      return formulaText(n);
    } catch (_) {
      return null;
    }
  }

  void _readCond(Sheet sh, XmlElement root) {
    final found = <({int prio, int seq, CondRule rule})>[];
    var seq = 0;
    for (final cf in _cs(root, 'conditionalFormatting')) {
      final ranges = <({int c1, int r1, int c2, int r2})>[];
      for (final part in (_a(cf, 'sqref') ?? '').split(RegExp(r'\s+'))) {
        if (part.isEmpty) continue;
        final ab = part.split(':');
        final a = parseCellRef(ab.first);
        final b = parseCellRef(ab.length > 1 ? ab[1] : ab.first);
        if (a == null || b == null) continue;
        ranges.add((c1: math.min(a.col, b.col), r1: math.min(a.row, b.row), c2: math.max(a.col, b.col), r2: math.max(a.row, b.row)));
      }
      if (ranges.isEmpty) {
        _condSkipped += _cs(cf, 'cfRule').length;
        continue;
      }
      for (final rule in _cs(cf, 'cfRule')) {
        final prio = int.tryParse(_a(rule, 'priority') ?? '') ?? 1 << 20;
        final built = _buildCond(rule, ranges);
        if (built == null) {
          _condSkipped++;
          continue;
        }
        for (final r in built) {
          found.add((prio: prio, seq: seq++, rule: r));
        }
      }
    }
    found.sort((a, b) => a.prio != b.prio ? a.prio.compareTo(b.prio) : a.seq.compareTo(b.seq));
    sh.condRules.addAll(found.map((e) => e.rule));
  }

  List<CondRule>? _buildCond(XmlElement rule, List<({int c1, int r1, int c2, int r2})> ranges) {
    final type = _a(rule, 'type');
    final dxfId = int.tryParse(_a(rule, 'dxfId') ?? '');
    final fmt = dxfId != null && dxfId >= 0 && dxfId < _dxfs.length ? _dxfs[dxfId] : const CondFmt();
    final stop = _truth(_a(rule, 'stopIfTrue'));
    final forms = [for (final f in _cs(rule, 'formula')) f.innerText];
    final base = ranges.first;
    // Formeln sind relativ zur Zelle oben links des ersten Bereichs; hier je Bereich neu verankert.
    List<String>? formulas(int n, ({int c1, int r1, int c2, int r2}) rg) {
      if (forms.length < n) return null;
      final out = <String>[];
      for (var i = 0; i < n; i++) {
        final t = _condFormula(forms[i], rg.c1 - base.c1, rg.r1 - base.r1);
        if (t == null) return null;
        out.add(t);
      }
      return out;
    }

    CondRule make(({int c1, int r1, int c2, int r2}) rg, String t,
        {String op = '', List<String>? args, List<int>? colors, List<String>? kinds, List<String>? vals, int rank = 10, bool percent = false}) =>
        CondRule(c1: rg.c1, r1: rg.r1, c2: rg.c2, r2: rg.r2, type: t, op: op, args: args, fmt: fmt, colors: colors, kinds: kinds, vals: vals, stop: stop, rank: rank, percent: percent);

    switch (type) {
      case 'cellIs':
        final op = switch (_a(rule, 'operator')) {
          'greaterThan' => 'gt',
          'greaterThanOrEqual' => 'ge',
          'lessThan' => 'lt',
          'lessThanOrEqual' => 'le',
          'equal' => 'eq',
          'notEqual' => 'ne',
          'between' => 'between',
          'notBetween' => 'nbetween',
          _ => null,
        };
        if (op == null) return null;
        final two = op == 'between' || op == 'nbetween';
        final out = <CondRule>[];
        for (final rg in ranges) {
          final a = formulas(two ? 2 : 1, rg);
          if (a == null) return null;
          out.add(make(rg, 'cell', op: op, args: a));
        }
        return out;
      case 'expression':
        final out = <CondRule>[];
        for (final rg in ranges) {
          final a = formulas(1, rg);
          if (a == null) return null;
          out.add(make(rg, 'expr', args: a));
        }
        return out;
      case 'containsText' || 'notContainsText' || 'beginsWith' || 'endsWith':
        final text = _a(rule, 'text');
        if (text == null) return null;
        final op = switch (type) {
          'containsText' => 'contains',
          'notContainsText' => 'notContains',
          'beginsWith' => 'begins',
          _ => 'ends',
        };
        return [for (final rg in ranges) make(rg, 'text', op: op, args: [text])];
      case 'colorScale':
        final cs = _c(rule, 'colorScale');
        final vo = _cs(cs, 'cfvo');
        final cols = [for (final c in _cs(cs, 'color')) _color(c)];
        if (vo.length < 2 || vo.length != cols.length || cols.contains(null)) return null;
        final kinds = <String>[];
        final vals = <String>[];
        for (final v in vo) {
          final k = _a(v, 'type');
          if (k != 'min' && k != 'max' && k != 'num' && k != 'percent' && k != 'percentile') return null;
          kinds.add(k!);
          vals.add(_a(v, 'val') ?? '0');
        }
        return [for (final rg in ranges) make(rg, 'scale', colors: [for (final c in cols) c!], kinds: kinds, vals: vals)];
      case 'dataBar':
        final db = _c(rule, 'dataBar');
        final vo = _cs(db, 'cfvo');
        final col = _cs(db, 'color').map(_color).firstOrNull;
        if (vo.length != 2 || col == null) return null;
        final kinds = <String>[];
        final vals = <String>[];
        for (final v in vo) {
          final k = _a(v, 'type');
          if (k != 'min' && k != 'max' && k != 'num' && k != 'percent' && k != 'percentile') return null;
          kinds.add(k!);
          vals.add(_a(v, 'val') ?? '0');
        }
        return [for (final rg in ranges) make(rg, 'bar', colors: [col], kinds: kinds, vals: vals)];
      case 'top10':
        return [
          for (final rg in ranges)
            make(
              rg,
              'top',
              op: _truth(_a(rule, 'bottom')) ? 'bottom' : 'top',
              rank: (int.tryParse(_a(rule, 'rank') ?? '') ?? 10).clamp(1, 1000),
              percent: _truth(_a(rule, 'percent')),
            ),
        ];
      case 'aboveAverage':
        if (_a(rule, 'stdDev') != null) return null;
        final above = _a(rule, 'aboveAverage') == null || _truth(_a(rule, 'aboveAverage'));
        final eq = _truth(_a(rule, 'equalAverage'));
        final op = above ? (eq ? 'aboveEq' : 'above') : (eq ? 'belowEq' : 'below');
        return [for (final rg in ranges) make(rg, 'avg', op: op)];
      case 'duplicateValues':
        return [for (final rg in ranges) make(rg, 'dup', op: 'dup')];
      case 'uniqueValues':
        return [for (final rg in ranges) make(rg, 'dup', op: 'unique')];
      case 'containsBlanks':
        return [for (final rg in ranges) make(rg, 'blank', op: 'blank')];
      case 'notContainsBlanks':
        return [for (final rg in ranges) make(rg, 'blank', op: 'notblank')];
    }
    return null;
  }

  /// Löst einen Verweis aus einer Beziehungsdatei relativ zum Teil [base] auf.
  String _resolvePart(String base, String target) {
    if (target.startsWith('/')) return target.substring(1);
    final parts = base.split('/')..removeLast();
    for (final seg in target.split('/')) {
      if (seg == '..') {
        if (parts.isNotEmpty) parts.removeLast();
      } else if (seg != '.' && seg.isNotEmpty) {
        parts.add(seg);
      }
    }
    return parts.join('/');
  }

  Map<String, String> _relsOf(String part) {
    final slash = part.lastIndexOf('/');
    final relDoc = _docUtf8('${part.substring(0, slash + 1)}_rels/${part.substring(slash + 1)}.rels');
    final out = <String, String>{};
    if (relDoc == null) return out;
    for (final r in _all(relDoc, 'Relationship')) {
      final id = _a(r, 'Id'), t = _a(r, 'Target');
      if (id != null && t != null) out[id] = _resolvePart(part, t);
    }
    return out;
  }

  /// Pivot-Tabellen übernehmen; liefert, wie viele zu besonders dafür sind.
  int _readPivots(Workbook wb, XmlDocument wbDoc, Map<String, String> rels) {
    var lost = 0;
    var i = -1;
    for (final s in _all(wbDoc, 'sheet')) {
      i++;
      final path = rels[_a(s, 'id') ?? ''];
      if (path == null || i >= wb.sheets.length) continue;
      for (final part in _relsOf(path).values) {
        if (!part.contains('pivotTables/')) continue;
        final p = _readPivot(part);
        if (p == null || wb.sheetIndexByName(p.source) == null) {
          lost++;
        } else {
          wb.sheets[i].pivots.add(p);
        }
      }
    }
    return lost;
  }

  SheetPivot? _readPivot(String part) {
    final table = _docUtf8(part)?.rootElement;
    final cachePart = _relsOf(part).values.where((v) => v.contains('pivotCacheDefinition')).firstOrNull;
    if (table == null || cachePart == null) return null;
    final cache = _docUtf8(cachePart)?.rootElement;
    final src = _c(_c(cache, 'cacheSource'), 'worksheetSource');
    final from = (_a(src, 'ref') ?? '').split(':');
    final to = (_a(_c(table, 'location'), 'ref') ?? '').split(':');
    if (from.length != 2 || to.length != 2 || _c(table, 'pageFields') != null) return null;
    final a = parseCellRef(from[0]), b = parseCellRef(from[1]), c = parseCellRef(to[0]), d = parseCellRef(to[1]);
    final source = _a(src, 'sheet');
    if (a == null || b == null || c == null || d == null || source == null) return null;
    List<int> list(String name) => [
      for (final f in _cs(_c(table, name), 'field')) int.tryParse(_a(f, 'x') ?? '') ?? -1,
    ];
    final cols = [for (final x in list('colFields')) if (x >= 0) x];
    if (cols.length > 1) return null;
    final values = <PivotValue>[];
    for (final f in _cs(_c(table, 'dataFields'), 'dataField')) {
      final agg = _a(f, 'subtotal') ?? 'sum';
      if (!pivotAggs.containsKey(agg) || _a(f, 'showDataAs') != null) return null;
      values.add(PivotValue(int.tryParse(_a(f, 'fld') ?? '') ?? -1, agg));
    }
    final p = SheetPivot(
      source: source,
      c1: a.col,
      r1: a.row,
      c2: b.col,
      r2: b.row,
      col: c.col,
      row: c.row,
      outW: d.col - c.col + 1,
      outH: d.row - c.row + 1,
      rows: [for (final x in list('rowFields')) if (x >= 0) x],
      column: cols.firstOrNull,
      values: values,
    );
    return p.valid ? p : null;
  }

  /// Diagramme eines Blatts (Säulen, Balken, Linie, Fläche, Kreis) mit Daten aus demselben Blatt.
  void _readCharts(Sheet sh, String origName, XmlElement root, String sheetPath) {
    final dr = _c(root, 'drawing');
    final rid = _a(dr, 'id');
    if (dr == null || rid == null) return;
    final drawingPath = _relsOf(sheetPath)[rid];
    if (drawingPath == null) return;
    final doc = _docUtf8(drawingPath);
    if (doc == null) return;
    final drels = _relsOf(drawingPath);
    double colX(int c) {
      var x = 0.0;
      for (var i = 0; i < c; i++) {
        x += sh.colWidths[i] ?? 96.0;
      }
      return x;
    }

    double rowY(int r) {
      var y = 0.0;
      for (var i = 0; i < r; i++) {
        y += sh.rowHeights[i] ?? 30.0;
      }
      return y;
    }

    double emu(String? v) => (double.tryParse(v ?? '') ?? 0) / 9525 * 1.5;
    (double, double)? corner(XmlElement? e) {
      if (e == null) return null;
      final c = int.tryParse(_c(e, 'col')?.innerText.trim() ?? '');
      final r = int.tryParse(_c(e, 'row')?.innerText.trim() ?? '');
      if (c == null || r == null) return null;
      return (colX(c) + emu(_c(e, 'colOff')?.innerText.trim()), rowY(r) + emu(_c(e, 'rowOff')?.innerText.trim()));
    }

    for (final anchor in doc.rootElement.childElements) {
      final kind = anchor.name.local;
      if (kind != 'twoCellAnchor' && kind != 'oneCellAnchor' && kind != 'absoluteAnchor') continue;
      final frame = _all(anchor, 'graphicFrame').firstOrNull;
      if (frame == null) {
        _readImages(sh, anchor, kind, drels, corner, emu);
        continue;
      }
      final cref = _all(frame, 'chart').firstOrNull;
      final crid = _a(cref, 'id');
      final cpath = crid == null ? null : drels[crid];
      final cdoc = cpath == null ? null : _docUtf8(cpath);
      if (cdoc == null) {
        _chartsSkipped++;
        continue;
      }
      double x = 24, y = 24, w = 360, h = 240;
      if (kind == 'absoluteAnchor') {
        final pos = _c(anchor, 'pos');
        x = emu(_a(pos, 'x'));
        y = emu(_a(pos, 'y'));
        final ext = _c(anchor, 'ext');
        w = emu(_a(ext, 'cx'));
        h = emu(_a(ext, 'cy'));
      } else {
        final from = corner(_c(anchor, 'from'));
        if (from == null) {
          _chartsSkipped++;
          continue;
        }
        x = from.$1;
        y = from.$2;
        if (kind == 'oneCellAnchor') {
          final ext = _c(anchor, 'ext');
          w = emu(_a(ext, 'cx'));
          h = emu(_a(ext, 'cy'));
        } else {
          final to = corner(_c(anchor, 'to'));
          if (to != null) {
            w = to.$1 - x;
            h = to.$2 - y;
          }
        }
      }
      final ch = _parseChart(cdoc.rootElement, origName);
      if (ch == null) {
        _chartsSkipped++;
        continue;
      }
      ch
        ..x = x
        ..y = y
        ..w = w.clamp(80, 4000).toDouble()
        ..h = h.clamp(60, 4000).toDouble();
      sh.charts.add(ch);
      _chartsRead++;
    }
  }

  /// Bilder eines Ankers (auch gruppierte), unverändert übernommen.
  void _readImages(Sheet sh, XmlElement anchor, String kind, Map<String, String> drels, (double, double)? Function(XmlElement?) corner, double Function(String?) emu) {
    for (final pic in _all(anchor, 'pic')) {
      final blip = _all(pic, 'blip').firstOrNull;
      final id = _a(blip, 'embed');
      final path = id == null ? null : drels[id];
      final bytes = path == null ? null : files[path];
      var x = 24.0, y = 24.0, w = 0.0, h = 0.0;
      if (kind == 'absoluteAnchor') {
        x = emu(_a(_c(anchor, 'pos'), 'x'));
        y = emu(_a(_c(anchor, 'pos'), 'y'));
      } else {
        final from = corner(_c(anchor, 'from'));
        if (from != null) {
          x = from.$1;
          y = from.$2;
        }
      }
      if (kind == 'twoCellAnchor') {
        final to = corner(_c(anchor, 'to'));
        if (to != null) {
          w = to.$1 - x;
          h = to.$2 - y;
        }
      } else {
        w = emu(_a(_c(anchor, 'ext'), 'cx'));
        h = emu(_a(_c(anchor, 'ext'), 'cy'));
      }
      if (bytes == null || bytes.isEmpty) {
        _imagesSkipped++;
        continue;
      }
      final ext = path!.substring(path.lastIndexOf('.') + 1).toLowerCase();
      final image = SheetImage(bytes: Uint8List.fromList(bytes), ext: RegExp(r'^[a-z0-9]{1,5}$').hasMatch(ext) ? ext : 'bin', x: x, y: y, w: w <= 0 ? 240 : w, h: h <= 0 ? 180 : h);
      final xfrm = _all(pic, 'xfrm').firstOrNull;
      image
        ..rot = (int.tryParse(_a(xfrm, 'rot') ?? '') ?? 0) / 60000 % 360
        ..flipH = const {'1', 'true'}.contains(_a(xfrm, 'flipH'))
        ..flipV = const {'1', 'true'}.contains(_a(xfrm, 'flipV'));
      final src = _all(pic, 'srcRect').firstOrNull;
      double cut(String side) => ((int.tryParse(_a(src, side) ?? '') ?? 0) / 100000).clamp(0.0, 0.95).toDouble();
      image
        ..cropL = cut('l')
        ..cropT = cut('t')
        ..cropR = cut('r')
        ..cropB = cut('b');
      if (image.sideways) _swapSides(image);
      sh.images.add(image);
    }
  }

  /// Verweis wie `'Blatt 1'!$A$1:$B$5`; null bei unbekanntem Blatt oder Unsinn.
  ({String sheet, int c1, int r1, int c2, int r2})? _chartRef(String? f) {
    if (f == null) return null;
    final t = f.trim();
    final bang = t.lastIndexOf('!');
    if (bang < 0) return null;
    var sn = t.substring(0, bang);
    if (sn.startsWith("'") && sn.endsWith("'") && sn.length >= 2) {
      sn = sn.substring(1, sn.length - 1).replaceAll("''", "'");
    }
    if (!_sheetNames.contains(sn)) return null;
    final parts = t.substring(bang + 1).split(':');
    if (parts.isEmpty || parts.length > 2) return null;
    final a = parseCellRef(parts.first);
    final b = parseCellRef(parts.last);
    if (a == null || b == null) return null;
    return (
      sheet: sn,
      c1: math.min(a.col, b.col),
      r1: math.min(a.row, b.row),
      c2: math.max(a.col, b.col),
      r2: math.max(a.row, b.row),
    );
  }

  SheetChart? _parseChart(XmlElement root, String sheetName) {
    final chart = _c(root, 'chart');
    final plot = _c(chart, 'plotArea');
    if (chart == null || plot == null) return null;
    String? type;
    XmlElement? group;
    for (final e in plot.childElements) {
      switch (e.name.local) {
        case 'barChart' || 'bar3DChart':
          type = _a(_c(e, 'barDir'), 'val') == 'bar' ? 'bar' : 'column';
        case 'lineChart' || 'line3DChart' || 'areaChart' || 'area3DChart':
          type = 'line';
        case 'pieChart' || 'pie3DChart' || 'doughnutChart':
          type = 'pie';
        case 'scatterChart':
          type = 'scatter';
        case 'radarChart':
          type = 'radar';
        default:
          continue;
      }
      group = e;
      break;
    }
    if (group == null || type == null) return null;
    final sers = _cs(group, 'ser').toList();
    if (sers.isEmpty || sers.length > 24) return null;
    final vals = <({String sheet, int c1, int r1, int c2, int r2})>[];
    final txs = <({String sheet, int c1, int r1, int c2, int r2})?>[];
    ({String sheet, int c1, int r1, int c2, int r2})? cat;
    for (final ser in sers) {
      final v = _chartRef(_c(_c(_c(ser, 'val') ?? _c(ser, 'yVal'), 'numRef'), 'f')?.innerText);
      if (v == null) return null;
      if (vals.isNotEmpty && v.sheet != vals.first.sheet) return null;
      vals.add(v);
      final tx = _c(_c(_c(ser, 'tx'), 'strRef'), 'f');
      final t = tx == null ? null : _chartRef(tx.innerText);
      txs.add(t?.sheet == v.sheet ? t : null);
      final cc = _c(ser, 'cat') ?? _c(ser, 'xVal');
      final cf = _c(_c(cc, 'strRef'), 'f') ?? _c(_c(cc, 'numRef'), 'f');
      final cr = cf == null ? null : _chartRef(cf.innerText);
      if (cf != null && cr?.sheet != v.sheet) return null;
      if (cr != null) {
        if (cat != null && (cat.c1 != cr.c1 || cat.r1 != cr.r1 || cat.c2 != cr.c2 || cat.r2 != cr.r2)) return null;
        cat = cr;
      }
    }
    final first = vals.first;
    final colMode = first.c1 == first.c2;
    final rowMode = !colMode && first.r1 == first.r2;
    if (!colMode && !rowMode) return null;
    var header = false, labels = false;
    int? lc;
    int c1, r1, c2, r2;
    if (colMode) {
      for (var i = 0; i < vals.length; i++) {
        if (vals[i].c1 != vals[i].c2 || vals[i].r1 != first.r1 || vals[i].r2 != first.r2) return null;
        if (vals[i].c1 != first.c1 + i) return null;
      }
      final last = vals.last;
      if (cat != null) {
        if (cat.c1 != cat.c2 || cat.r1 != first.r1 || cat.r2 != first.r2) return null;
        labels = true;
        if (cat.c1 != first.c1 - 1) lc = cat.c1;
      }
      if (txs.every((t) => t != null)) {
        for (var i = 0; i < vals.length; i++) {
          final t = txs[i]!;
          if (t.c1 != vals[i].c1 || t.c2 != t.c1 || t.r1 != first.r1 - 1 || t.r2 != t.r1) return null;
        }
        header = true;
      }
      c1 = labels && lc == null ? first.c1 - 1 : first.c1;
      c2 = last.c1;
      r1 = header ? first.r1 - 1 : first.r1;
      r2 = first.r2;
    } else {
      for (var i = 0; i < vals.length; i++) {
        if (vals[i].r1 != vals[i].r2 || vals[i].c1 != first.c1 || vals[i].c2 != first.c2) return null;
        if (vals[i].r1 != first.r1 + i) return null;
      }
      final last = vals.last;
      if (cat != null) {
        if (cat.r1 != cat.r2 || cat.c1 != first.c1 || cat.c2 != first.c2) return null;
        header = true;
        if (cat.r1 != first.r1 - 1) lc = cat.r1;
      }
      if (txs.every((t) => t != null)) {
        for (var i = 0; i < vals.length; i++) {
          final t = txs[i]!;
          if (t.r1 != vals[i].r1 || t.r2 != t.r1 || t.c1 != first.c1 - 1 || t.c2 != t.c1) return null;
        }
        labels = true;
      }
      c1 = labels ? first.c1 - 1 : first.c1;
      c2 = first.c2;
      r1 = header && lc == null ? first.r1 - 1 : first.r1;
      r2 = last.r1;
    }
    if (c2 >= maxSheetCols || r2 >= maxSheetRows) return null;
    var title = '';
    if (_a(_c(chart, 'autoTitleDeleted'), 'val') != '1') {
      final tt = _c(chart, 'title');
      if (tt != null) title = _all(tt, 't').map((e) => e.innerText).join().trim();
    }
    final lg = _c(chart, 'legend');
    // Excel kennt den Wasserfall hier als Säulen; die Art steht als eigener Vermerk dabei.
    if (type == 'column' && _all(root, 'kind').any((e) => e.getAttribute('v') == 'waterfall')) type = 'waterfall';
    return SheetChart(
      type: type,
      c1: c1,
      r1: r1,
      c2: c2,
      r2: r2,
      title: title,
      header: header,
      labels: labels,
      byRows: rowMode,
      legend: lg != null && !_on(_c(lg, 'delete')),
      src: first.sheet == sheetName ? null : first.sheet,
      lc: lc,
      hole: group.name.local == 'doughnutChart',
    );
  }

  /// Manuelle Seitenumbrüche: Excel nennt die Zeile/Spalte (1-basiert), nach der umgebrochen wird;
  /// Feder speichert „vor dieser Zeile/Spalte“ (0-basiert), das ist derselbe Wert.
  /// Hyperlinks: externe Ziele stehen in der Beziehungsdatei des Blatts, interne in `location`.
  void _readLinks(Sheet sh, XmlElement root, String sheetPath) {
    final hl = _c(root, 'hyperlinks');
    if (hl == null) return;
    final slash = sheetPath.lastIndexOf('/');
    final relPath = '${sheetPath.substring(0, slash + 1)}_rels/${sheetPath.substring(slash + 1)}.rels';
    final targets = <String, String>{};
    final relDoc = _docUtf8(relPath);
    if (relDoc != null) {
      for (final r in _all(relDoc, 'Relationship')) {
        final id = _a(r, 'Id'), t = _a(r, 'Target');
        if (id != null && t != null && (_a(r, 'Type') ?? '').endsWith('/hyperlink')) targets[id] = t;
      }
    }
    for (final h in _cs(hl, 'hyperlink')) {
      final ref = _a(h, 'ref');
      if (ref == null) continue;
      final rid = _a(h, 'id');
      final loc = _a(h, 'location');
      String? target;
      if (rid != null && targets.containsKey(rid)) {
        target = SheetLink.normalize(targets[rid]! + (loc != null && loc.isNotEmpty ? '#$loc' : ''));
      } else if (loc != null && loc.isNotEmpty) {
        target = SheetLink.normalize(SheetLink.fromLocation(loc));
      }
      if (target == null) {
        _linksSkipped++;
        continue;
      }
      // Bereich (A1:B2): Link an jede Zelle, höchstens 400 Zellen.
      final parts = ref.split(':');
      final a = parseCellRef(parts.first), b = parts.length > 1 ? parseCellRef(parts[1]) : a;
      if (a == null || b == null) continue;
      var n = 0;
      for (var r = a.row; r <= b.row && n < 400; r++) {
        for (var c = a.col; c <= b.col && n < 400; c++, n++) {
          sh.links[Sheet.key(c, r)] = target;
        }
      }
    }
  }

  var _linksSkipped = 0;

  /// Kommentare des Blatts. Neuere Unterhaltungen (mit Antworten) werden zu einem Text je Zelle.
  void _readNotes(Sheet sh, String sheetPath) {
    final slash = sheetPath.lastIndexOf('/');
    final dir = sheetPath.substring(0, slash + 1);
    final relDoc = _docUtf8('${dir}_rels/${sheetPath.substring(slash + 1)}.rels');
    if (relDoc == null) return;
    String? part(String type) {
      for (final r in _all(relDoc, 'Relationship')) {
        final t = _a(r, 'Target');
        if (t == null || !(_a(r, 'Type') ?? '').endsWith(type)) continue;
        if (t.startsWith('/')) return t.substring(1);
        return Uri.parse(dir).resolve(t).path;
      }
      return null;
    }

    void put(String? ref, String text, String author) {
      final at = ref == null ? null : parseCellRef(ref);
      if (at == null || text.trim().isEmpty || at.col >= maxSheetCols || at.row >= maxSheetRows) return;
      sh.notes[Sheet.key(at.col, at.row)] = SheetNote(text.trimRight(), author);
    }

    final plain = part('/comments');
    final doc = plain == null ? null : _docUtf8(plain);
    if (doc != null) {
      final authors = [for (final a in _all(doc, 'author')) a.innerText];
      for (final c in _all(doc, 'comment')) {
        final id = int.tryParse(_a(c, 'authorId') ?? '') ?? -1;
        put(_a(c, 'ref'), _all(c, 't').map((t) => t.innerText).join(), id >= 0 && id < authors.length ? authors[id] : '');
      }
    }
    final threaded = part('/threadedComment');
    final talk = threaded == null ? null : _docUtf8(threaded);
    if (talk != null) {
      final byRef = <String, List<String>>{};
      for (final c in _all(talk, 'threadedComment')) {
        final ref = _a(c, 'ref');
        if (ref != null) (byRef[ref] ??= []).add(_all(c, 'text').map((t) => t.innerText).join());
      }
      byRef.forEach((ref, texts) => put(ref, texts.join('\n'), ''));
    }
  }

  void _readPage(Sheet sh, XmlElement root) {
    final margins = _c(root, 'pageMargins');
    final setup = _c(root, 'pageSetup');
    final hf = _c(root, 'headerFooter');
    final opts = _c(root, 'printOptions');
    final fit = _truth(_a(_c(_c(root, 'sheetPr'), 'pageSetUpPr'), 'fitToPage'));
    final header = SheetPage.fromExcelText(_c(hf, 'oddHeader')?.innerText ?? '');
    final footer = SheetPage.fromExcelText(_c(hf, 'oddFooter')?.innerText ?? '');
    // Nur Seitenränder allein sind Excels Vorgabe und bedeuten kein eigenes Layout.
    if (setup == null && hf == null && opts == null && !fit) return;
    final p = SheetPage(header: header, footer: footer);
    double inch(String n, double d) {
      final v = double.tryParse(_a(margins, n) ?? '');
      return v == null || v < 0 || v > 8 ? d : v * 72;
    }

    p
      ..left = inch('left', p.left)
      ..right = inch('right', p.right)
      ..top = inch('top', p.top)
      ..bottom = inch('bottom', p.bottom)
      ..headerDist = inch('header', p.headerDist)
      ..footerDist = inch('footer', p.footerDist);
    final size = int.tryParse(_a(setup, 'paperSize') ?? '');
    for (final e in SheetPage.excelPaper.entries) {
      if (e.value == size) p.paper = e.key;
    }
    p
      ..landscape = _a(setup, 'orientation') == 'landscape'
      ..scale = (int.tryParse(_a(setup, 'scale') ?? '') ?? 100).clamp(10, 400)
      ..fit = fit
      ..fitW = int.tryParse(_a(setup, 'fitToWidth') ?? '') ?? 1
      ..fitH = int.tryParse(_a(setup, 'fitToHeight') ?? '') ?? 1
      ..gridlines = _truth(_a(opts, 'gridLines'))
      ..headings = _truth(_a(opts, 'headings'))
      ..centerH = _truth(_a(opts, 'horizontalCentered'))
      ..centerV = _truth(_a(opts, 'verticalCentered'));
    sh.page = p;
  }

  /// Druckbereich und Wiederholungszeilen/-spalten stehen als besondere Namen in der Mappe.
  void _readPrintNames(Workbook wb, XmlDocument wbDoc) {
    for (final dn in _all(wbDoc, 'definedName')) {
      final nm = _a(dn, 'name') ?? '';
      if (nm != '_xlnm.Print_Area' && nm != '_xlnm.Print_Titles') continue;
      final si = int.tryParse(_a(dn, 'localSheetId') ?? '') ?? -1;
      if (si < 0 || si >= wb.sheets.length) continue;
      final sh = wb.sheets[si];
      final ref = dn.innerText.replaceAll('\$', '');
      if (nm == '_xlnm.Print_Area') {
        final m = RegExp(r'!([A-Z]{1,3})(\d+):([A-Z]{1,3})(\d+)$').firstMatch(ref.split(',').first);
        if (m == null) continue;
        (sh.page ??= SheetPage()).area = MergeRange(_colIndex(m[1]!), int.parse(m[2]!) - 1, _colIndex(m[3]!), int.parse(m[4]!) - 1);
      } else {
        for (final m in RegExp(r'!(\d+):(\d+)').allMatches(ref)) {
          (sh.page ??= SheetPage()).repeatRows = (int.parse(m[1]!) - 1, int.parse(m[2]!) - 1);
        }
        for (final m in RegExp(r'!([A-Z]{1,3}):([A-Z]{1,3})(?![A-Z0-9])').allMatches(ref)) {
          (sh.page ??= SheetPage()).repeatCols = (_colIndex(m[1]!), _colIndex(m[2]!));
        }
      }
    }
  }

  static int _colIndex(String name) => name.codeUnits.fold(0, (a, c) => a * 26 + c - 64) - 1;

  void _readBreaks(Sheet sh, XmlElement root) {
    for (final b in _cs(_c(root, 'rowBreaks'), 'brk')) {
      final id = int.tryParse(_a(b, 'id') ?? '');
      if (id != null && id > 0 && id < 1048576 && sh.rowBreaks.length < 2000) sh.rowBreaks.add(id);
    }
    for (final b in _cs(_c(root, 'colBreaks'), 'brk')) {
      final id = int.tryParse(_a(b, 'id') ?? '');
      if (id != null && id > 0 && id < 16384 && sh.colBreaks.length < 2000) sh.colBreaks.add(id);
    }
  }

  void _readMerges(Sheet sh, XmlElement root) {
    for (final m in _cs(_c(root, 'mergeCells'), 'mergeCell')) {
      final parts = (_a(m, 'ref') ?? '').split(':');
      final a = parseCellRef(parts.first);
      final b = parseCellRef(parts.length > 1 ? parts[1] : parts.first);
      if (a == null || b == null || sh.merges.length >= 5000) {
        _merged++;
        continue;
      }
      final c1 = math.min(a.col, b.col), c2 = math.max(a.col, b.col);
      final r1 = math.min(a.row, b.row), r2 = math.max(a.row, b.row);
      if (c1 == c2 && r1 == r2) continue;
      CellStyle st(int c, int r) => sh.at(c, r)?.style ?? CellStyle.none;
      final tl = st(c1, r1);
      // Rahmen der Verbindung aus den vier Randzellen zusammensetzen.
      var border = tl.border & ~(3 << CellStyle.right) & ~(3 << CellStyle.bottom);
      border |= st(c2, r1).side(CellStyle.right) << CellStyle.right;
      border |= st(c1, r2).side(CellStyle.bottom) << CellStyle.bottom;
      final color = tl.borderColor ?? st(c2, r1).borderColor ?? st(c1, r2).borderColor ?? st(c2, r2).borderColor;
      final merged = tl.copyWith(border: border, borderColor: border == 0 ? null : color);
      final k = Sheet.key(c1, r1);
      (sh.cells[k] ?? (sh.cells[k] = SheetCell(''))).style = merged;
      sh.merges.add(MergeRange(c1, r1, c2, r2));
    }
  }

  String? _cached(XmlElement cell) {
    final t = _a(cell, 't');
    final v = _c(cell, 'v')?.innerText;
    final inline = _c(cell, 'is');
    if (t == 'inlineStr' && inline != null) {
      return _text(
        _cs(inline, 't').map((e) => e.innerText).join() +
            _cs(inline, 'r').expand((r) => _cs(r, 't')).map((e) => e.innerText).join(),
      );
    }
    if (v == null) return null;
    switch (t) {
      case 's':
        final i = int.tryParse(v);
        return i != null && i >= 0 && i < _shared.length ? _text(_shared[i]) : null;
      case 'str':
        return _text(v);
      case 'b':
        return v == '1' ? 'WAHR' : 'FALSCH';
      case 'e':
        return '=${_errCode(v)}';
      case 'd':
        final d = DateTime.tryParse(v);
        return d == null ? null : rawNumber(dateToSerial(d));
      default:
        final n = double.tryParse(v);
        return n == null ? null : rawNumber(n);
    }
  }

  static String _errCode(String v) => switch (v) {
    '#VALUE!' => '#WERT!',
    '#REF!' => '#BEZUG!',
    '#NUM!' => '#ZAHL!',
    '#N/A' => '#NV',
    '#SPILL!' => '#ÜBERLAUF!',
    _ => v,
  };

  /// Text, der wie eine Eingabe aussähe (Zahl, Formel, …), wird als Text markiert.
  static String _text(String s) {
    if (s.isEmpty) return s;
    if (s.startsWith('=') || s.startsWith("'") || parseLiteral(s).value is! String) return "'$s";
    return s;
  }

  void _readCell(
    Sheet sh,
    XmlElement cell,
    int col,
    int row,
    Map<String, ({int c, int r, Node node})> masters,
  ) {
    String raw = '';
    final f = _c(cell, 'f');
    if (f != null) {
      final si = _a(f, 'si');
      final text = f.innerText.trim();
      Node? node;
      try {
        if (text.isNotEmpty) {
          node = swapTextFormatSeparators(FormulaParser.parse(_unXlfn(text), english: true));
          if (_a(f, 't') == 'shared' && si != null) masters[si] = (c: col, r: row, node: node);
        } else if (_a(f, 't') == 'shared' && si != null && masters.containsKey(si)) {
          final m = masters[si]!;
          node = shiftFormula(m.node, col - m.c, row - m.r);
        }
      } catch (_) {
        node = null;
      }
      if (node != null && formulaSupported(node, names: _nameSet)) {
        raw = '=${formulaText(node)}';
      } else {
        _fallbacks++;
        raw = _cached(cell) ?? '';
      }
    } else {
      raw = _cached(cell) ?? '';
    }
    if (raw.isNotEmpty) sh.cells[Sheet.key(col, row)] = SheetCell(raw);
    final s = int.tryParse(_a(cell, 's') ?? '');
    if (s != null && s > 0 && s < _xfs.length && !_xfs[s].isDefault) {
      final c = sh.cells[Sheet.key(col, row)] ?? (sh.cells[Sheet.key(col, row)] = SheetCell(''));
      c.style = _xfs[s];
    }
  }
}

// ================================================================= Export

/// Schreibt eine [Workbook] als .xlsx.
abstract class XlsxExport {
  static Uint8List build(Workbook wb) {
    final w = _XlsxWriter(wb);
    final archive = Archive();
    void add(String name, String content) {
      final bytes = _encode(content);
      archive.addFile(ArchiveFile(name, bytes.length, bytes));
    }

    final sheetXml = [for (var i = 0; i < wb.sheets.length; i++) w.sheetXml(i)];
    final sheetRels = [for (var i = 0; i < wb.sheets.length; i++) w.sheetRels(i)];
    add('[Content_Types].xml', w.contentTypes());
    add('_rels/.rels', w.rootRels());
    add('xl/workbook.xml', w.workbookXml());
    add('xl/_rels/workbook.xml.rels', w.workbookRels());
    add('xl/styles.xml', w.stylesXml());
    add('xl/sharedStrings.xml', w.sharedStringsXml());
    for (var i = 0; i < sheetXml.length; i++) {
      add('xl/worksheets/sheet${i + 1}.xml', sheetXml[i]);
      if (wb.sheets[i].notes.isNotEmpty) {
        add('xl/comments${i + 1}.xml', w.commentsXml(i));
        add('xl/drawings/vmlDrawing${i + 1}.vml', w.notesVml(i));
      }
      final rels = sheetRels[i];
      if (rels != null) add('xl/worksheets/_rels/sheet${i + 1}.xml.rels', rels);
      final images = wb.sheets[i].images;
      final charts = wb.sheets[i].charts;
      if (images.isEmpty && charts.isEmpty) continue;
      for (var n = 0; n < charts.length; n++) {
        add('xl/charts/${w.chartName(i, n)}', w.chartXml(i, n));
      }
      add('xl/drawings/drawing${i + 1}.xml', w.drawingXml(i));
      add('xl/drawings/_rels/drawing${i + 1}.xml.rels', w.drawingRels(i));
      for (var n = 0; n < images.length; n++) {
        final bytes = images[n].bytes;
        archive.addFile(ArchiveFile('xl/media/${w.mediaName(i, n)}', bytes.length, bytes));
      }
    }
    final pivots = exportPivots(wb);
    for (var k = 0; k < pivots.length; k++) {
      final p = pivots[k].$2;
      add('xl/pivotTables/pivotTable${k + 1}.xml', pivotTableXml(wb, p, k + 1));
      add('xl/pivotTables/_rels/pivotTable${k + 1}.xml.rels', pivotTableRels(k + 1));
      add('xl/pivotCache/pivotCacheDefinition${k + 1}.xml', pivotCacheXml(wb, p));
    }
    return Uint8List.fromList(ZipEncoder().encode(archive));
  }

  static List<int> _encode(String s) => utf8.encode(s);
}

const _xmlHead = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n';
const _nsMain = 'http://schemas.openxmlformats.org/spreadsheetml/2006/main';
const _nsRel = 'http://schemas.openxmlformats.org/officeDocument/2006/relationships';

class _XlsxWriter {
  _XlsxWriter(this.wb);

  final Workbook wb;
  final _strings = <String, int>{};
  final _stringList = <String>[];
  final _fontKeys = <String, int>{};
  final _fontXml = <String>['<font><sz val="11"/><name val="Calibri"/></font>'];
  final _fillKeys = <int, int>{};
  final _fillXml = <String>[
    '<fill><patternFill patternType="none"/></fill>',
    '<fill><patternFill patternType="gray125"/></fill>',
  ];
  final _fmtIds = <NumFmt, int>{};
  final _fmtXml = <String>[];
  final _borderXml = <String>['<border><left/><right/><top/><bottom/><diagonal/></border>'];
  final _borderIds = <String, int>{};
  final _xfKeys = <String, int>{'0|0|0|0|0': 0};
  final _dxfXml = <String>[];
  final _dxfIds = <CondFmt, int>{};
  final _xfXml = <String>['<xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/>'];

  int _sst(String s) {
    final i = _strings[s];
    if (i != null) return i;
    _stringList.add(s);
    return _strings[s] = _stringList.length - 1;
  }

  String _argb(int v) => v.toRadixString(16).padLeft(8, '0').toUpperCase();

  int _font(CellStyle s) {
    if (!s.bold &&
        !s.italic &&
        s.color == null &&
        s.underline == 0 &&
        !s.strike &&
        s.size == null &&
        s.font == null) {
      return 0;
    }
    final key = '${s.bold}|${s.italic}|${s.color}|${s.underline}|${s.strike}|${s.size}|${s.font}';
    return _fontKeys.putIfAbsent(key, () {
      final sz = s.size ?? CellStyle.defaultSize;
      _fontXml.add(
        '<font>${s.bold ? '<b/>' : ''}${s.italic ? '<i/>' : ''}${s.strike ? '<strike/>' : ''}'
        '${s.underline == 1 ? '<u/>' : (s.underline == 2 ? '<u val="double"/>' : '')}'
        '<sz val="${sz == sz.roundToDouble() ? sz.toInt() : sz}"/>'
        '${s.color != null ? '<color rgb="${_argb(s.color!)}"/>' : ''}'
        '<name val="${_fontNames[s.font] ?? 'Calibri'}"/></font>',
      );
      return _fontXml.length - 1;
    });
  }

  int _fill(CellStyle s) {
    if (s.fill == null) return 0;
    return _fillKeys.putIfAbsent(s.fill!, () {
      _fillXml.add(
        '<fill><patternFill patternType="solid"><fgColor rgb="${_argb(s.fill!)}"/>'
        '<bgColor indexed="64"/></patternFill></fill>',
      );
      return _fillXml.length - 1;
    });
  }

  static String _numCode(NumFmt f) {
    String digits() {
      final base = f.thousands ? '#,##0' : '0';
      return f.decimals > 0 ? '$base.${'0' * f.decimals}' : base;
    }

    switch (f.kind) {
      case FmtKind.general:
        return 'General';
      case FmtKind.number:
        return digits();
      case FmtKind.percent:
        return f.decimals > 0 ? '0.${'0' * f.decimals}%' : '0%';
      case FmtKind.currency:
        return '${digits()} "${currencyOf(f.currency).symbol}"';
      case FmtKind.date:
        return r'dd\.mm\.yyyy';
    }
  }

  int _numFmt(NumFmt? f) {
    if (f == null || f.kind == FmtKind.general) return 0;
    if (f.kind == FmtKind.number) {
      if (f.decimals == 0 && !f.thousands) return 1;
      if (f.decimals == 2 && !f.thousands) return 2;
      if (f.decimals == 0 && f.thousands) return 3;
      if (f.decimals == 2 && f.thousands) return 4;
    }
    if (f.kind == FmtKind.percent) {
      if (f.decimals == 0) return 9;
      if (f.decimals == 2) return 10;
    }
    return _fmtIds.putIfAbsent(f, () {
      final id = 164 + _fmtXml.length;
      _fmtXml.add('<numFmt numFmtId="$id" formatCode="${_esc(_numCode(f))}"/>');
      return id;
    });
  }

  int _dxf(CondFmt f) => _dxfIds.putIfAbsent(f, () {
    final font = StringBuffer();
    if (f.bold) font.write('<b/>');
    if (f.italic) font.write('<i/>');
    if (f.strike) font.write('<strike/>');
    if (f.underline) font.write('<u/>');
    if (f.color != null) font.write('<color rgb="${_argb(f.color!)}"/>');
    _dxfXml.add(
      '<dxf>${font.isEmpty ? '' : '<font>$font</font>'}'
      '${f.fill == null ? '' : '<fill><patternFill patternType="solid"><fgColor rgb="${_argb(f.fill!)}"/><bgColor rgb="${_argb(f.fill!)}"/></patternFill></fill>'}</dxf>',
    );
    return _dxfXml.length - 1;
  });

  String _validXml(Sheet sh) {
    const ops = {
      'notBetween': 'notBetween',
      'eq': 'equal',
      'ne': 'notEqual',
      'gt': 'greaterThan',
      'lt': 'lessThan',
      'ge': 'greaterThanOrEqual',
      'le': 'lessThanOrEqual',
    };
    String? bnd(DataValidation v, String t) {
      if (t.trim().startsWith('=')) {
        try {
          return formulaText(FormulaParser.parse(t.trim().substring(1)), english: true);
        } catch (_) {
          return null;
        }
      }
      if (v.kind == 'date') {
        final x = parseLiteral(t).value;
        return x is num ? x.toInt().toString() : null;
      }
      final x = parseNumber(t);
      if (x == null) return null;
      return x == x.roundToDouble() ? x.toInt().toString() : x.toString();
    }

    final items = <String>[];
    for (final v in sh.validations) {
      String type;
      String? f1, f2;
      if (v.isList) {
        type = 'list';
        if (v.a.startsWith('=')) {
          try {
            f1 = formulaText(FormulaParser.parse(v.a.substring(1)), english: true);
          } catch (_) {
            continue;
          }
        } else {
          final lit = v.a.split(';').map((e) => e.trim().replaceAll('"', '""')).where((e) => e.isNotEmpty).join(',');
          if (lit.isEmpty || lit.length > 250) continue;
          f1 = '"$lit"';
        }
      } else {
        type = switch (v.kind) {
          'whole' => 'whole',
          'decimal' => 'decimal',
          'date' => 'date',
          _ => 'textLength',
        };
        f1 = bnd(v, v.a);
        if (f1 == null) continue;
        if (v.op == 'between' || v.op == 'notBetween') {
          f2 = bnd(v, v.b);
          if (f2 == null) continue;
        }
      }
      final sq = v.c1 == v.c2 && v.r1 == v.r2
          ? cellName(v.c1, v.r1)
          : '${cellName(v.c1, v.r1)}:${cellName(v.c2, v.r2)}';
      final opAttr = !v.isList && ops.containsKey(v.op) ? ' operator="${ops[v.op]}"' : '';
      final msg = v.message.isEmpty ? '' : ' error="${_esc(v.message.length > 250 ? v.message.substring(0, 250) : v.message)}"';
      items.add(
        '<dataValidation type="$type"$opAttr${v.stop ? '' : ' errorStyle="warning"'}'
        '${v.allowBlank ? ' allowBlank="1"' : ''} showErrorMessage="1"$msg sqref="$sq">'
        '<formula1>${_esc(f1)}</formula1>${f2 == null ? '' : '<formula2>${_esc(f2)}</formula2>'}</dataValidation>',
      );
    }
    if (items.isEmpty) return '';
    return '<dataValidations count="${items.length}">${items.join()}</dataValidations>';
  }

  String _condXml(Sheet sh) {
    final b = StringBuffer();
    var prio = 1;
    String q(String t) => t.replaceAll('"', '""');
    for (final r in sh.condRules) {
      final tl = cellName(r.c1, r.r1);
      final sq = r.c1 == r.c2 && r.r1 == r.r2 ? tl : '$tl:${cellName(r.c2, r.r2)}';
      final dx = r.type == 'scale' ? '' : ' dxfId="${_dxf(r.fmt)}"';
      final stop = r.stop ? ' stopIfTrue="1"' : '';
      String f(String german) {
        final n = r.node(german);
        return _esc(n == null ? '0' : formulaText(n, english: true));
      }

      String? rule;
      switch (r.type) {
        case 'cell':
          const ops = {
            'gt': 'greaterThan',
            'ge': 'greaterThanOrEqual',
            'lt': 'lessThan',
            'le': 'lessThanOrEqual',
            'eq': 'equal',
            'ne': 'notEqual',
            'between': 'between',
            'nbetween': 'notBetween',
          };
          rule = '<cfRule type="cellIs"$dx priority="$prio"$stop operator="${ops[r.op] ?? 'equal'}">'
              '${r.args.map((a) => '<formula>${f(a)}</formula>').join()}</cfRule>';
        case 'text':
          final t = r.args.firstOrNull ?? '';
          final (type, form) = switch (r.op) {
            'notContains' => ('notContainsText', 'ISERROR(SEARCH("${q(t)}",$tl))'),
            'begins' => ('beginsWith', 'LEFT($tl,LEN("${q(t)}"))="${q(t)}"'),
            'ends' => ('endsWith', 'RIGHT($tl,LEN("${q(t)}"))="${q(t)}"'),
            _ => ('containsText', 'NOT(ISERROR(SEARCH("${q(t)}",$tl)))'),
          };
          final op = type == 'containsText' ? 'containsText' : (type == 'notContainsText' ? 'notContains' : type);
          rule = '<cfRule type="$type"$dx priority="$prio"$stop operator="$op" text="${_esc(t)}"><formula>${_esc(form)}</formula></cfRule>';
        case 'expr':
          rule = '<cfRule type="expression"$dx priority="$prio"$stop><formula>${f(r.args.firstOrNull ?? '0')}</formula></cfRule>';
        case 'scale':
          rule = '<cfRule type="colorScale" priority="$prio"$stop><colorScale>'
              '${[for (var i = 0; i < r.kinds.length; i++) '<cfvo type="${r.kinds[i]}"${r.kinds[i] == 'min' || r.kinds[i] == 'max' ? '' : ' val="${_esc(r.vals[i])}"'}/>'].join()}'
              '${[for (final c in r.colors) '<color rgb="${_argb(c)}"/>'].join()}</colorScale></cfRule>';
        case 'bar':
          rule = '<cfRule type="dataBar" priority="$prio"$stop><dataBar>'
              '${[for (var i = 0; i < r.kinds.length; i++) '<cfvo type="${r.kinds[i]}"${r.kinds[i] == 'min' || r.kinds[i] == 'max' ? ' val="0"' : ' val="${_esc(r.vals[i])}"'}/>'].join()}'
              '<color rgb="${_argb(r.colors.first)}"/></dataBar></cfRule>';
        case 'top':
          rule = '<cfRule type="top10"$dx priority="$prio"$stop rank="${r.rank}"${r.percent ? ' percent="1"' : ''}${r.op == 'bottom' ? ' bottom="1"' : ''}/>';
        case 'avg':
          final above = r.op == 'above' || r.op == 'aboveEq';
          final eq = r.op == 'aboveEq' || r.op == 'belowEq';
          rule = '<cfRule type="aboveAverage"$dx priority="$prio"$stop${above ? '' : ' aboveAverage="0"'}${eq ? ' equalAverage="1"' : ''}/>';
        case 'dup':
          rule = '<cfRule type="${r.op == 'unique' ? 'uniqueValues' : 'duplicateValues'}"$dx priority="$prio"$stop/>';
        case 'blank':
          rule = r.op == 'notblank'
              ? '<cfRule type="notContainsBlanks"$dx priority="$prio"$stop><formula>LEN(TRIM($tl))&gt;0</formula></cfRule>'
              : '<cfRule type="containsBlanks"$dx priority="$prio"$stop><formula>LEN(TRIM($tl))=0</formula></cfRule>';
      }
      if (rule == null) continue;
      b.write('<conditionalFormatting sqref="$sq">$rule</conditionalFormatting>');
      prio++;
    }
    return b.toString();
  }

  int _border(CellStyle s) {
    if (s.border == 0) return 0;
    final col = s.borderColor ?? 0xFF000000;
    final key = '${s.border}|$col';
    return _borderIds.putIfAbsent(key, () {
      String side(String tag, int shift) {
        final w = s.side(shift);
        if (w == 0) return '<$tag/>';
        final name = w == 1 ? 'thin' : (w == 2 ? 'medium' : 'thick');
        return '<$tag style="$name"><color rgb="${_argb(col)}"/></$tag>';
      }

      _borderXml.add(
        '<border>${side('left', CellStyle.left)}${side('right', CellStyle.right)}'
        '${side('top', CellStyle.top)}${side('bottom', CellStyle.bottom)}<diagonal/></border>',
      );
      return _borderXml.length - 1;
    });
  }

  int xf(CellStyle s) {
    if (s.isDefault) return 0;
    final font = _font(s);
    final fill = _fill(s);
    final nf = _numFmt(s.fmt);
    final border = _border(s);
    final key = '$font|$fill|$nf|${s.align}|${s.wrap}|$border|${s.unlocked}';
    final hit = _xfKeys[key];
    if (hit != null) return hit;
    final align = switch (s.align) {
      1 => 'left',
      2 => 'center',
      3 => 'right',
      _ => null,
    };
    _xfXml.add(
      '<xf numFmtId="$nf" fontId="$font" fillId="$fill" borderId="$border" xfId="0"'
      '${nf != 0 ? ' applyNumberFormat="1"' : ''}${font != 0 ? ' applyFont="1"' : ''}'
      '${fill != 0 ? ' applyFill="1"' : ''}${border != 0 ? ' applyBorder="1"' : ''}${align != null || s.wrap ? ' applyAlignment="1"' : ''}${s.unlocked ? ' applyProtection="1"' : ''}'
      '${align != null || s.wrap || s.unlocked ? '>${align != null || s.wrap ? '<alignment${align != null ? ' horizontal="$align"' : ''}${s.wrap ? ' wrapText="1"' : ''}/>' : ''}${s.unlocked ? '<protection locked="0"/>' : ''}</xf>' : '/>'}',
    );
    return _xfKeys[key] = _xfXml.length - 1;
  }

  String contentTypes() =>
      '$_xmlHead<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
      '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
      '<Default Extension="xml" ContentType="application/xml"/>'
      '${[for (final e in {for (final s in wb.sheets) for (final i in s.images) i.ext}) '<Default Extension="$e" ContentType="${_imageType(e)}"/>'].join()}'
      '${[for (var i = 0; i < wb.sheets.length; i++) for (var n = 0; n < wb.sheets[i].charts.length; n++) '<Override PartName="/xl/charts/${chartName(i, n)}" ContentType="application/vnd.openxmlformats-officedocument.drawingml.chart+xml"/>'].join()}'
      '${[for (var i = 0; i < wb.sheets.length; i++) if (_hasDrawing(i)) '<Override PartName="/xl/drawings/drawing${i + 1}.xml" ContentType="application/vnd.openxmlformats-officedocument.drawing+xml"/>'].join()}'
      '${wb.sheets.any((s) => s.notes.isNotEmpty) ? '<Default Extension="vml" ContentType="application/vnd.openxmlformats-officedocument.vmlDrawing"/>' : ''}'
      '${[for (var i = 0; i < wb.sheets.length; i++) if (wb.sheets[i].notes.isNotEmpty) '<Override PartName="/xl/comments${i + 1}.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.comments+xml"/>'].join()}'
      '${[for (var k = 1; k <= exportPivots(wb).length; k++) '<Override PartName="/xl/pivotTables/pivotTable$k.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.pivotTable+xml"/><Override PartName="/xl/pivotCache/pivotCacheDefinition$k.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.pivotCacheDefinition+xml"/>'].join()}'
      '<Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>'
      '${[for (var i = 0; i < wb.sheets.length; i++) '<Override PartName="/xl/worksheets/sheet${i + 1}.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>'].join()}'
      '<Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>'
      '<Override PartName="/xl/sharedStrings.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sharedStrings+xml"/>'
      '</Types>';

  String commentsXml(int si) {
    final entries = wb.sheets[si].notes.entries.toList()..sort((a, b) => a.key.compareTo(b.key));
    final authors = <String>[for (final a in {for (final e in entries) e.value.author}) a];
    return '$_xmlHead<comments xmlns="$_nsMain"><authors>${[for (final a in authors) '<author>${_esc(a)}</author>'].join()}</authors><commentList>'
        '${[for (final e in entries) '<comment ref="${cellName(Sheet.colOf(e.key), Sheet.rowOf(e.key))}" authorId="${authors.indexOf(e.value.author)}"><text><r><t xml:space="preserve">${_esc(e.value.text)}</t></r></text></comment>'].join()}'
        '</commentList></comments>';
  }

  /// Excel zeigt Kommentare nur, wenn es zu jedem eine (verborgene) Zeichnung gibt.
  String notesVml(int si) {
    final keys = wb.sheets[si].notes.keys.toList()..sort();
    final b = StringBuffer(
      '<xml xmlns:v="urn:schemas-microsoft-com:vml" xmlns:o="urn:schemas-microsoft-com:office:office" xmlns:x="urn:schemas-microsoft-com:office:excel">'
      '<o:shapelayout v:ext="edit"><o:idmap v:ext="edit" data="1"/></o:shapelayout>'
      '<v:shapetype id="_x0000_t202" coordsize="21600,21600" o:spt="202" path="m,l,21600r21600,l21600,xe"><v:stroke joinstyle="miter"/><v:path gradientshapeok="t" o:connecttype="rect"/></v:shapetype>',
    );
    var id = 1024 + si * 1000;
    for (final k in keys) {
      b.write(
        '<v:shape id="_x0000_s${++id}" type="#_x0000_t202" style="position:absolute;width:160pt;height:60pt;z-index:1;visibility:hidden" fillcolor="#ffffe1" o:insetmode="auto">'
        '<v:shadow on="t" color="black" obscured="t"/><v:textbox/>'
        '<x:ClientData ObjectType="Note"><x:MoveWithCells/><x:SizeWithCells/><x:AutoFill>False</x:AutoFill><x:Row>${Sheet.rowOf(k)}</x:Row><x:Column>${Sheet.colOf(k)}</x:Column></x:ClientData></v:shape>',
      );
    }
    b.write('</xml>');
    return b.toString();
  }

  String rootRels() =>
      '$_xmlHead<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
      '<Relationship Id="rId1" Type="$_nsRel/officeDocument" Target="xl/workbook.xml"/>'
      '</Relationships>';

  String _printNames() {
    final b = StringBuffer();
    for (var i = 0; i < wb.sheets.length; i++) {
      final p = wb.sheets[i].page;
      if (p == null) continue;
      final q = "'${wb.sheets[i].name.replaceAll("'", "''")}'";
      String col(int c) => colNameOf(c);
      final a = p.area;
      if (a != null) {
        b.write('<definedName name="_xlnm.Print_Area" localSheetId="$i">${_esc('$q!\$${col(a.c1)}\$${a.r1 + 1}:\$${col(a.c2)}\$${a.r2 + 1}')}</definedName>');
      }
      final titles = [
        if (p.repeatCols case final c?) '$q!\$${col(c.$1)}:\$${col(c.$2)}',
        if (p.repeatRows case final r?) '$q!\$${r.$1 + 1}:\$${r.$2 + 1}',
      ];
      if (titles.isNotEmpty) b.write('<definedName name="_xlnm.Print_Titles" localSheetId="$i">${_esc(titles.join(','))}</definedName>');
    }
    return b.toString();
  }

  String _pageXml(Sheet sh) {
    final p = sh.page;
    if (p == null) return '';
    String inch(double v) => (v / 72).toStringAsFixed(4);
    final opts = [
      if (p.centerH) 'horizontalCentered="1"',
      if (p.centerV) 'verticalCentered="1"',
      if (p.headings) 'headings="1"',
      if (p.gridlines) 'gridLines="1"',
    ];
    final hf = [
      if (p.header.isNotEmpty) '<oddHeader>${_esc(SheetPage.toExcelText(p.header))}</oddHeader>',
      if (p.footer.isNotEmpty) '<oddFooter>${_esc(SheetPage.toExcelText(p.footer))}</oddFooter>',
    ];
    return '${opts.isEmpty ? '' : '<printOptions ${opts.join(' ')}/>'}'
        '<pageMargins left="${inch(p.left)}" right="${inch(p.right)}" top="${inch(p.top)}" bottom="${inch(p.bottom)}" header="${inch(p.headerDist)}" footer="${inch(p.footerDist)}"/>'
        '<pageSetup paperSize="${SheetPage.excelPaper[p.paper] ?? 9}" scale="${p.scale}"${p.fit ? ' fitToWidth="${p.fitW}" fitToHeight="${p.fitH}"' : ''} orientation="${p.landscape ? 'landscape' : 'portrait'}"/>'
        '${hf.isEmpty ? '' : '<headerFooter>${hf.join()}</headerFooter>'}';
  }

  String workbookXml() =>
      '$_xmlHead<workbook xmlns="$_nsMain" xmlns:r="$_nsRel"><sheets>'
      '${[for (var i = 0; i < wb.sheets.length; i++) '<sheet name="${_esc(wb.sheets[i].name)}" sheetId="${i + 1}" r:id="rId${i + 1}"/>'].join()}'
      '</sheets>${_definedNames()}${_pivotCaches()}</workbook>';

  String _pivotCaches() {
    final n = exportPivots(wb).length;
    if (n == 0) return '';
    return '<pivotCaches>${[for (var k = 1; k <= n; k++) '<pivotCache cacheId="$k" r:id="rIdPc$k"/>'].join()}</pivotCaches>';
  }

  String _definedNames() {
    final all = [for (final e in wb.names.entries) '<definedName name="${_esc(e.key)}">${_esc(_nameRefEn(e.value))}</definedName>'].join() + _printNames();
    return all.isEmpty ? '' : '<definedNames>$all</definedNames>';
  }

  static String _nameRefEn(String ref) {
    try {
      return formulaText(FormulaParser.parse(ref), english: true);
    } catch (_) {
      return ref;
    }
  }

  String workbookRels() =>
      '$_xmlHead<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
      '${[for (var i = 0; i < wb.sheets.length; i++) '<Relationship Id="rId${i + 1}" Type="$_nsRel/worksheet" Target="worksheets/sheet${i + 1}.xml"/>'].join()}'
      '<Relationship Id="rId${wb.sheets.length + 1}" Type="$_nsRel/styles" Target="styles.xml"/>'
      '<Relationship Id="rId${wb.sheets.length + 2}" Type="$_nsRel/sharedStrings" Target="sharedStrings.xml"/>'
      '${[for (var k = 1; k <= exportPivots(wb).length; k++) '<Relationship Id="rIdPc$k" Type="$_nsRel/pivotCacheDefinition" Target="pivotCache/pivotCacheDefinition$k.xml"/>'].join()}'
      '</Relationships>';

  String stylesXml() =>
      '$_xmlHead<styleSheet xmlns="$_nsMain">'
      '${_fmtXml.isEmpty ? '' : '<numFmts count="${_fmtXml.length}">${_fmtXml.join()}</numFmts>'}'
      '<fonts count="${_fontXml.length}">${_fontXml.join()}</fonts>'
      '<fills count="${_fillXml.length}">${_fillXml.join()}</fills>'
      '<borders count="${_borderXml.length}">${_borderXml.join()}</borders>'
      '<cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs>'
      '<cellXfs count="${_xfXml.length}">${_xfXml.join()}</cellXfs>'
      '<cellStyles count="1"><cellStyle name="Normal" xfId="0" builtinId="0"/></cellStyles>'
      '${_dxfXml.isEmpty ? '' : '<dxfs count="${_dxfXml.length}">${_dxfXml.join()}</dxfs>'}'
      '</styleSheet>';

  String sharedStringsXml() =>
      '$_xmlHead<sst xmlns="$_nsMain" count="${_stringList.length}" uniqueCount="${_stringList.length}">'
      '${[for (final s in _stringList) '<si><t xml:space="preserve">${_esc(s)}</t></si>'].join()}'
      '</sst>';

  static String _num(double v) =>
      v == v.roundToDouble() && v.abs() < 1e15 ? v.toInt().toString() : v.toString();

  static String _errOut(SheetError e) => switch (e.code) {
    '#WERT!' => '#VALUE!',
    '#BEZUG!' => '#REF!',
    '#ZAHL!' => '#NUM!',
    '#NV' => '#N/A',
    '#ÜBERLAUF!' => '#SPILL!',
    '#DIV/0!' => '#DIV/0!',
    '#NAME?' => '#NAME?',
    _ => '#VALUE!',
  };

  /// Externe Links eines Blatts in Reihenfolge: `rIdN` mit N = Position.
  List<MapEntry<int, String>> _externalLinks(Sheet sh) => [for (final e in (sh.links.entries.toList()..sort((a, b) => a.key.compareTo(b.key)))) if (!SheetLink.isInternal(e.value)) e];

  static String _imageType(String ext) => switch (ext) {
    'png' => 'image/png',
    'jpg' || 'jpeg' => 'image/jpeg',
    'gif' => 'image/gif',
    'bmp' => 'image/bmp',
    'webp' => 'image/webp',
    'emf' => 'image/x-emf',
    'wmf' => 'image/x-wmf',
    'tif' || 'tiff' => 'image/tiff',
    'svg' => 'image/svg+xml',
    _ => 'application/octet-stream',
  };

  String mediaName(int si, int n) => 'image${si + 1}_${n + 1}.${wb.sheets[si].images[n].ext}';

  bool _hasDrawing(int i) => wb.sheets[i].images.isNotEmpty || wb.sheets[i].charts.isNotEmpty;

  String chartName(int si, int n) => 'chart${si + 1}_${n + 1}.xml';

  /// Bilder und Diagramme, verankert an ihrer linken oberen Zelle.
  String drawingXml(int si) {
    final sh = wb.sheets[si];
    int emu(double v) => (v / 1.5 * 9525).round();
    (int, double) cellAt(double pos, Map<int, double> sizes, double fallback) {
      var i = 0;
      var start = 0.0;
      while (i < 100000 && start + (sizes[i] ?? fallback) <= pos) {
        start += sizes[i] ?? fallback;
        i++;
      }
      return (i, pos - start);
    }

    String mark(String tag, double x, double y) {
      final (col, colOff) = cellAt(x < 0 ? 0 : x, sh.colWidths, 96);
      final (row, rowOff) = cellAt(y < 0 ? 0 : y, sh.rowHeights, 30);
      return '<xdr:$tag><xdr:col>$col</xdr:col><xdr:colOff>${emu(colOff)}</xdr:colOff><xdr:row>$row</xdr:row><xdr:rowOff>${emu(rowOff)}</xdr:rowOff></xdr:$tag>';
    }

    final b = StringBuffer(
      '$_xmlHead<xdr:wsDr xmlns:xdr="http://schemas.openxmlformats.org/drawingml/2006/spreadsheetDrawing" '
      'xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" xmlns:r="$_nsRel">',
    );
    var id = 2;
    for (var n = 0; n < sh.images.length; n++) {
      final i = sh.images[n];
      final bw = i.sideways ? i.h : i.w, bh = i.sideways ? i.w : i.h;
      final left = i.x + (i.w - bw) / 2, top = i.y + (i.h - bh) / 2;
      final turn = '${i.rot % 360 == 0 ? '' : ' rot="${(i.rot % 360 * 60000).round()}"'}${i.flipH ? ' flipH="1"' : ''}${i.flipV ? ' flipV="1"' : ''}';
      String part(double v) => '${(v * 100000).round()}';
      final crop = i.cropped ? '<a:srcRect l="${part(i.cropL)}" t="${part(i.cropT)}" r="${part(i.cropR)}" b="${part(i.cropB)}"/>' : '';
      b.write(
        '<xdr:oneCellAnchor>${mark('from', left, top)}'
        '<xdr:ext cx="${emu(bw)}" cy="${emu(bh)}"/><xdr:pic><xdr:nvPicPr><xdr:cNvPr id="${id++}" name="Bild ${n + 1}"/><xdr:cNvPicPr/></xdr:nvPicPr>'
        '<xdr:blipFill><a:blip r:embed="rId${n + 1}"/>$crop<a:stretch><a:fillRect/></a:stretch></xdr:blipFill>'
        '<xdr:spPr><a:xfrm$turn><a:off x="${emu(i.x < 0 ? 0 : i.x)}" y="${emu(i.y < 0 ? 0 : i.y)}"/><a:ext cx="${emu(i.w)}" cy="${emu(i.h)}"/></a:xfrm><a:prstGeom prst="rect"><a:avLst/></a:prstGeom></xdr:spPr></xdr:pic><xdr:clientData/></xdr:oneCellAnchor>',
      );
    }
    for (var n = 0; n < sh.charts.length; n++) {
      final c = sh.charts[n];
      b.write(
        '<xdr:twoCellAnchor>${mark('from', c.x, c.y)}${mark('to', c.x + c.w, c.y + c.h)}'
        '<xdr:graphicFrame macro=""><xdr:nvGraphicFramePr><xdr:cNvPr id="${id++}" name="Diagramm ${n + 1}"/><xdr:cNvGraphicFramePr/></xdr:nvGraphicFramePr>'
        '<xdr:xfrm><a:off x="0" y="0"/><a:ext cx="0" cy="0"/></xdr:xfrm><a:graphic><a:graphicData uri="http://schemas.openxmlformats.org/drawingml/2006/chart">'
        '<c:chart xmlns:c="http://schemas.openxmlformats.org/drawingml/2006/chart" r:id="rIdC${n + 1}"/></a:graphicData></a:graphic></xdr:graphicFrame><xdr:clientData/></xdr:twoCellAnchor>',
      );
    }
    b.write('</xdr:wsDr>');
    return b.toString();
  }

  String drawingRels(int si) =>
      '$_xmlHead<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
      '${[for (var n = 0; n < wb.sheets[si].images.length; n++) '<Relationship Id="rId${n + 1}" Type="$_nsRel/image" Target="../media/${mediaName(si, n)}"/>'].join()}'
      '${[for (var n = 0; n < wb.sheets[si].charts.length; n++) '<Relationship Id="rIdC${n + 1}" Type="$_nsRel/chart" Target="../charts/${chartName(si, n)}"/>'].join()}'
      '</Relationships>';

  /// Säulen, Balken, Linie oder Kreis mit Bezügen auf die Zellen und den aktuellen Werten.
  String chartXml(int si, int n) {
    final ch = wb.sheets[si].charts[n];
    final data = buildChartData(wb, si, ch);
    final di = ch.dataSheet(wb, si);
    final sheet = "'${wb.sheets[di < 0 ? si : di].name.replaceAll("'", "''")}'";
    String col(int c) {
      var s = '';
      for (var i = c + 1; i > 0; i = (i - 1) ~/ 26) {
        s = String.fromCharCode(65 + (i - 1) % 26) + s;
      }
      return s;
    }

    String ref(int c1, int r1, int c2, int r2) => _esc("$sheet!\$${col(c1)}\$${r1 + 1}${c1 == c2 && r1 == r2 ? '' : ':\$${col(c2)}\$${r2 + 1}'}");
    String texts(List<String> l) => '<c:ptCount val="${l.length}"/>${[for (var i = 0; i < l.length; i++) '<c:pt idx="$i"><c:v>${_esc(l[i])}</c:v></c:pt>'].join()}';

    final top = ch.top, left = ch.left;
    final series = StringBuffer();
    for (var k = 0; k < data.series.length; k++) {
      final values = data.series[k];
      final line = ch.byRows ? top + k : left + k;
      series.write('<c:ser><c:idx val="$k"/><c:order val="$k"/>');
      if (ch.byRows ? ch.labels : ch.header) {
        final f = ch.byRows ? ref(ch.c1, line, ch.c1, line) : ref(line, ch.r1, line, ch.r1);
        series.write('<c:tx><c:strRef><c:f>$f</c:f><c:strCache>${texts([data.names[k]])}</c:strCache></c:strRef></c:tx>');
      }
      if (ch.byRows ? ch.header : ch.labels) {
        final f = ch.byRows
            ? ref(left, ch.lc ?? ch.r1, ch.c2, ch.lc ?? ch.r1)
            : ref(ch.lc ?? ch.c1, top, ch.lc ?? ch.c1, ch.r2);
        series.write('<c:cat><c:strRef><c:f>$f</c:f><c:strCache>${texts(data.cats)}</c:strCache></c:strRef></c:cat>');
      }
      // Eigene Farbe nur, wenn angegeben (steht im Schema vor den Werten und Rubriken).
      final own = k < ch.colors.length ? '<c:spPr><a:solidFill><a:srgbClr val="${(ch.colors[k] & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}"/></a:solidFill></c:spPr>' : '';
      if (own.isNotEmpty) {
        final text = series.toString();
        final at = text.lastIndexOf('<c:cat>');
        final from = text.lastIndexOf('<c:ser>');
        series
          ..clear()
          ..write(at > from ? '${text.substring(0, at)}$own${text.substring(at)}' : '$text$own');
      }
      final f = ch.byRows ? ref(left, line, ch.c2, line) : ref(line, top, line, ch.r2);
      series.write(
        '<c:val><c:numRef><c:f>$f</c:f><c:numCache><c:formatCode>General</c:formatCode><c:ptCount val="${values.length}"/>'
        '${[for (var i = 0; i < values.length; i++) if (values[i] != null) '<c:pt idx="$i"><c:v>${values[i]}</c:v></c:pt>'].join()}'
        '</c:numCache></c:numRef></c:val></c:ser>',
      );
    }
    const axes = '<c:axId val="1"/><c:axId val="2"/>';
    final plot = switch (ch.type) {
      'pie' when ch.hole =>
        '<c:doughnutChart><c:varyColors val="1"/>$series<c:firstSliceAng val="0"/><c:holeSize val="52"/></c:doughnutChart>',
      'pie' => '<c:pieChart><c:varyColors val="1"/>$series<c:firstSliceAng val="0"/></c:pieChart>',
      'scatter' => '<c:scatterChart><c:scatterStyle val="lineMarker"/><c:varyColors val="0"/>${series.toString().replaceAll('<c:cat>', '<c:xVal>').replaceAll('</c:cat>', '</c:xVal>').replaceAll('<c:val>', '<c:yVal>').replaceAll('</c:val>', '</c:yVal>').replaceAll('<c:order val', '<c:order val')}$axes</c:scatterChart>',
      'radar' => '<c:radarChart><c:radarStyle val="marker"/><c:varyColors val="0"/>$series$axes</c:radarChart>',
      'line' => '<c:lineChart><c:grouping val="standard"/><c:varyColors val="0"/>$series<c:marker val="1"/>$axes</c:lineChart>',
      _ => '<c:barChart><c:barDir val="${ch.type == 'bar' ? 'bar' : 'col'}"/><c:grouping val="clustered"/><c:varyColors val="0"/>$series$axes</c:barChart>',
    };
    String axis(String tag, int own, int other, String pos, String extra) =>
        '<c:$tag><c:axId val="$own"/><c:scaling><c:orientation val="minMax"/></c:scaling><c:delete val="0"/><c:axPos val="$pos"/>$extra<c:crossAx val="$other"/></c:$tag>';
    String axisTitle(String t) => t.isEmpty
        ? ''
        : '<c:title><c:tx><c:rich><a:bodyPr/><a:p><a:r><a:t>${_esc(t)}</a:t></a:r></a:p></c:rich></c:tx><c:overlay val="0"/></c:title>';
    final title = ch.title.isEmpty
        ? '<c:autoTitleDeleted val="1"/>'
        : '<c:title><c:tx><c:rich><a:bodyPr/><a:p><a:r><a:t>${_esc(ch.title)}</a:t></a:r></a:p></c:rich></c:tx><c:overlay val="0"/></c:title><c:autoTitleDeleted val="0"/>';
    return '$_xmlHead<c:chartSpace xmlns:c="http://schemas.openxmlformats.org/drawingml/2006/chart" xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" xmlns:r="$_nsRel">'
        '<c:chart>$title<c:plotArea><c:layout/>$plot'
        '${ch.type == 'pie' ? '' : '${axis(ch.type == 'scatter' ? 'valAx' : 'catAx', 1, 2, ch.type == 'bar' ? 'l' : 'b', axisTitle(ch.xTitle))}${axis('valAx', 2, 1, ch.type == 'bar' ? 'b' : 'l', '<c:majorGridlines/>${axisTitle(ch.yTitle)}')}'}'
        '</c:plotArea>${ch.legend ? '<c:legend><c:legendPos val="r"/><c:overlay val="0"/></c:legend>' : ''}<c:plotVisOnly val="1"/></c:chart>'
        '${ch.type == 'waterfall' ? '<c:extLst><c:ext uri="{7F6B2C1A-4D7E-4C55-9C1B-FEDE00000001}"><f:kind xmlns:f="urn:feder" v="waterfall"/></c:ext></c:extLst>' : ''}'
        '</c:chartSpace>';
  }

  String? sheetRels(int i) {
    final ext = _externalLinks(wb.sheets[i]);
    final images = _hasDrawing(i);
    final notes = wb.sheets[i].notes.isNotEmpty;
    final pivots = exportPivots(wb);
    final own = [for (var k = 0; k < pivots.length; k++) if (pivots[k].$1 == i) k + 1];
    if (ext.isEmpty && !images && !notes && own.isEmpty) return null;
    return '$_xmlHead<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
        '${[for (var n = 0; n < ext.length; n++) '<Relationship Id="rId${n + 1}" Type="$_nsRel/hyperlink" Target="${_esc(ext[n].value)}" TargetMode="External"/>'].join()}'
        '${notes ? '<Relationship Id="rIdNote" Type="$_nsRel/comments" Target="../comments${i + 1}.xml"/><Relationship Id="rIdVml" Type="$_nsRel/vmlDrawing" Target="../drawings/vmlDrawing${i + 1}.vml"/>' : ''}'
        '${images ? '<Relationship Id="rIdBild" Type="$_nsRel/drawing" Target="../drawings/drawing${i + 1}.xml"/>' : ''}'
        '${[for (final n in own) '<Relationship Id="rIdPivot$n" Type="$_nsRel/pivotTable" Target="../pivotTables/pivotTable$n.xml"/>'].join()}'
        '</Relationships>';
  }

  String _linksXml(Sheet sh) {
    if (sh.links.isEmpty) return '';
    final ext = _externalLinks(sh);
    final b = StringBuffer('<hyperlinks>');
    for (final e in sh.links.entries.toList()..sort((a, b) => a.key.compareTo(b.key))) {
      final ref = cellName(Sheet.colOf(e.key), Sheet.rowOf(e.key));
      if (SheetLink.isInternal(e.value)) {
        b.write('<hyperlink ref="$ref" location="${_esc(SheetLink.toLocation(e.value))}" display="${_esc(ref)}"/>');
      } else {
        final n = ext.indexWhere((x) => x.key == e.key) + 1;
        b.write('<hyperlink ref="$ref" r:id="rId$n"/>');
      }
    }
    b.write('</hyperlinks>');
    return b.toString();
  }

  String sheetXml(int si) {
    final sh = wb.sheets[si];
    final b = StringBuffer('$_xmlHead<worksheet xmlns="$_nsMain" xmlns:r="$_nsRel">');
    if (sh.page?.fit ?? false) b.write('<sheetPr><pageSetUpPr fitToPage="1"/></sheetPr>');
    if (sh.freezeCols > 0 || sh.freezeRows > 0) {
      final fc = sh.freezeCols, fr = sh.freezeRows;
      final pane = fc > 0 && fr > 0 ? 'bottomRight' : (fr > 0 ? 'bottomLeft' : 'topRight');
      b.write(
        '<sheetViews><sheetView workbookViewId="0"><pane${fc > 0 ? ' xSplit="$fc"' : ''}${fr > 0 ? ' ySplit="$fr"' : ''}'
        ' topLeftCell="${cellName(fc, fr)}" activePane="$pane" state="frozen"/></sheetView></sheetViews>',
      );
    }
    final widths = sh.colWidths.keys.toList()..sort();
    if (widths.isNotEmpty) {
      b.write('<cols>');
      for (final c in widths) {
        b.write(
          '<col min="${c + 1}" max="${c + 1}" width="${_pxCols(sh.colWidths[c]!).toStringAsFixed(2)}" customWidth="1"/>',
        );
      }
      b.write('</cols>');
    }
    b.write('<sheetData>');
    // Verbundene Bereiche: jede Randzelle bekommt ihren Teil des Rahmens (wie Excel).
    final over = <int, CellStyle>{};
    for (final m in sh.merges) {
      if ((m.c2 - m.c1 + 1) * (m.r2 - m.r1 + 1) > 5000) continue;
      final st = sh.at(m.c1, m.r1)?.style ?? CellStyle.none;
      for (var r = m.r1; r <= m.r2; r++) {
        for (var c = m.c1; c <= m.c2; c++) {
          var e = 0;
          if (r == m.r1) e |= st.side(CellStyle.top) << CellStyle.top;
          if (c == m.c2) e |= st.side(CellStyle.right) << CellStyle.right;
          if (r == m.r2) e |= st.side(CellStyle.bottom) << CellStyle.bottom;
          if (c == m.c1) e |= st.side(CellStyle.left) << CellStyle.left;
          over[Sheet.key(c, r)] = st.copyWith(border: e, borderColor: e == 0 ? null : st.borderColor);
        }
      }
    }
    final hiddenRows = wb.hiddenRowSet(si);
    final keys = {...sh.cells.keys, ...over.keys, for (final r in hiddenRows) Sheet.key(0, r)}.toList()..sort();
    int? openRow;
    for (final k in keys) {
      final cell = sh.cells[k] ?? SheetCell('');
      final style = over[k] ?? cell.style;
      if (cell.raw.isEmpty && style.isDefault && !hiddenRows.contains(Sheet.rowOf(k))) continue;
      final c = Sheet.colOf(k);
      final r = Sheet.rowOf(k);
      if (openRow != r) {
        if (openRow != null) b.write('</row>');
        openRow = r;
        final h = sh.rowHeights[r];
        b.write('<row r="${r + 1}"${h != null ? ' ht="${_pxRow(h).toStringAsFixed(2)}" customHeight="1"' : ''}${hiddenRows.contains(r) ? ' hidden="1"' : ''}>');
      }
      final ref = cellName(c, r);
      final s = xf(style);
      final sAttr = s != 0 ? ' s="$s"' : '';
      if (cell.raw.isEmpty) {
        b.write('<c r="$ref"$sAttr/>');
        continue;
      }
      final p = cell.parsed;
      if (p.formula != null) {
        final v = wb.valueAt(si, c, r);
        final f = _esc(_withXlfn(formulaText(swapTextFormatSeparators(p.formula!), english: true)));
        if (v is double) {
          b.write('<c r="$ref"$sAttr><f>$f</f><v>${_num(v)}</v></c>');
        } else if (v is bool) {
          b.write('<c r="$ref"$sAttr t="b"><f>$f</f><v>${v ? 1 : 0}</v></c>');
        } else if (v is SheetError) {
          b.write('<c r="$ref"$sAttr t="e"><f>$f</f><v>${_errOut(v)}</v></c>');
        } else {
          b.write('<c r="$ref"$sAttr t="str"><f>$f</f><v>${_esc('${v ?? ''}')}</v></c>');
        }
      } else if (p.error != null) {
        b.write('<c r="$ref"$sAttr t="s"><v>${_sst(cell.raw)}</v></c>');
      } else {
        final v = p.value;
        if (v is double) {
          b.write('<c r="$ref"$sAttr><v>${_num(v)}</v></c>');
        } else if (v is bool) {
          b.write('<c r="$ref"$sAttr t="b"><v>${v ? 1 : 0}</v></c>');
        } else if (v == null) {
          b.write('<c r="$ref"$sAttr/>');
        } else {
          b.write('<c r="$ref"$sAttr t="s"><v>${_sst('$v')}</v></c>');
        }
      }
    }
    if (openRow != null) b.write('</row>');
    b.write('</sheetData>');
    if (sh.protected) {
      final pw = sh.protectHash == null ? '' : ' password="${sh.protectHash}"';
      b.write('<sheetProtection$pw sheet="1" objects="1" scenarios="1"/>');
    }
    final fl = sh.filter;
    if (fl != null) {
      b.write('<autoFilter ref="${cellName(fl.c1, fl.r1)}:${cellName(fl.c2, fl.r2)}"');
      final cols = fl.hide.entries.where((e) => e.value.isNotEmpty).toList()..sort((a, b) => a.key.compareTo(b.key));
      if (cols.isEmpty) {
        b.write('/>');
      } else {
        b.write('>');
        for (final e in cols) {
          final shown = <String>{};
          var blank = false;
          for (var r = fl.r1 + 1; r <= fl.r2; r++) {
            final t = wb.displayAt(si, e.key, r);
            if (e.value.contains(t)) continue;
            if (t.isEmpty) {
              blank = true;
            } else {
              shown.add(t);
            }
          }
          b.write('<filterColumn colId="${e.key - fl.c1}"><filters${blank ? ' blank="1"' : ''}>');
          for (final t in shown) {
            b.write('<filter val="${_esc(t)}"/>');
          }
          b.write('</filters></filterColumn>');
        }
        b.write('</autoFilter>');
      }
    }
    if (sh.merges.isNotEmpty) {
      b.write('<mergeCells count="${sh.merges.length}">');
      for (final m in sh.merges) {
        b.write('<mergeCell ref="${cellName(m.c1, m.r1)}:${cellName(m.c2, m.r2)}"/>');
      }
      b.write('</mergeCells>');
    }
    b.write(_condXml(sh));
    b.write(_validXml(sh));
    b.write(_linksXml(sh));
    b.write(_pageXml(sh));
    if (sh.rowBreaks.isNotEmpty) {
      final ids = (sh.rowBreaks.where((r) => r > 0).toList()..sort());
      b.write('<rowBreaks count="${ids.length}" manualBreakCount="${ids.length}">');
      for (final id in ids) {
        b.write('<brk id="$id" max="16383" man="1"/>');
      }
      b.write('</rowBreaks>');
    }
    if (sh.colBreaks.isNotEmpty) {
      final ids = (sh.colBreaks.where((c) => c > 0).toList()..sort());
      b.write('<colBreaks count="${ids.length}" manualBreakCount="${ids.length}">');
      for (final id in ids) {
        b.write('<brk id="$id" max="1048575" man="1"/>');
      }
      b.write('</colBreaks>');
    }
    if (sh.images.isNotEmpty || sh.charts.isNotEmpty) b.write('<drawing r:id="rIdBild"/>');
    if (sh.notes.isNotEmpty) b.write('<legacyDrawing r:id="rIdVml"/>');
    b.write('</worksheet>');
    return b.toString();
  }
}


/// Entfernt Excel-Präfixe neuerer Funktionen (`_xlfn.`, `_xlws.`) vor dem Lesen.
String _unXlfn(String t) => t.replaceAll(RegExp(r'_xl(fn|ws)\.(_xlws\.)?', caseSensitive: false), '');

const _xlfnNames = [
  'ARABIC', 'BASE', 'DECIMAL', 'UNICODE', 'UNICHAR', 'ISOWEEKNUM', 'TEXTBEFORE', 'TEXTAFTER', 'TEXTSPLIT',
  'BITAND', 'BITOR', 'BITXOR', 'BITLSHIFT', 'BITRSHIFT', 'COMBINA', 'DAYS', 'IFNA', 'XOR',
  'IFS', 'MAXIFS', 'MINIFS', 'SWITCH', 'TEXTJOIN', 'CONCAT', 'XLOOKUP',
  'COT', 'CSC', 'SEC', 'RRI', 'PDURATION', 'NUMBERVALUE',
  // Excel 2010 und neuer: Namen mit Punkt und weitere Verteilungsfunktionen
  'STDEV.S', 'STDEV.P', 'VAR.S', 'VAR.P', 'MODE.SNGL', 'COVARIANCE.S', 'COVARIANCE.P',
  'QUARTILE.INC', 'PERCENTILE.INC', 'RANK.EQ', 'NORM.DIST', 'NORM.S.DIST', 'NORM.INV',
  'NORM.S.INV', 'PHI', 'GAUSS', 'SKEW.P', 'COTH', 'CSCH', 'SECH', 'ACOT', 'ACOTH',
  'BINOM.DIST.RANGE', 'BINOM.DIST', 'BINOM.INV', 'POISSON.DIST', 'EXPON.DIST', 'GAMMA.DIST',
  'GAMMA.INV', 'GAMMA', 'GAMMALN.PRECISE', 'CHISQ.DIST.RT', 'CHISQ.DIST', 'CHISQ.INV.RT',
  'CHISQ.INV', 'T.DIST.2T', 'T.DIST.RT', 'T.DIST', 'T.INV.2T', 'T.INV', 'F.DIST.RT', 'F.DIST',
  'F.INV.RT', 'F.INV', 'BETA.DIST', 'BETA.INV', 'LOGNORM.DIST', 'LOGNORM.INV', 'WEIBULL.DIST',
  'HYPGEOM.DIST', 'NEGBINOM.DIST', 'CONFIDENCE.NORM', 'CONFIDENCE.T',
];

final _xlfnRe = RegExp('(?<![A-Za-z0-9_.])(${_xlfnNames.join('|')})\\(');

/// Setzt beim Schreiben das `_xlfn.`-Präfix, das Excel/Planmaker für neuere Funktionen verlangen.
String _withXlfn(String f) => f.replaceAllMapped(_xlfnRe, (m) => '_xlfn.${m[1]}(');

/// Breite und Höhe tauschen, die Mitte bleibt.
void _swapSides(SheetImage i) {
  final cx = i.x + i.w / 2, cy = i.y + i.h / 2, w = i.w;
  i
    ..w = i.h
    ..h = w
    ..x = cx - i.w / 2
    ..y = cy - i.h / 2;
}
