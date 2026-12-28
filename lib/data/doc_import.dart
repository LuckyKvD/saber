import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:image/image.dart' as img;
import 'package:saber/data/doc_changes.dart';
import 'package:saber/data/doc_layout.dart';
import 'package:saber/data/doc_shape.dart';
import 'package:saber/data/doc_toc.dart';
import 'package:saber/data/doc_styles.dart';
import 'package:saber/data/documents.dart';
import 'package:xml/xml.dart';

/// Ergebnis eines Word-Imports: das Dokument und Hinweise, was nicht
/// übernommen werden konnte.
class DocxImportResult {
  DocxImportResult(this.doc, this.notes);
  final FederDoc doc;
  final List<String> notes;
}

class DocxImportException implements Exception {
  DocxImportException(this.message);
  final String message;
  @override
  String toString() => message;
}

// ------------------------------------------------------------ XML-Helfer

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

Iterable<XmlElement> _cs(XmlElement? e, String name) =>
    e == null ? const [] : e.childElements.where((x) => x.name.local == name);

/// Schalter-Element (`<w:b/>`, `<w:b w:val="0"/>`): null, wenn es fehlt.
bool? _flag(XmlElement? parent, String name) {
  final e = _c(parent, name);
  if (e == null) return null;
  final v = _a(e, 'val');
  return !(v == '0' || v == 'false' || v == 'off' || v == 'none');
}

double? _num(String? s) => s == null ? null : double.tryParse(s);

// ------------------------------------------------------ Eigenschaften

class _Rp {
  bool? b, i, u, s;
  double? sz; // Punkt
  String? font; // Word-Schriftname
  String? color; // RRGGBB oder 'auto'
  String? vert; // 'sub' | 'super' | 'base'
  String? hl; // Hintergrund RRGGBB oder 'none'

  void over(_Rp o) {
    vert = o.vert ?? vert;
    hl = o.hl ?? hl;
    b = o.b ?? b;
    i = o.i ?? i;
    u = o.u ?? u;
    s = o.s ?? s;
    sz = o.sz ?? sz;
    font = o.font ?? font;
    color = o.color ?? color;
  }

  _Rp copy() => _Rp()..over(this);
}

class _Pp {
  String? align;
  double? line; // Vielfaches
  int? left; // Twips
  int? numId, ilvl;
  int? heading;

  void over(_Pp o) {
    align = o.align ?? align;
    line = o.line ?? line;
    left = o.left ?? left;
    numId = o.numId ?? numId;
    ilvl = o.ilvl ?? ilvl;
    heading = o.heading ?? heading;
  }
}

const _highlightColors = {
  'yellow': 'FFFF00',
  'green': '00FF00',
  'cyan': '00FFFF',
  'magenta': 'FF00FF',
  'blue': '0000FF',
  'red': 'FF0000',
  'darkBlue': '000080',
  'darkCyan': '008080',
  'darkGreen': '008000',
  'darkMagenta': '800080',
  'darkRed': '800000',
  'darkYellow': '808000',
  'darkGray': '808080',
  'lightGray': 'C0C0C0',
  'black': '000000',
  'white': 'FFFFFF',
};

_Rp _rpr(XmlElement? e) {
  final r = _Rp();
  if (e == null) return r;
  r.b = _flag(e, 'b');
  r.i = _flag(e, 'i');
  r.s = _flag(e, 'strike') ?? _flag(e, 'dstrike');
  final u = _c(e, 'u');
  if (u != null) r.u = _a(u, 'val') != 'none';
  final sz = _num(_a(_c(e, 'sz'), 'val'));
  if (sz != null) r.sz = sz / 2;
  final f = _c(e, 'rFonts');
  r.font = _a(f, 'ascii') ?? _a(f, 'hAnsi');
  final col = _a(_c(e, 'color'), 'val');
  if (col != null) r.color = col;
  switch (_a(_c(e, 'vertAlign'), 'val')) {
    case 'superscript':
      r.vert = 'super';
    case 'subscript':
      r.vert = 'sub';
    case 'baseline':
      r.vert = 'base';
  }
  final hlv = _a(_c(e, 'highlight'), 'val');
  if (hlv != null) {
    r.hl = hlv == 'none' ? 'none' : _highlightColors[hlv];
  } else {
    final fill = _a(_c(e, 'shd'), 'fill');
    if (fill != null && fill != 'auto' && RegExp(r'^[0-9a-fA-F]{6}$').hasMatch(fill)) r.hl = fill.toUpperCase();
  }
  return r;
}

_Pp _ppr(XmlElement? e) {
  final p = _Pp();
  if (e == null) return p;
  switch (_a(_c(e, 'jc'), 'val')) {
    case 'left' || 'start':
      p.align = 'left';
    case 'center':
      p.align = 'center';
    case 'right' || 'end':
      p.align = 'right';
    case 'both' || 'distribute':
      p.align = 'justify';
  }
  final sp = _c(e, 'spacing');
  final line = _num(_a(sp, 'line'));
  final rule = _a(sp, 'lineRule');
  if (line != null && (rule == null || rule == 'auto')) p.line = line / 240;
  final ind = _c(e, 'ind');
  final left = _num(_a(ind, 'left') ?? _a(ind, 'start'));
  if (left != null) p.left = left.round();
  final np = _c(e, 'numPr');
  if (np != null) {
    p.numId = int.tryParse(_a(_c(np, 'numId'), 'val') ?? '');
    p.ilvl = int.tryParse(_a(_c(np, 'ilvl'), 'val') ?? '');
  }
  return p;
}

class _Style {
  _Style(this.id, this.type, this.name, this.basedOn, this.pp, this.rp, this.isDefault, {this.custom = false});
  final bool custom;
  final String id, type, name;
  final String? basedOn;
  final _Pp pp;
  final _Rp rp;
  final bool isDefault;
}

int? _headingLevel(String name) {
  final m = RegExp(r'^(?:heading|überschrift)\s*(\d)', caseSensitive: false).firstMatch(name.trim());
  return m == null ? null : int.parse(m.group(1)!);
}

// ------------------------------------------------------------------ Teile

class _Part {
  _Part(this.root, this.rels);
  final XmlElement root;
  final Map<String, String> rels; // rId → Pfad im Paket
}

class _Fld {
  String instr = '';
  int phase = 0;
  String? token;
}

class _Out {
  final ops = <Map<String, dynamic>>[];

  /// Merkmale der Änderungsverfolgung für alles, was gerade gelesen wird.
  Map<String, dynamic> track = const {};

  void text(String t, Map<String, dynamic> base) {
    if (t.isEmpty) return;
    final attrs = {...base, ...track};
    if (ops.isNotEmpty) {
      final l = ops.last;
      final li = l['insert'];
      if (li is String && !li.endsWith('\n') && jsonEncode(l['attributes'] ?? const {}) == jsonEncode(attrs)) {
        l['insert'] = li + t;
        return;
      }
    }
    ops.add({'insert': t, if (attrs.isNotEmpty) 'attributes': attrs});
  }

  void embed(String key, String v) => ops.add({
    'insert': {key: v},
    if (track.isNotEmpty) 'attributes': {...track},
  });

  void endPara(Map<String, dynamic> base) {
    final attrs = {...base, ...track};
    ops.add({'insert': '\n', if (attrs.isNotEmpty) 'attributes': attrs});
  }

  bool get endsInNewline {
    if (ops.isEmpty) return true;
    final i = ops.last['insert'];
    return i is String && i.endsWith('\n');
  }
}

/// Liest .docx-Dateien (Word) in ein [FederDoc].
abstract class DocxImport {
  static DocxImportResult parse(Uint8List bytes) {
    final Archive zip;
    try {
      zip = ZipDecoder().decodeBytes(bytes);
    } catch (_) {
      throw DocxImportException('Die Datei ist keine gültige Word-Datei (.docx).');
    }
    final files = <String, List<int>>{};
    for (final f in zip) {
      if (!f.isFile) continue;
      final c = f.content;
      if (c is List<int>) files[f.name.replaceAll('\\', '/')] = c;
    }
    if (!files.containsKey('word/document.xml')) {
      throw DocxImportException('Die Datei enthält kein Word-Dokument (word/document.xml fehlt).');
    }
    return _Importer(files).run();
  }
}

class _Importer {
  _Importer(this.files);
  final Map<String, List<int>> files;
  final notes = <String>[];
  final images = <String, DocImage>{};
  var _n = 0;
  var skippedImages = 0, skippedShapes = 0;
  var simplifiedShapes = 0, mixedShapeText = 0;
  var _lostComments = 0;

  final styles = <String, _Style>{};
  final _resolved = <String, (_Pp, _Rp)>{};
  var _defRp = _Rp();
  _Pp _defPp = _Pp();
  String? _defParaStyle;
  final numKinds = <int, Map<int, String>>{};

  var margins = const DocMargins();
  /// Merkt sich nur die Seitenmaße.
  final _paper = FederDoc();
  late _Part _cur; // Teil, aus dem gerade gelesen wird (für Bild-Beziehungen)
  var _hf = false;
  final _fields = <_Fld>[];
  Map<String, dynamic> _block = const {};
  bool _inCell = false;
  bool _brHere = false;

  // Word-Inhaltsverzeichnis: Einträge sammeln und als Feder-Verzeichnis ausgeben
  final _tocPending = <(int, String, int)>[];
  String? _tocHeading;

  static final _tocEntryStyle = RegExp(r'^(?:toc|verzeichnis|inhaltsverzeichnis)\s*(\d)\b', caseSensitive: false);
  static final _tocHeadingStyle = RegExp(r'^(?:toc\s*heading|inhaltsverzeichnis(?:\s*[üu]e?berschrift)?|verzeichnis[üu]e?berschrift)$', caseSensitive: false);

  String _plainOf(XmlElement p) {
    final b = StringBuffer();
    for (final e in p.descendantElements) {
      final n = e.name.local;
      if (n == 't') {
        b.write(e.innerText);
      } else if (n == 'tab' && e.parentElement?.name.local != 'tabs') {
        b.write('\t');
      }
    }
    return b.toString();
  }

  void _flushToc(_Out out) {
    if (_tocPending.isEmpty) {
      _tocHeading = null;
      return;
    }
    final contentW = _paper.pageW - (margins.left + margins.right) * DocLayout.ptPerCm;
    if (!out.endsInNewline) out.endPara(const {});
    out.embed(docTocEmbed, '${_tocPending.length}');
    out.text(_tocHeading ?? DocToc.title, {'bold': true, 'size': '16'});
    out.endPara(const {});
    for (final e in _tocPending) {
      out.text(e.$3 > 0 ? DocToc.entryText(e.$2, e.$3, e.$1, contentW) : e.$2, const {});
      out.endPara(e.$1 > 1 ? {'indent': e.$1 - 1} : const {});
    }
    _tocPending.clear();
    _tocHeading = null;
  }

  XmlElement? _xml(String path) {
    final b = files[path];
    if (b == null) return null;
    try {
      return XmlDocument.parse(utf8.decode(b, allowMalformed: true)).rootElement;
    } catch (_) {
      return null;
    }
  }

  final _noteCache = <String, Map<String, String>>{};

  /// Text der Word-Fuß- oder Endnote [id] aus [file] (reiner Text, ohne Nummernmarke).
  String? _noteText(String file, String tag, String? id) {
    if (id == null) return null;
    var m = _noteCache[file];
    if (m == null) {
      m = _noteCache[file] = {};
      final root = _xml(file);
      if (root != null) {
        for (final f in _cs(root, tag)) {
          final fid = _a(f, 'id');
          if (fid == null) continue;
          final sb = StringBuffer();
          for (final t in f.descendantElements) {
            if (t.name.local == 't') sb.write(t.innerText);
            if (t.name.local == 'p' && sb.isNotEmpty) sb.write(' ');
          }
          m[fid] = sb.toString().replaceAll(RegExp(r'\s+'), ' ').trim();
        }
      }
    }
    final t = m[id];
    return t == null || t.isEmpty ? null : t;
  }

  Map<String, String>? _comments;

  /// Word-Kommentar [id] als Wert der Kommentar-Marke.
  String? _commentText(String? id) {
    if (id == null) return null;
    var m = _comments;
    if (m == null) {
      m = _comments = {};
      final root = _xml('word/comments.xml');
      for (final c in _cs(root, 'comment')) {
        final cid = _a(c, 'id');
        if (cid == null) continue;
        final text = [
          for (final p in c.descendantElements)
            if (p.name.local == 'p') p.descendantElements.where((t) => t.name.local == 't').map((t) => t.innerText).join(),
        ].join('\n').trim();
        if (text.isEmpty) continue;
        m[cid] = docCommentValue((_a(c, 'author') ?? '').trim(), text);
      }
    }
    return m[id];
  }

  String? _footnoteText(String? id) => _noteText('word/footnotes.xml', 'footnote', id);

  /// Endnoten erscheinen in Feder als Fußnoten (Feder kennt nur Fußnoten am Seitenende).
  String? _endnoteText(String? id) => _noteText('word/endnotes.xml', 'endnote', id);

  Map<String, String> _rels(String partPath) {
    final dir = partPath.contains('/') ? partPath.substring(0, partPath.lastIndexOf('/')) : '';
    final name = partPath.substring(partPath.lastIndexOf('/') + 1);
    final root = _xml('${dir.isEmpty ? '' : '$dir/'}_rels/$name.rels');
    final out = <String, String>{};
    if (root == null) return out;
    for (final r in _cs(root, 'Relationship')) {
      final id = _a(r, 'Id'), target = _a(r, 'Target');
      if (id == null || target == null || _a(r, 'TargetMode') == 'External') continue;
      out[id] = _norm(dir, target);
    }
    return out;
  }

  static String _norm(String dir, String target) {
    if (target.startsWith('/')) return target.substring(1);
    final parts = <String>[...dir.split('/').where((s) => s.isNotEmpty)];
    for (final s in target.split('/')) {
      if (s == '..') {
        if (parts.isNotEmpty) parts.removeLast();
      } else if (s != '.' && s.isNotEmpty) {
        parts.add(s);
      }
    }
    return parts.join('/');
  }

  DocxImportResult run() {
    final docRoot = _xml('word/document.xml');
    if (docRoot == null) throw DocxImportException('word/document.xml ist nicht lesbar.');
    _loadStyles();
    _loadNumbering();
    final body = _c(docRoot, 'body');
    if (body == null) throw DocxImportException('Das Dokument hat keinen Text.');
    _cur = _Part(docRoot, _rels('word/document.xml'));

    final sect = _c(body, 'sectPr') ?? body.descendantElements.where((e) => e.name.local == 'sectPr').lastOrNull;
    var firstDiff = false;
    if (sect != null) {
      final pm = _c(sect, 'pgMar');
      double cm(String n, double d) {
        final v = _num(_a(pm, n));
        return v == null ? d : (v / 567).clamp(0.3, 8.0).toDouble();
      }

      margins = DocMargins(
        top: cm('top', 2.5),
        bottom: cm('bottom', 2.0),
        left: cm('left', 2.5),
        right: cm('right', 2.0),
      );
      firstDiff = _c(sect, 'titlePg') != null;
      final sz = _c(sect, 'pgSz');
      final w = _num(_a(sz, 'w')), h = _num(_a(sz, 'h'));
      // Zwanzigstel Punkt; Querformat steht schon als breiter-als-hoch da.
      if (w != null && h != null) _paper.setPage(w / 20, h / 20);
    }

    final out = _Out();
    _hf = false;
    _blocks(body.childElements, out);
    _flushToc(out);
    if (!out.endsInNewline || out.ops.isEmpty) out.endPara(const {});
    final columns = _columns(sect);

    List<dynamic> hf(String kind, String type) {
      if (sect == null) return const [];
      for (final r in _cs(sect, '${kind}Reference')) {
        if (_a(r, 'type') != type) continue;
        final target = _cur.rels[_a(r, 'id') ?? ''];
        if (target == null) continue;
        final root = _xml(target);
        if (root == null) continue;
        final saved = _cur;
        _cur = _Part(root, _rels(target));
        _hf = true;
        final o = _Out();
        _blocks(root.childElements, o);
        _hf = false;
        _cur = saved;
        if (!o.endsInNewline || o.ops.isEmpty) o.endPara(const {});
        return o.ops;
      }
      return const [];
    }

    final header = hf('header', 'default');
    final footer = hf('footer', 'default');
    final headerFirst = firstDiff ? hf('header', 'first') : const <dynamic>[];
    final footerFirst = firstDiff ? hf('footer', 'first') : const <dynamic>[];

    if (skippedImages > 0) {
      notes.add('$skippedImages Bild(er) in einem nicht unterstützten Format wurden nicht übernommen.');
    }
    if (skippedShapes > 0) {
      notes.add('$skippedShapes Textfeld(er)/Form(en)/Zeichnung(en) wurden nicht übernommen.');
    }
    if (_lostComments > 0) {
      notes.add('$_lostComments Kommentar(e) in Tabellen oder Kopf-/Fußzeilen wurden nicht übernommen.');
    }
    if (docRoot.descendantElements.any((e) => const {'rPrChange', 'pPrChange', 'tblPrChange', 'sectPrChange'}.contains(e.name.local))) {
      notes.add('Änderungsverfolgung: Nachverfolgte Formatänderungen wurden übernommen, als wären sie angenommen.');
    }
    if (docRoot.descendantElements.any(
      (e) => const {'ins', 'del'}.contains(e.name.local) && const {'trPr', 'tcPr'}.contains(e.parentElement?.name.local),
    )) {
      notes.add('Änderungsverfolgung: Nachverfolgte Änderungen am Tabellenaufbau wurden nicht als Änderung übernommen.');
    }
    if (simplifiedShapes > 0) {
      notes.add('$simplifiedShapes Form(en) mit unbekanntem Umriss wurden als Rechteck übernommen.');
    }
    if (mixedShapeText > 0) {
      notes.add('In $mixedShapeText Textfeld(ern) wurde unterschiedliche Formatierung vereinheitlicht.');
    }
    final settings = _xml('word/settings.xml');
    final track = settings != null && _c(settings, 'trackRevisions') != null;
    return DocxImportResult(
      FederDoc(
        delta: out.ops,
        margins: margins,
        header: header,
        headerFirst: headerFirst,
        footer: footer,
        footerFirst: footerFirst,
        firstDiff: firstDiff,
        images: images,
      )
        ..setPage(_paper.pageW, _paper.pageH)
        ..trackChanges = track
        ..styles = _docStyles()
        ..columns = columns.$1
        ..colGap = columns.$2
        ..colSpan = columns.$3,
      notes,
    );
  }

  // ----------------------------------------------------------------- Spalten

  /// Abschnittsenden im Text: (Zahl der Absätze bis dahin, Spalten).
  final _sections = <(int, int)>[];

  static int _colCount(XmlElement? sect) =>
      (int.tryParse(_a(_c(sect, 'cols'), 'num') ?? '') ?? 1).clamp(1, 3);

  /// Spalten, Abstand (cm) und Absätze über die ganze Breite.
  (int, double, int) _columns(XmlElement? sect) {
    final n = _colCount(sect);
    final twips = _num(_a(_c(sect, 'cols'), 'space'));
    final gap = twips == null ? 1.25 : (twips / 567).clamp(0.2, 4.0).toDouble();
    final differs = _sections.any((s) => s.$2 != n);
    if (!differs) return (n, gap, 0);
    if (n > 1 && _sections.every((s) => s.$2 == 1)) return (n, gap, _sections.last.$1);
    notes.add('Unterschiedliche Spalten je Abschnitt wurden vereinheitlicht.');
    return (n, gap, 0);
  }

  // ----------------------------------------------------------- Formatvorlagen

  final _used = <String>{};

  /// Die eigenen und die benutzten Absatzvorlagen (ohne Standard, Überschriften, Verzeichnisse).
  Map<String, DocStyle> _docStyles() {
    final out = <String, DocStyle>{};
    for (final st in styles.values) {
      if (st.type != 'paragraph' || st.id == _defParaStyle) continue;
      if (!st.custom && !_used.contains(st.id)) continue;
      if (_tocEntryStyle.hasMatch(st.name) || _tocHeadingStyle.hasMatch(st.name.trim())) continue;
      final (sp, sr) = _style(st.id);
      if (sp.heading != null) continue;
      final pp = _Pp()
        ..over(_defPp)
        ..over(sp);
      final lh = pp.line;
      out[st.id] = DocStyle(
        st.name,
        text: _attrs(_defRp.copy()..over(sr)),
        block: {
          if (pp.align != null && pp.align != 'left') 'align': pp.align,
          if (lh != null && lh >= 0.5 && lh <= 3 && (lh - 1.15).abs() > 0.01) 'line-height': (lh * 100).round() / 100,
        },
      );
    }
    return out;
  }

  void _loadStyles() {
    final root = _xml('word/styles.xml');
    if (root == null) return;
    final dd = _c(root, 'docDefaults');
    _defRp = _rpr(_c(_c(dd, 'rPrDefault'), 'rPr'));
    _defPp = _ppr(_c(_c(dd, 'pPrDefault'), 'pPr'));
    for (final s in _cs(root, 'style')) {
      final id = _a(s, 'styleId');
      if (id == null) continue;
      final type = _a(s, 'type') ?? 'paragraph';
      final name = _a(_c(s, 'name'), 'val') ?? id;
      final st = _Style(
        id,
        type,
        name,
        _a(_c(s, 'basedOn'), 'val'),
        _ppr(_c(s, 'pPr')),
        _rpr(_c(s, 'rPr')),
        _a(s, 'default') == '1' || _a(s, 'default') == 'true',
        custom: _a(s, 'customStyle') == '1' || _a(s, 'customStyle') == 'true',
      );
      styles[id] = st;
      if (type == 'paragraph' && st.isDefault) _defParaStyle = id;
    }
  }

  (_Pp, _Rp) _style(String? id, [int depth = 0]) {
    if (id == null || !styles.containsKey(id) || depth > 12) return (_Pp(), _Rp());
    final hit = _resolved[id];
    if (hit != null) return hit;
    final st = styles[id]!;
    final base = st.basedOn == null ? (_Pp(), _Rp()) : _style(st.basedOn, depth + 1);
    final pp = _Pp()..over(base.$1);
    pp.over(st.pp);
    final rp = base.$2.copy()..over(st.rp);
    final h = _headingLevel(st.name);
    if (h != null) pp.heading = h;
    return _resolved[id] = (pp, rp);
  }

  void _loadNumbering() {
    final root = _xml('word/numbering.xml');
    if (root == null) return;
    final abs = <int, Map<int, String>>{};
    for (final a in _cs(root, 'abstractNum')) {
      final id = int.tryParse(_a(a, 'abstractNumId') ?? '');
      if (id == null) continue;
      final lv = <int, String>{};
      for (final l in _cs(a, 'lvl')) {
        final il = int.tryParse(_a(l, 'ilvl') ?? '') ?? 0;
        lv[il] = _a(_c(l, 'numFmt'), 'val') == 'bullet' ? 'bullet' : 'ordered';
      }
      abs[id] = lv;
    }
    for (final n in _cs(root, 'num')) {
      final id = int.tryParse(_a(n, 'numId') ?? '');
      final ab = int.tryParse(_a(_c(n, 'abstractNumId'), 'val') ?? '');
      if (id != null && ab != null && abs[ab] != null) numKinds[id] = abs[ab]!;
    }
  }

  // --------------------------------------------------------------- Inhalt

  void _blocks(Iterable<XmlElement> items, _Out out) {
    for (final e in items) {
      switch (e.name.local) {
        case 'p':
          _para(e, out);
        case 'tbl':
          if (_hf) {
            _flattenTable(e, out);
          } else {
            _table(e, out);
          }
        case 'sdt':
          final content = _c(e, 'sdtContent');
          if (content != null) _blocks(content.childElements, out);
        case 'customXml':
          _blocks(e.childElements, out);
        case 'ins' || 'moveTo' || 'del' || 'moveFrom':
          _trackedInto(e, out, () => _blocks(e.childElements, out));
      }
    }
  }

  void _flattenTable(XmlElement t, _Out out) {
    for (final r in _cs(t, 'tr')) {
      for (final c in _cs(r, 'tc')) {
        _blocks(c.childElements, out);
      }
    }
  }

  void _table(XmlElement t, _Out out) {
    final grid = [for (final g in _cs(_c(t, 'tblGrid'), 'gridCol')) _num(_a(g, 'w')) ?? 0.0];
    final id = 't${_n++}';
    var first = true;
    for (final tr in _cs(t, 'tr')) {
      final trPr = _c(tr, 'trPr');
      final header = first && _c(trPr, 'tblHeader') != null;
      first = false;
      final minH = (_num(_a(_c(trPr, 'trHeight'), 'val')) ?? 0) / 20;
      final widths = <double>[];
      final cells = <List<dynamic>>[];
      var gi = 0;
      for (final tc in _cs(tr, 'tc')) {
        final tcPr = _c(tc, 'tcPr');
        final span = math.max(1, int.tryParse(_a(_c(tcPr, 'gridSpan'), 'val') ?? '') ?? 1);
        var w = 0.0;
        for (var k = gi; k < gi + span && k < grid.length; k++) {
          w += grid[k];
        }
        if (w <= 0) w = _num(_a(_c(tcPr, 'tcW'), 'w')) ?? 1000;
        gi += span;
        widths.add(w);
        final co = _Out();
        final wasCell = _inCell;
        _inCell = true;
        _blocks(tc.childElements, co);
        _inCell = wasCell;
        final plain = co.ops.every((o) => o['insert'] is String && (o['insert'] as String).trim().isEmpty) &&
            co.ops.every((o) => o['attributes'] == null || o['insert'] == '\n');
        if (plain || co.ops.isEmpty) {
          cells.add(<dynamic>[]);
        } else {
          if (!co.endsInNewline) co.endPara(const {});
          cells.add(co.ops);
        }
      }
      if (cells.isEmpty) continue;
      final sum = widths.fold<double>(0, (a, b) => a + b);
      final row = DocTableRow(
        table: id,
        widths: [for (final w in widths) sum > 0 ? w / sum : 1.0 / widths.length],
        cells: cells,
        header: header,
        minH: minH,
      );
      out.embed(docRowEmbed, row.encode());
      out.endPara(const {});
    }
  }

  // ------------------------------------------------------------ Absätze

  static String? _fontFor(String? name) {
    if (name == null) return null;
    final n = name.toLowerCase();
    if (n.contains('courier') || n.contains('consolas') || n.contains('mono')) return 'LiberationMono';
    if (n.contains('times') || n.contains('cambria') || n.contains('georgia') || (n.contains('serif') && !n.contains('sans'))) {
      return 'LiberationSerif';
    }
    if (n.contains('calibri') || n.contains('carlito') || n.contains('aptos') || n.contains('segoe')) return 'Carlito';
    if (n.contains('arial') || n.contains('helvetica') || n.contains('liberation sans')) return 'LiberationSans';
    return null;
  }

  Map<String, dynamic> _attrs(_Rp r) {
    final a = <String, dynamic>{};
    if (r.b == true) a['bold'] = true;
    if (r.i == true) a['italic'] = true;
    if (r.u == true) a['underline'] = true;
    if (r.s == true) a['strike'] = true;
    final sz = r.sz;
    if (sz != null && (sz - 11).abs() > 0.01) {
      a['size'] = sz == sz.roundToDouble() ? '${sz.round()}' : sz.toStringAsFixed(1);
    }
    final f = _fontFor(r.font);
    if (f != null && f != 'LiberationSans') a['font'] = f;
    if (r.vert == 'super' || r.vert == 'sub') a['script'] = r.vert!;
    final hl = r.hl;
    if (hl != null && hl != 'none' && RegExp(r'^[0-9a-fA-F]{6}$').hasMatch(hl)) a['background'] = '#${hl.toLowerCase()}';
    final c = r.color;
    if (c != null && c != 'auto' && RegExp(r'^[0-9a-fA-F]{6}$').hasMatch(c) && c.toUpperCase() != '000000') {
      a['color'] = '#${c.toLowerCase()}';
    }
    return a;
  }

  void _para(XmlElement p, _Out out) {
    final pPr = _c(p, 'pPr');
    final styleId = _a(_c(pPr, 'pStyle'), 'val') ?? _defParaStyle;
    final st = _style(styleId);
    if (!_hf && !_inCell) {
      final stName = (styleId != null ? styles[styleId]?.name : null) ?? styleId ?? '';
      final em = _tocEntryStyle.firstMatch(stName) ?? (styleId == null ? null : _tocEntryStyle.firstMatch(styleId));
      if (em != null) {
        final raw = _plainOf(p).replaceAll('\u00A0', ' ');
        final cut = raw.lastIndexOf('\t');
        final title = (cut >= 0 ? raw.substring(0, cut) : raw).replaceAll('\t', ' ').trim();
        final page = cut >= 0 ? int.tryParse(raw.substring(cut + 1).trim()) ?? 0 : 0;
        if (title.isNotEmpty) _tocPending.add((int.parse(em.group(1)!).clamp(1, 3), title, page));
        return;
      }
      if (_tocHeadingStyle.hasMatch(stName.trim()) || (styleId != null && _tocHeadingStyle.hasMatch(styleId))) {
        _tocHeading = _plainOf(p).trim();
        return;
      }
      _flushToc(out);
    }
    final pp = _Pp()
      ..over(_defPp)
      ..over(st.$1)
      ..over(_ppr(pPr));
    final baseRp = _defRp.copy()..over(st.$2);
    final block = <String, dynamic>{};
    if (pp.align != null && pp.align != 'left') block['align'] = pp.align;
    final lh = pp.line;
    if (lh != null && lh >= 0.5 && lh <= 3 && (lh - 1.15).abs() > 0.01) {
      block['line-height'] = (lh * 100).round() / 100;
    }
    final nid = pp.numId;
    if (nid != null && nid > 0) {
      final kind = numKinds[nid]?[pp.ilvl ?? 0] ?? 'bullet';
      block['list'] = kind;
      final lvl = pp.ilvl ?? 0;
      if (lvl > 0) block['indent'] = lvl.clamp(0, 8);
    } else if (pp.heading != null) {
      block['header'] = pp.heading!.clamp(1, 3);
    } else if ((pp.left ?? 0) >= 360) {
      block['indent'] = (pp.left! / 720).round().clamp(1, 8);
    }
    // Änderungsverfolgung am Absatzende
    for (final e in _c(pPr, 'rPr')?.childElements ?? const <XmlElement>[]) {
      if (const {'ins', 'del', 'moveFrom', 'moveTo'}.contains(e.name.local)) {
        final c = _change(e);
        block[c.$1] = c.$2;
      }
    }
    if (!_hf && !_inCell && styleId != null && styleId != _defParaStyle && pp.heading == null && styles.containsKey(styleId)) {
      block[docStyleAttr] = styleId;
      _used.add(styleId);
    }
    _block = block;
    // Überschriften: Größe und Fett kommen aus Feder, nicht aus der Word-Vorlage
    final heading = pp.heading != null && nid == null;
    if (heading) {
      baseRp.sz = null;
      baseRp.b = null;
    }
    _brHere = false;
    if (pPr != null && _c(pPr, 'pageBreakBefore') != null && !_inCell) {
      if (!out.endsInNewline) out.endPara(const {});
      out.embed(docBreakEmbed, '1');
      out.endPara(const {});
    }
    _inline(p.childElements, baseRp, out);
    // Absatz, der nur den Umbruch enthielt: keinen leeren Absatz auf der neuen Seite erzeugen
    if (!(_brHere && out.endsInNewline)) out.endPara(block);
    final section = _c(pPr, 'sectPr');
    if (section != null && !_hf && !_inCell) {
      var count = 0;
      for (final op in out.ops) {
        final data = op is Map ? op['insert'] : null;
        if (data is String) count += '\n'.allMatches(data).length;
      }
      _sections.add((count, _colCount(section)));
    }
    _fields.clear();
  }

  bool get _suppressed {
    if (_fields.isEmpty) return false;
    final f = _fields.last;
    return f.phase == 0 || f.token != null;
  }

  static String? _tokenFor(String instr) {
    final w = instr.trim().split(RegExp(r'\s+')).firstOrNull?.toUpperCase();
    return switch (w) {
      'PAGE' => '{Seite}',
      'NUMPAGES' => '{Seiten}',
      'DATE' || 'TIME' || 'CREATEDATE' || 'SAVEDATE' || 'PRINTDATE' => '{Tagesdatum}',
      _ => null,
    };
  }

  void _inline(Iterable<XmlElement> items, _Rp base, _Out out) {
    for (final e in items) {
      switch (e.name.local) {
        case 'r':
          _run(e, base, out);
        case 'hyperlink' || 'smartTag' || 'customXml':
          _inline(e.childElements, base, out);
        case 'ins' || 'moveTo' || 'del' || 'moveFrom':
          _trackedInto(e, out, () => _inline(e.childElements, base, out));
        case 'sdt':
          final content = _c(e, 'sdtContent');
          if (content != null) _inline(content.childElements, base, out);
        case 'fldSimple':
          final token = _hf ? _tokenFor(_a(e, 'instr') ?? '') : null;
          if (token != null) {
            out.text(token, _attrs(base));
          } else {
            _inline(e.childElements, base, out);
          }
        case 'AlternateContent':
          final choice = _c(e, 'Choice');
          if (choice != null) _inline(choice.childElements, base, out);
      }
    }
  }

  static (String, String) _change(XmlElement e) {
    final deleted = e.name.local == 'del' || e.name.local == 'moveFrom';
    final author = (_a(e, 'author') ?? '').replaceAll('\u001F', ' ');
    return (deleted ? docDelAttr : docInsAttr, '$author\u001F${_a(e, 'date') ?? ''}');
  }

  void _trackedInto(XmlElement e, _Out out, void Function() read) {
    final before = out.track;
    final c = _change(e);
    out.track = {...before, c.$1: c.$2};
    read();
    out.track = before;
  }

  void _run(XmlElement r, _Rp base, _Out out) {
    final rp = base.copy();
    final cs = _a(_c(_c(r, 'rPr'), 'rStyle'), 'val');
    if (cs != null) rp.over(_style(cs).$2);
    rp.over(_rpr(_c(r, 'rPr')));
    final attrs = _attrs(rp);
    final symbolFont = (rp.font ?? '').toLowerCase().contains(RegExp(r'wingdings|symbol|webdings'));
    for (final k in r.childElements) {
      switch (k.name.local) {
        case 't' || 'delText':
          if (_suppressed) break;
          var t = k.innerText;
          if (symbolFont) {
            t = t.replaceAll(RegExp(r'[-]'), '·');
          }
          out.text(t, attrs);
        case 'tab':
          if (!_suppressed) out.text('\t', attrs);
        case 'noBreakHyphen':
          if (!_suppressed) out.text('-', attrs);
        case 'sym':
          if (!_suppressed) out.text('·', attrs);
        case 'br':
          final type = _a(k, 'type');
          if (type == 'page') {
            if (!_inCell && !_suppressed) {
              if (!out.endsInNewline) out.endPara(_block);
              out.embed(docBreakEmbed, '1');
              out.endPara(const {});
              _brHere = true;
            }
          } else if (type != 'column' && !_suppressed) {
            out.endPara(_block); // weicher Umbruch: neuer Absatz
          }
        case 'cr':
          if (!_suppressed) out.endPara(_block);
        case 'footnoteReference':
          if (!_hf && !_inCell && !_suppressed) {
            final t = _footnoteText(_a(k, 'id'));
            if (t != null) out.embed(docFootnoteEmbed, t);
          }
        case 'commentReference':
          if (!_hf && !_inCell && !_suppressed) {
            final t = _commentText(_a(k, 'id'));
            if (t != null) out.embed(docCommentEmbed, t);
          } else if (!_suppressed) {
            _lostComments++;
          }
        case 'endnoteReference':
          if (!_hf && !_inCell && !_suppressed) {
            final t = _endnoteText(_a(k, 'id'));
            if (t != null) out.embed(docFootnoteEmbed, t);
          }
        case 'instrText':
          if (_fields.isNotEmpty && _fields.last.phase == 0) _fields.last.instr += k.innerText;
        case 'fldChar':
          final t = _a(k, 'fldCharType');
          if (t == 'begin') {
            _fields.add(_Fld());
          } else if (t == 'separate' && _fields.isNotEmpty) {
            final f = _fields.last;
            f.phase = 1;
            f.token = _hf ? _tokenFor(f.instr) : null;
            if (f.token != null) out.text(f.token!, attrs);
          } else if (t == 'end' && _fields.isNotEmpty) {
            final f = _fields.removeLast();
            // Word-Indexeintrag (XE-Feld) wird zur Stichwortmarke
            final xe = RegExp(r'^\s*XE\s+"([^"]+)"', caseSensitive: false).firstMatch(f.instr);
            if (xe != null && !_hf && !_inCell) out.embed(docIndexEmbed, xe.group(1)!);
          }
        case 'drawing':
          if (!_suppressed) _drawing(k, out);
        case 'AlternateContent':
          final choice = _c(k, 'Choice');
          if (choice != null) {
            for (final d in _cs(choice, 'drawing')) {
              if (!_suppressed) _drawing(d, out);
            }
          }
        case 'pict' || 'object':
          skippedShapes++;
      }
    }
  }

  // ---------------------------------------------------------------- Bilder

  void _drawing(XmlElement d, _Out out) {
    final inline = _c(d, 'inline');
    final anchor = _c(d, 'anchor');
    final el = inline ?? anchor;
    if (el == null) return;
    XmlElement? blip;
    for (final x in el.descendantElements) {
      if (x.name.local == 'blip') {
        blip = x;
        break;
      }
    }
    if (blip == null) {
      final wsp = el.descendantElements.where((x) => x.name.local == 'wsp').toList();
      // Gruppen und Diagramme lassen sich nicht als einzelne Form darstellen.
      if (wsp.length != 1 || el.descendantElements.any((x) => x.name.local == 'wgp')) {
        skippedShapes++;
        return;
      }
      _shape(el, anchor, wsp.single, out);
      return;
    }
    final target = _cur.rels[_a(blip, 'embed') ?? ''];
    final raw = target == null ? null : files[target];
    if (target == null || raw == null) {
      skippedImages++;
      return;
    }
    final ext = target.split('.').last.toLowerCase();
    Uint8List data = Uint8List.fromList(raw);
    String outExt;
    if (ext == 'jpg' || ext == 'jpeg') {
      outExt = 'jpg';
    } else if (ext == 'png') {
      outExt = 'png';
    } else if (ext == 'gif' || ext == 'bmp' || ext == 'tif' || ext == 'tiff' || ext == 'webp') {
      final dec = img.decodeImage(data);
      if (dec == null) {
        skippedImages++;
        return;
      }
      data = Uint8List.fromList(img.encodePng(dec));
      outExt = 'png';
    } else {
      skippedImages++;
      return;
    }
    final extent = _c(el, 'extent');
    final w = (_num(_a(extent, 'cx')) ?? 0) / 12700;
    final h = (_num(_a(extent, 'cy')) ?? 0) / 12700;
    if (w <= 0 || h <= 0) {
      skippedImages++;
      return;
    }
    var rot = 0.0;
    for (final x in el.descendantElements) {
      if (x.name.local == 'xfrm') {
        final r = _num(_a(x, 'rot'));
        if (r != null) rot = (r / 60000) % 360;
        break;
      }
    }
    final place = _placement(anchor, w, h);
    final id = 'w${_n++}';
    images[id] = DocImage(
      data: data,
      ext: outExt,
      wPt: w,
      hPt: h,
      rot: rot,
      mode: place.mode,
      hrel: place.hrel,
      vrel: place.vrel,
      x: place.x,
      y: place.y,
    );
    out.embed(docImageEmbed, id);
  }

  ({String mode, String hrel, String vrel, double x, double y}) _placement(XmlElement? anchor, double w, double h) {
    var mode = 'inline';
    var hrel = 'margin', vrel = 'para';
    var x = 0.0, y = 0.0;
    if (anchor != null) {
      final contentW = _paper.pageW - (margins.left + margins.right) * DocLayout.ptPerCm;
      final contentH = _paper.pageH - (margins.top + margins.bottom) * DocLayout.ptPerCm;
      final ph = _c(anchor, 'positionH'), pv = _c(anchor, 'positionV');
      hrel = _a(ph, 'relativeFrom') == 'page' ? 'page' : 'margin';
      final baseW = hrel == 'page' ? _paper.pageW : contentW;
      final ha = _c(ph, 'align')?.innerText.trim();
      x = switch (ha) {
        'center' => (baseW - w) / 2,
        'right' || 'outside' => baseW - w,
        'left' || 'inside' => 0.0,
        _ => (_num(_c(ph, 'posOffset')?.innerText.trim()) ?? 0) / 12700,
      };
      final rv = _a(pv, 'relativeFrom');
      vrel = switch (rv) {
        'page' => 'page',
        'margin' || 'topMargin' || 'bottomMargin' || 'insideMargin' || 'outsideMargin' => 'margin',
        _ => 'para',
      };
      final baseH = vrel == 'page' ? _paper.pageH : contentH;
      final va = _c(pv, 'align')?.innerText.trim();
      y = switch (va) {
        'center' => (baseH - h) / 2,
        'bottom' => baseH - h,
        'top' => 0.0,
        _ => (_num(_c(pv, 'posOffset')?.innerText.trim()) ?? 0) / 12700,
      };
      mode = _c(anchor, 'wrapTopAndBottom') != null
          ? 'tb'
          : (_c(anchor, 'wrapSquare') != null || _c(anchor, 'wrapTight') != null || _c(anchor, 'wrapThrough') != null)
          ? 'wrap'
          : 'free';
    }
    return (mode: mode, hrel: hrel, vrel: vrel, x: x, y: y);
  }

  // ---------------------------------------------------------------- Formen

  /// Standardfarben eines Office-Designs, falls die Datei keines mitbringt.
  static const _officeTheme = {
    'dk1': 0xFF000000, 'lt1': 0xFFFFFFFF, 'dk2': 0xFF44546A, 'lt2': 0xFFE7E6E6,
    'accent1': 0xFF4472C4, 'accent2': 0xFFED7D31, 'accent3': 0xFFA5A5A5,
    'accent4': 0xFFFFC000, 'accent5': 0xFF5B9BD5, 'accent6': 0xFF70AD47,
  };

  int? _color(XmlElement? holder) {
    if (holder == null) return null;
    for (final c in holder.childElements) {
      final v = _a(c, 'val');
      if (c.name.local == 'srgbClr' && v != null) {
        final rgb = int.tryParse(v, radix: 16);
        return rgb == null ? null : 0xFF000000 | rgb;
      }
      if (c.name.local == 'sysClr') {
        final rgb = int.tryParse(_a(c, 'lastClr') ?? '', radix: 16);
        return rgb == null ? null : 0xFF000000 | rgb;
      }
      if (c.name.local == 'schemeClr' && v != null) {
        final name = const {'tx1': 'dk1', 'bg1': 'lt1', 'tx2': 'dk2', 'bg2': 'lt2'}[v] ?? v;
        final theme = _xml('word/theme/theme1.xml');
        if (theme != null) {
          for (final e in theme.descendantElements) {
            if (e.name.local != name) continue;
            final own = e.childElements.firstOrNull;
            if (own != null && own.name.local != 'schemeClr') return _color(e);
          }
        }
        return _officeTheme[name];
      }
    }
    return null;
  }

  void _shape(XmlElement el, XmlElement? anchor, XmlElement wsp, _Out out) {
    final extent = _c(el, 'extent');
    var w = (_num(_a(extent, 'cx')) ?? 0) / 12700;
    var h = (_num(_a(extent, 'cy')) ?? 0) / 12700;
    final spPr = _c(wsp, 'spPr');
    final xfrm = _c(spPr, 'xfrm');
    final prst = _a(_c(spPr, 'prstGeom'), 'prst');
    final ln = _c(spPr, 'ln');
    final arrowEnd = [_c(ln, 'tailEnd'), _c(ln, 'headEnd')].any((e) => e != null && (_a(e, 'type') ?? 'none') != 'none');
    final textBox = _a(_c(wsp, 'cNvSpPr'), 'txBox') == '1';
    var known = true;
    var kind = switch (prst) {
      'rect' || null => textBox ? 'textbox' : 'rect',
      'roundRect' => 'round',
      'ellipse' => 'ellipse',
      'triangle' => 'triangle',
      'diamond' => 'diamond',
      'rightArrow' => 'arrow',
      'line' || 'straightConnector1' => arrowEnd ? 'lineArrow' : 'line',
      _ => '',
    };
    if (kind.isEmpty || (prst == null && _c(spPr, 'custGeom') != null)) {
      known = false;
      kind = 'rect';
    }
    final shape = DocShape(kind: kind, flip: _a(xfrm, 'flipV') == '1' || _a(xfrm, 'flipH') == '1');
    if (shape.isLine) {
      w = math.max(w, 2);
      h = math.max(h, 2);
    }
    if (w <= 0 || h <= 0) {
      skippedShapes++;
      return;
    }
    // Füllung und Linie: eigene Angabe, sonst die der Formatvorlage (wps:style).
    final style = _c(wsp, 'style');
    int? styled(String name) {
      final ref = _c(style, name);
      return ref == null || _a(ref, 'idx') == '0' ? null : _color(ref);
    }

    shape.fill = _c(spPr, 'noFill') != null ? null : _color(_c(spPr, 'solidFill')) ?? styled('fillRef');
    shape.line = _c(ln, 'noFill') != null ? null : _color(_c(ln, 'solidFill')) ?? styled('lnRef');
    final lw = _num(_a(ln, 'w'));
    if (lw != null && lw > 0) shape.lineWidth = lw / 12700;

    final content = _c(_c(wsp, 'txbx'), 'txbxContent');
    if (content != null) {
      final lines = <String>[];
      final styles = <String>{};
      XmlElement? firstRun;
      String? align;
      for (final p in content.descendantElements.where((e) => e.name.local == 'p')) {
        align ??= _a(_c(_c(p, 'pPr'), 'jc'), 'val');
        final line = StringBuffer();
        for (final r in p.descendantElements.where((e) => e.name.local == 'r')) {
          for (final k in r.childElements) {
            if (k.name.local == 't') line.write(k.innerText);
            if (k.name.local == 'tab') line.write('\t');
            if (k.name.local == 'br') line.write('\n');
          }
          if (r.childElements.any((k) => k.name.local == 't')) {
            firstRun ??= r;
            styles.add(_c(r, 'rPr')?.toXmlString() ?? '');
          }
        }
        lines.add(line.toString());
      }
      while (lines.isNotEmpty && lines.last.isEmpty) {
        lines.removeLast();
      }
      shape.text = lines.join('\n');
      final rp = _rpr(_c(firstRun, 'rPr'));
      shape.size = rp.sz ?? 11;
      final rPr = _c(firstRun, 'rPr');
      shape.bold = _c(rPr, 'b') != null;
      shape.italic = _c(rPr, 'i') != null;
      final col = int.tryParse(_a(_c(rPr, 'color'), 'val') ?? '', radix: 16);
      if (col != null) shape.color = 0xFF000000 | col;
      shape.align = switch (align) { 'center' => 'center', 'right' || 'end' => 'right', _ => 'left' };
      if (styles.length > 1) mixedShapeText++;
    }
    if (!known) simplifiedShapes++;
    var rot = (_num(_a(xfrm, 'rot')) ?? 0) / 60000 % 360;
    final place = _placement(anchor, w, h);
    final id = 'w${_n++}';
    images[id] = DocImage(
      data: Uint8List(0),
      ext: 'shp',
      wPt: w,
      hPt: h,
      rot: rot,
      mode: place.mode,
      hrel: place.hrel,
      vrel: place.vrel,
      x: place.x,
      y: place.y,
      shape: shape,
    );
    out.embed(docImageEmbed, id);
  }
}
