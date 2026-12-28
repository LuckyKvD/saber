import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;
import 'package:saber/data/doc_changes.dart';
import 'package:saber/data/doc_export.dart';
import 'package:saber/data/doc_styles.dart';
import 'package:saber/data/doc_layout.dart';
import 'package:saber/data/documents.dart';
import 'package:saber/data/doc_shape.dart';
import 'package:saber/data/odf/odf_common.dart';
import 'package:xml/xml.dart';

/// Ergebnis eines ODT-Imports: das Dokument und Hinweise, was nicht übernommen werden konnte.
class OdtImportResult {
  OdtImportResult(this.doc, this.notes);
  final FederDoc doc;
  final List<String> notes;
}

const odtMime = 'application/vnd.oasis.opendocument.text';

// ================================================================== Import

/// Liest .odt-Dateien (OpenDocument-Text, LibreOffice/OpenOffice) in ein [FederDoc].
abstract class OdtImport {
  static OdtImportResult parse(Uint8List bytes) {
    final pkg = OdfPackage.open(bytes, kind: 'text', label: 'OpenDocument-Textdatei (.odt)');
    return _OdtReader(pkg).run();
  }
}

/// Kennzeichen der von Feder geschriebenen Vorlagennamen.
const _ownStylePrefix = 'F_';

class _St {
  String? parent;
  bool named = false;
  String? display;
  String family = '';
  final text = <String, String>{};
  final para = <String, String>{};
  final graphic = <String, String>{};
  String? listStyle;
  String? master;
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

class _OdtReader {
  _OdtReader(this.pkg);
  final OdfPackage pkg;
  final notes = <String>[];
  final images = <String, DocImage>{};
  final styles = <String, _St>{};
  final listKinds = <String, Map<int, String>>{};
  final colWidths = <String, String>{};
  _St _defPara = _St();
  var _n = 0;
  var skippedImages = 0, skippedObjects = 0, skippedToc = 0, simplifiedShapes = 0;
  var margins = const DocMargins();
  final _paper = FederDoc();
  var _inCell = false;
  int? _headingLevel;

  /// Änderungsbereiche: ID → Einfügung oder Löschung (mit dem gelöschten Inhalt).
  final _changes = <String, ({bool deleted, String value, XmlElement element})>{};

  void _loadChanges(XmlElement body) {
    for (final region in odfChildren(odfChild(body, 'tracked-changes'), 'changed-region')) {
      final id = odfAttr(region, 'id');
      if (id == null) continue;
      for (final e in region.childElements) {
        final kind = e.name.local;
        if (kind == 'format-change') {
          if (!notes.any((n) => n.startsWith('Änderungsverfolgung'))) {
            notes.add('Änderungsverfolgung: Nachverfolgte Formatänderungen wurden übernommen, als wären sie angenommen.');
          }
          continue;
        }
        if (kind != 'insertion' && kind != 'deletion') continue;
        final info = odfChild(e, 'change-info');
        final author = (odfChild(info, 'creator')?.innerText ?? '').replaceAll('\u001F', ' ');
        _changes[id] = (deleted: kind == 'deletion', value: '$author\u001F${odfChild(info, 'date')?.innerText ?? ''}', element: e);
      }
    }
  }

  /// Verarbeitet eine Änderungsmarke (`change-start`, `change-end`, `change`).
  void _changeMark(XmlElement mark, _Out out) {
    final c = _changes[odfAttr(mark, 'change-id')];
    if (c == null) return;
    switch (mark.name.local) {
      case 'change-start':
        if (!c.deleted) out.track = {docInsAttr: c.value};
      case 'change-end':
        if (!c.deleted) out.track = const {};
      case 'change':
        if (!c.deleted) return;
        final gone = _Out();
        _blocks(c.element.childElements.where((e) => e.name.local != 'change-info'), gone, 0, null);
        // Der letzte Zeilenumbruch gehört zum umgebenden Absatz, nicht zum Gelöschten.
        if (gone.ops.isNotEmpty && gone.ops.last['insert'] == '\n') gone.ops.removeLast();
        for (final op in gone.ops) {
          out.ops.add({
            ...op,
            'attributes': {...?op['attributes'] as Map?, docDelAttr: c.value},
          });
        }
    }
  }

  OdtImportResult run() {
    final content = pkg.xml('content.xml');
    if (content == null) throw OdfException('content.xml ist nicht lesbar.');
    final stylesRoot = pkg.xml('styles.xml');
    _loadStyles(stylesRoot);
    _loadStyles(content);
    _loadMargins(stylesRoot, content);

    final body = odfChild(odfChild(content, 'body'), 'text');
    if (body == null) throw OdfException('Das Dokument hat keinen Text.');
    _loadChanges(body);
    final out = _Out();
    _blocks(body.childElements, out, 0, null);
    out.track = const {};
    if (!out.endsInNewline || out.ops.isEmpty) out.endPara(const {});
    final tracked = odfChild(body, 'tracked-changes');

    final hf = _headerFooter(stylesRoot);
    if (skippedImages > 0) notes.add('$skippedImages Bild(er) ließen sich nicht übernehmen.');
    if (skippedObjects > 0) notes.add('$skippedObjects eingebettete(s) Objekt(e) (Formeln, Diagramme, Zeichnungen) wurden ausgelassen.');
    if (simplifiedShapes > 0) notes.add('$simplifiedShapes Form(en) mit unbekanntem Umriss wurden als Rechteck übernommen.');
    if (skippedToc > 0) notes.add('Verzeichnisse wurden als normaler Text übernommen.');
    final doc = FederDoc(
      delta: out.ops,
      margins: margins,
      header: hf.header,
      headerFirst: hf.headerFirst,
      footer: hf.footer,
      footerFirst: hf.footerFirst,
      firstDiff: hf.firstDiff,
      images: images,
    )
      ..setPage(_paper.pageW, _paper.pageH)
      ..trackChanges = tracked != null && odfAttr(tracked, 'track-changes') != 'false'
      ..styles = _docStyles()
      ..columns = columns
      ..colGap = colGap
      ..colSpan = colSpan;
    return OdtImportResult(doc, notes);
  }

  // ---------------------------------------------------------------- Stile

  final _sectionColumns = <String, XmlElement>{};

  void _loadStyles(XmlElement? root) {
    if (root == null) return;
    for (final grp in root.childElements) {
      final g = grp.name.local;
      if (g == 'styles' || g == 'automatic-styles') {
        for (final s in grp.childElements) {
          final n = s.name.local;
          if (n == 'style') {
            final name = odfAttr(s, 'name');
            if (name == null) continue;
            final cols = odfChild(odfChild(s, 'section-properties'), 'columns');
            if (cols != null) _sectionColumns[name] = cols;
            final st = _St()
              ..parent = odfAttr(s, 'parent-style-name')
              ..named = g == 'styles'
              ..display = odfAttr(s, 'display-name')
              ..family = odfAttr(s, 'family') ?? ''
              ..listStyle = odfAttr(s, 'list-style-name')
              ..master = odfAttr(s, 'master-page-name');
            for (final p in odfChildren(s, 'text-properties')) {
              for (final a in p.attributes) {
                st.text[a.name.local] = a.value;
              }
            }
            for (final p in odfChildren(s, 'paragraph-properties')) {
              for (final a in p.attributes) {
                st.para[a.name.local] = a.value;
              }
            }
            for (final p in odfChildren(s, 'graphic-properties')) {
              for (final a in p.attributes) {
                st.graphic[a.name.local] = a.value;
              }
            }
            styles['${st.family}:$name'] = st;
            final cw = odfAttr(odfChild(s, 'table-column-properties'), 'column-width');
            if (cw != null) colWidths[name] = cw;
          } else if (n == 'default-style' && odfAttr(s, 'family') == 'paragraph') {
            final st = _St()..family = 'paragraph';
            for (final p in odfChildren(s, 'text-properties')) {
              for (final a in p.attributes) {
                st.text[a.name.local] = a.value;
              }
            }
            for (final p in odfChildren(s, 'paragraph-properties')) {
              for (final a in p.attributes) {
                st.para[a.name.local] = a.value;
              }
            }
            _defPara = st;
          } else if (n == 'list-style') {
            final name = odfAttr(s, 'name');
            if (name == null) continue;
            final levels = <int, String>{};
            for (final l in s.childElements) {
              final lvl = int.tryParse(odfAttr(l, 'level') ?? '');
              if (lvl == null) continue;
              levels[lvl] = l.name.local == 'list-level-style-number' ? 'ordered' : 'bullet';
            }
            listKinds[name] = levels;
          }
        }
      }
    }
  }

  /// Gesammelte Eigenschaften einer Formatvorlage samt ihrer Eltern (Kind überschreibt).
  (Map<String, String>, Map<String, String>) _props(String family, String? name) {
    final text = <String, String>{};
    final para = <String, String>{};
    final chain = <_St>[];
    var cur = name;
    var guard = 0;
    while (cur != null && guard++ < 20) {
      final st = styles['$family:$cur'];
      if (st == null) break;
      chain.insert(0, st);
      cur = st.parent;
    }
    if (family == 'paragraph') {
      text.addAll(_defPara.text);
      para.addAll(_defPara.para);
    }
    for (final st in chain) {
      text.addAll(st.text);
      para.addAll(st.para);
    }
    return (text, para);
  }

  int columns = 1, colSpan = 0;
  double colGap = 1.25;

  void _readColumns(XmlElement? cols) {
    final n = (int.tryParse(odfAttr(cols, 'column-count') ?? '') ?? 1).clamp(1, 3);
    if (n < 2) return;
    columns = n;
    var gap = odfCm(odfAttr(cols, 'column-gap'));
    final col = odfChild(cols, 'column');
    if (gap == null && col != null) gap = (odfCm(odfAttr(col, 'end-indent')) ?? 0) * 2;
    colGap = (gap ?? 1.25).clamp(0.2, 4.0).toDouble();
  }

  void _loadMargins(XmlElement? stylesRoot, XmlElement content) {
    XmlElement? pl;
    for (final root in [stylesRoot, content]) {
      final auto = odfChild(root, 'automatic-styles');
      for (final e in odfChildren(auto, 'page-layout')) {
        pl = e;
        break;
      }
      if (pl != null) break;
    }
    final pp = odfChild(pl, 'page-layout-properties');
    if (pp == null) return;
    _readColumns(odfChild(pp, 'columns'));
    double cm(String n, double d) => (odfCm(odfAttr(pp, n)) ?? d).clamp(0.3, 8.0).toDouble();
    margins = DocMargins(
      top: cm('margin-top', 2.5),
      bottom: cm('margin-bottom', 2.0),
      left: cm('margin-left', 2.5),
      right: cm('margin-right', 2.0),
    );
    final w = odfCm(odfAttr(pp, 'page-width')), h = odfCm(odfAttr(pp, 'page-height'));
    if (w != null && h != null) _paper.setPage(w / 2.54 * 72, h / 2.54 * 72);
  }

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

  /// Quill-Attribute aus den Texteigenschaften. [heading]: Fett und Größe der Überschrift nicht übernehmen.
  Map<String, dynamic> _textAttrs(Map<String, String> t, {bool heading = false, double? headerSize}) {
    final a = <String, dynamic>{};
    final w = t['font-weight'];
    if (!heading && w != null && (w == 'bold' || (int.tryParse(w) ?? 0) >= 600)) a['bold'] = true;
    final fs = t['font-style'];
    if (fs == 'italic' || fs == 'oblique') a['italic'] = true;
    final u = t['text-underline-style'];
    if (u != null && u != 'none') a['underline'] = true;
    final s = t['text-line-through-style'];
    if (s != null && s != 'none') a['strike'] = true;
    final sz = odfPt(t['font-size']);
    final skipSize = heading && (headerSize == null || (sz != null && (sz - headerSize).abs() < 0.01));
    if (!skipSize && sz != null && (sz - 11).abs() > 0.01) {
      a['size'] = sz == sz.roundToDouble() ? '${sz.round()}' : sz.toStringAsFixed(1);
    }
    final f = _fontFor(t['font-name'] ?? t['font-family']);
    if (f != null && f != 'LiberationSans') a['font'] = f;
    final c = odfColor(t['color']);
    if (c != null && c != '#000000') a['color'] = c;
    final bg = odfColor(t['background-color']);
    if (bg != null) a['background'] = bg;
    final pos = t['text-position'];
    if (pos != null) {
      final first = pos.trim().split(RegExp(r'\s+')).first;
      if (first == 'super') {
        a['script'] = 'super';
      } else if (first == 'sub') {
        a['script'] = 'sub';
      } else {
        final v = double.tryParse(first.replaceAll('%', ''));
        if (v != null && v > 0) a['script'] = 'super';
        if (v != null && v < 0) a['script'] = 'sub';
      }
    }
    return a;
  }

  // -------------------------------------------------------------- Blöcke

  void _blocks(Iterable<XmlElement> els, _Out out, int listDepth, String? listStyle) {
    for (final e in els) {
      switch (e.name.local) {
        case 'p':
          _para(e, out, listDepth: listDepth, listStyle: listStyle);
        case 'h':
          _para(e, out, heading: int.tryParse(odfAttr(e, 'outline-level') ?? '') ?? 1, listDepth: listDepth, listStyle: listStyle);
        case 'list':
          _list(e, out, listDepth + 1, odfAttr(e, 'style-name') ?? listStyle);
        case 'table':
          if (!_inCell) _table(e, out);
        case 'section':
          // Mehrspaltiger Bereich: davor Stehendes geht über die ganze Breite.
          final cols = _sectionColumns[odfAttr(e, 'style-name')];
          if (cols != null && columns == 1) {
            var count = 0;
            for (final op in out.ops) {
              final data = op is Map ? op['insert'] : null;
              if (data is String) count += '\n'.allMatches(data).length;
            }
            _readColumns(cols);
            if (columns > 1) colSpan = count;
          }
          _blocks(e.childElements, out, listDepth, listStyle);
        case 'change-start' || 'change-end' || 'change':
          _changeMark(e, out);
        case 'table-of-content' || 'alphabetical-index' || 'illustration-index' || 'table-index' || 'user-index' || 'bibliography':
          skippedToc++;
          final src = odfChild(e, 'index-body');
          if (src != null) {
            _blocks(src.childElements.where((x) => x.name.local != 'index-title'), out, listDepth, listStyle);
            final t = odfChild(src, 'index-title');
            if (t != null) _blocks(t.childElements, out, listDepth, listStyle);
          }
        default:
          break;
      }
    }
  }

  void _list(XmlElement l, _Out out, int depth, String? style) {
    for (final item in l.childElements) {
      final n = item.name.local;
      if (n == 'list-item' || n == 'list-header') {
        _blocks(item.childElements, out, depth, style);
      }
    }
  }

  void _para(XmlElement p, _Out out, {int? heading, int listDepth = 0, String? listStyle}) {
    final styleName = odfAttr(p, 'style-name');
    final (pt, pp) = _props('paragraph', styleName);
    final base = _textAttrs(pt, heading: heading != null);
    final attrs = <String, dynamic>{};
    if (heading != null) attrs['header'] = heading.clamp(1, 3);
    final align = switch (pp['text-align']) {
      'center' => 'center',
      'end' || 'right' => 'right',
      'justify' => 'justify',
      _ => null,
    };
    if (align != null) attrs['align'] = align;
    final lh = pp['line-height'];
    if (lh != null && lh.endsWith('%')) {
      final v = double.tryParse(lh.substring(0, lh.length - 1));
      if (v != null && (v - 115).abs() > 1) attrs['line-height'] = double.parse((v / 100).toStringAsFixed(2));
    }
    if (listDepth > 0) {
      final kinds = listStyle == null ? null : listKinds[listStyle];
      attrs['list'] = kinds?[listDepth] ?? kinds?[1] ?? 'bullet';
      if (listDepth > 1) attrs['indent'] = listDepth - 1;
    } else {
      final ml = odfCm(pp['margin-left']);
      if (ml != null && ml > 0.6) attrs['indent'] = (ml / DocDefaults.indentCm).round().clamp(1, 8);
    }
    final emptyPara = p.descendantElements.isEmpty && p.innerText.trim().isEmpty;
    if (emptyPara && (pp['break-before'] == 'page' || pp['break-after'] == 'page')) {
      // Leerer Absatz nur für den Seitenumbruch
      if (!out.endsInNewline) out.endPara(const {});
      out.embed(docBreakEmbed, '1');
      out.endPara(const {});
      return;
    }
    if (pp['break-before'] == 'page') {
      if (!out.endsInNewline) out.endPara(const {});
      out.embed(docBreakEmbed, '1');
      out.endPara(const {});
    }
    _headingLevel = heading;
    final named = heading == null ? _namedStyle(styleName) : null;
    if (named != null) {
      attrs[docStyleAttr] = named;
      _usedStyles.add(named);
    }
    _inline(p.children, out, base, attrs);
    _headingLevel = null;
    out.endPara(attrs);
    if (pp['break-after'] == 'page') {
      out.embed(docBreakEmbed, '1');
      out.endPara(const {});
    }
  }

  final _usedStyles = <String>{};

  /// Die benannte Vorlage hinter [name] (ohne Standard, Überschriften, Verzeichnisse).
  String? _namedStyle(String? name) {
    var n = name;
    for (var i = 0; n != null && i < 12; i++) {
      final st = styles['paragraph:$n'];
      if (st == null) return null;
      if (st.named) return _plainStyle.hasMatch(n) ? null : n;
      n = st.parent;
    }
    return null;
  }

  static final _plainStyle = RegExp(r'^(Standard|Heading|Title_|Footnote|Header|Footer|Contents|Index|Table_20_Contents|Table_20_Heading)', caseSensitive: false);

  /// Die Vorlagen für das Feder-Dokument: benutzte und selbst angelegte.
  Map<String, DocStyle> _docStyles() {
    final out = <String, DocStyle>{};
    for (final e in styles.entries) {
      if (!e.key.startsWith('paragraph:') || !e.value.named) continue;
      final id = e.key.substring('paragraph:'.length);
      if (_plainStyle.hasMatch(id)) continue;
      // Mitgelieferte, unbenutzte Vorlagen der Schreibprogramme weglassen.
      if (!_usedStyles.contains(id) && !id.startsWith(_ownStylePrefix)) continue;
      final (pt, pp) = _props('paragraph', id);
      final lh = pp['line-height'];
      final v = lh != null && lh.endsWith('%') ? double.tryParse(lh.substring(0, lh.length - 1)) : null;
      final align = switch (pp['text-align']) {
        'center' => 'center',
        'end' || 'right' => 'right',
        'justify' => 'justify',
        _ => null,
      };
      out[id] = DocStyle(
        e.value.display ?? id.replaceAll('_20_', ' '),
        text: _textAttrs(pt),
        block: {
          'align': ?align,
          if (v != null && (v - 115).abs() > 1) 'line-height': double.parse((v / 100).toStringAsFixed(2)),
        },
      );
    }
    return out;
  }

  void _inline(Iterable<XmlNode> nodes, _Out out, Map<String, dynamic> base, Map<String, dynamic> blockAttrs) {
    for (final n in nodes) {
      if (n is XmlText) {
        out.text(n.value.replaceAll(RegExp(r'[\r\n\t]+'), ' '), base);
        continue;
      }
      if (n is! XmlElement) continue;
      switch (n.name.local) {
        case 'span' || 'a' || 'meta' || 'bookmark-ref' || 'reference-ref' || 'ruby' || 'ruby-base':
          final (tp, _) = _props('text', odfAttr(n, 'style-name'));
          final hl = _headingLevel;
          final a = {...base, ..._textAttrs(tp, heading: hl != null, headerSize: hl == null ? null : DocDefaults.headerSizes[hl.clamp(1, 3)])};
          if (tp['font-weight'] == 'normal') a.remove('bold');
          if (tp['font-style'] == 'normal') a.remove('italic');
          if (tp['text-underline-style'] == 'none') a.remove('underline');
          if (tp['text-line-through-style'] == 'none') a.remove('strike');
          if (odfColor(tp['color']) == '#000000') a.remove('color');
          _inline(n.children, out, a, blockAttrs);
        case 's':
          out.text(' ' * (int.tryParse(odfAttr(n, 'c') ?? '') ?? 1), base);
        case 'tab':
          out.text('\t', base);
        case 'line-break':
          if (blockAttrs.containsKey('list') || blockAttrs.containsKey('header')) {
            out.text(' ', base);
          } else {
            out.endPara(blockAttrs);
          }
        case 'page-number':
          out.text('{Seite}', base);
        case 'page-count':
          out.text('{Seiten}', base);
        case 'date' || 'print-time' || 'creation-date':
          out.text('{Tagesdatum}', base);
        case 'note':
          final body = odfChild(n, 'note-body');
          final txt = body == null ? '' : body.descendants.whereType<XmlText>().map((t) => t.value).join(' ').replaceAll(RegExp(r'\s+'), ' ').trim();
          if (txt.isNotEmpty) out.embed(docFootnoteEmbed, txt);
        case 'annotation':
          final note = [for (final x in n.childElements) if (x.name.local == 'p') x.descendants.whereType<XmlText>().map((t) => t.value).join()].join('\n').trim();
          if (note.isNotEmpty) out.embed(docCommentEmbed, docCommentValue(odfChild(n, 'creator')?.innerText ?? '', note));
        case 'frame':
          _frame(n, out);
        case 'rect' || 'ellipse' || 'circle' || 'line' || 'polygon' || 'custom-shape':
          _shape(n, out);
        case 'change-start' || 'change-end' || 'change':
          _changeMark(n, out);
        case 'soft-page-break' || 'bookmark' || 'bookmark-start' || 'bookmark-end' || 'annotation-end' || 'tracked-changes':
          break;
        default:
          // unbekanntes Textelement (z. B. Datumsfeld, Verweis): Text darin übernehmen
          _inline(n.children, out, base, blockAttrs);
      }
    }
  }

  // --------------------------------------------------------------- Bilder

  Map<String, String> _graphicProps(String? name) {
    final out = <String, String>{};
    final chain = <_St>[];
    var cur = name;
    var guard = 0;
    while (cur != null && guard++ < 20) {
      final st = styles['graphic:$cur'];
      if (st == null) break;
      chain.insert(0, st);
      cur = st.parent;
    }
    for (final st in chain) {
      out.addAll(st.graphic);
    }
    return out;
  }

  static int? _rgb(String? s) {
    if (s == null || !s.startsWith('#') || s.length != 7) return null;
    final v = int.tryParse(s.substring(1), radix: 16);
    return v == null ? null : 0xFF000000 | v;
  }

  /// Text und Schrift eines Textfelds oder einer Form (einheitlich nach dem ersten Abschnitt).
  void _shapeText(XmlElement holder, DocShape shape) {
    final lines = <String>[];
    var styled = false;
    for (final p in holder.descendantElements.where((e) => e.name.local == 'p')) {
      final (pt, pp) = _props('paragraph', odfAttr(p, 'style-name'));
      final line = StringBuffer();
      void walk(XmlNode n, Map<String, String> props) {
        if (n is XmlText) {
          if (n.value.trim().isEmpty && n.value.contains('\n')) return;
          if (!styled && n.value.isNotEmpty) {
            styled = true;
            shape.size = odfPt(props['font-size']) ?? 11;
            shape.color = _rgb(props['color']) ?? 0xFF000000;
            shape.bold = props['font-weight'] == 'bold';
            shape.italic = props['font-style'] == 'italic';
            shape.align = switch (pp['text-align']) { 'center' => 'center', 'end' || 'right' => 'right', _ => 'left' };
          }
          line.write(n.value);
          return;
        }
        if (n is! XmlElement) return;
        switch (n.name.local) {
          case 's':
            line.write(' ' * (int.tryParse(odfAttr(n, 'c') ?? '') ?? 1).clamp(1, 1000));
          case 'tab':
            line.write('\t');
          case 'line-break':
            line.write('\n');
          default:
            final own = n.name.local == 'span' ? {...props, ..._props('text', odfAttr(n, 'style-name')).$1} : props;
            for (final c in n.children) {
              walk(c, own);
            }
        }
      }

      for (final c in p.children) {
        walk(c, pt);
      }
      lines.add(line.toString());
    }
    while (lines.isNotEmpty && lines.last.isEmpty) {
      lines.removeLast();
    }
    shape.text = lines.join('\n');
  }

  void _shape(XmlElement el, _Out out) {
    final local = el.name.local;
    final name = odfAttr(el, 'name') ?? '';
    var kind = switch (local) {
      'rect' => (odfPt(odfAttr(el, 'corner-radius')) ?? 0) > 0 ? 'round' : 'rect',
      'ellipse' || 'circle' => 'ellipse',
      'line' => 'line',
      'polygon' => name.startsWith('Feder-') ? name.split('-')[1] : '',
      'custom-shape' => switch (odfAttr(odfChild(el, 'enhanced-geometry'), 'type')) {
        'rectangle' => 'rect',
        'round-rectangle' => 'round',
        'ellipse' => 'ellipse',
        'isosceles-triangle' => 'triangle',
        'diamond' => 'diamond',
        'right-arrow' => 'arrow',
        _ => '',
      },
      _ => '',
    };
    if (!DocShape.kinds.containsKey(kind)) {
      kind = 'rect';
      simplifiedShapes++;
    }
    final gp = _graphicProps(odfAttr(el, 'style-name'));
    final shape = DocShape(
      kind: kind,
      fill: gp['fill'] == 'solid' ? _rgb(gp['fill-color']) : null,
      line: gp['stroke'] == 'none' ? null : _rgb(gp['stroke-color']) ?? 0xFF000000,
    );
    final sw = odfPt(gp['stroke-width']);
    if (sw != null && sw > 0) shape.lineWidth = sw;
    var w = odfPt(odfAttr(el, 'width')) ?? 0;
    var h = odfPt(odfAttr(el, 'height')) ?? 0;
    if (local == 'line') {
      final x1 = odfPt(odfAttr(el, 'x1')) ?? 0, x2 = odfPt(odfAttr(el, 'x2')) ?? 0;
      final y1 = odfPt(odfAttr(el, 'y1')) ?? 0, y2 = odfPt(odfAttr(el, 'y2')) ?? 0;
      w = math.max((x2 - x1).abs(), 2);
      h = math.max((y2 - y1).abs(), 2);
      shape.flip = (x2 - x1) * (y2 - y1) < 0;
      if ((gp['marker-end'] ?? '').isNotEmpty || (gp['marker-start'] ?? '').isNotEmpty) shape.kind = 'lineArrow';
    }
    if (w <= 0 || h <= 0) {
      skippedObjects++;
      return;
    }
    _shapeText(el, shape);
    _addShape(shape, w, h, out);
  }

  void _addShape(DocShape shape, double w, double h, _Out out) {
    final id = 'o${_n++}';
    images[id] = DocImage(data: Uint8List(0), ext: 'shp', wPt: w, hPt: h, shape: shape);
    out.embed(docImageEmbed, id);
  }

  void _frame(XmlElement f, _Out out) {
    final image = odfChild(f, 'image');
    final box = odfChild(f, 'text-box');
    if (image == null && box != null) {
      final gp = _graphicProps(odfAttr(f, 'style-name'));
      final shape = DocShape(
        fill: gp['fill'] == 'solid' ? _rgb(gp['fill-color']) : null,
        line: gp['stroke'] == 'solid' || gp['stroke'] == 'dash' ? _rgb(gp['stroke-color']) ?? 0xFF000000 : null,
      );
      final sw = odfPt(gp['stroke-width']);
      if (sw != null && sw > 0) shape.lineWidth = sw;
      _shapeText(box, shape);
      final w = odfPt(odfAttr(f, 'width')) ?? 0;
      final h = odfPt(odfAttr(f, 'height')) ?? odfPt(odfAttr(box, 'min-height')) ?? 0;
      if (w <= 0) {
        skippedObjects++;
        return;
      }
      _addShape(shape, w, h > 0 ? h : (shape.text.split('\n').length * shape.size * 1.2 + 10), out);
      return;
    }
    if (image == null) {
      skippedObjects++;
      return;
    }
    final href = odfAttr(image, 'href');
    final raw = href == null ? null : pkg.files[href.replaceFirst(RegExp(r'^\./'), '')];
    if (href == null || raw == null) {
      skippedImages++;
      return;
    }
    final ext = href.split('.').last.toLowerCase();
    var data = Uint8List.fromList(raw);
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
    final w = odfPt(odfAttr(f, 'width')) ?? 0;
    final h = odfPt(odfAttr(f, 'height')) ?? 0;
    if (w <= 0 || h <= 0) {
      skippedImages++;
      return;
    }
    final id = 'o${_n++}';
    images[id] = DocImage(data: data, ext: outExt, wPt: w, hPt: h);
    out.embed(docImageEmbed, id);
  }

  // ------------------------------------------------------------ Tabellen

  void _table(XmlElement t, _Out out) {
    final id = 't${_n++}';
    final cols = <double>[];
    void readCols(XmlElement parent) {
      for (final c in parent.childElements) {
        final n = c.name.local;
        if (n == 'table-column') {
          final rep = int.tryParse(odfAttr(c, 'number-columns-repeated') ?? '') ?? 1;
          final w = odfPt(colWidths[odfAttr(c, 'style-name')]) ?? 100.0;
          for (var i = 0; i < math.min(rep, 100); i++) {
            cols.add(w);
          }
        } else if (n == 'table-columns' || n == 'table-header-columns') {
          readCols(c);
        }
      }
    }

    readCols(t);
    final rows = <(XmlElement, bool)>[];
    void readRows(XmlElement parent, bool header) {
      for (final r in parent.childElements) {
        final n = r.name.local;
        if (n == 'table-row') {
          final rep = int.tryParse(odfAttr(r, 'number-rows-repeated') ?? '') ?? 1;
          for (var i = 0; i < math.min(rep, 50); i++) {
            rows.add((r, header));
          }
        } else if (n == 'table-header-rows') {
          readRows(r, true);
        } else if (n == 'table-row-group' || n == 'table-rows') {
          readRows(r, header);
        }
      }
    }

    readRows(t, false);
    var first = true;
    for (final (tr, header) in rows) {
      final widths = <double>[];
      final cells = <List<dynamic>>[];
      var gi = 0;
      for (final tc in tr.childElements) {
        final n = tc.name.local;
        if (n != 'table-cell' && n != 'covered-table-cell') continue;
        final rep = math.min(int.tryParse(odfAttr(tc, 'number-columns-repeated') ?? '') ?? 1, 50);
        if (n == 'covered-table-cell') {
          gi += rep;
          continue;
        }
        final span = math.max(1, int.tryParse(odfAttr(tc, 'number-columns-spanned') ?? '') ?? 1);
        for (var r = 0; r < rep; r++) {
          var w = 0.0;
          for (var k = gi; k < gi + span; k++) {
            w += k < cols.length ? cols[k] : 100.0;
          }
          gi += span;
          final co = _Out()..track = out.track;
          final was = _inCell;
          _inCell = true;
          _blocks(tc.childElements, co, 0, null);
          _inCell = was;
          widths.add(w);
          final plain = co.ops.every((o) => o['insert'] is String && (o['insert'] as String).trim().isEmpty);
          if (plain || co.ops.isEmpty) {
            cells.add(<dynamic>[]);
          } else {
            if (!co.endsInNewline) co.endPara(const {});
            cells.add(co.ops);
          }
        }
      }
      if (cells.isEmpty) continue;
      final sum = widths.fold<double>(0, (a, b) => a + b);
      final row = DocTableRow(
        table: id,
        widths: [for (final w in widths) sum > 0 ? w / sum : 1.0 / widths.length],
        cells: cells,
        header: header && first,
      );
      first = false;
      out.embed(docRowEmbed, row.encode());
      out.endPara(const {});
    }
  }

  // ------------------------------------------------------ Kopf-/Fußzeile

  ({List<dynamic> header, List<dynamic> headerFirst, List<dynamic> footer, List<dynamic> footerFirst, bool firstDiff}) _headerFooter(
    XmlElement? stylesRoot,
  ) {
    List<dynamic> read(XmlElement? e) {
      if (e == null) return const [];
      final o = _Out();
      _blocks(e.childElements, o, 0, null);
      if (o.ops.every((x) => x['insert'] is String && (x['insert'] as String).trim().isEmpty)) return const [];
      return o.ops;
    }

    final masters = odfChild(stylesRoot, 'master-styles');
    final mp = odfChildren(masters, 'master-page').firstOrNull;
    final header = read(odfChild(mp, 'header'));
    final footer = read(odfChild(mp, 'footer'));
    final hFirst = read(odfChild(mp, 'header-first'));
    final fFirst = read(odfChild(mp, 'footer-first'));
    final firstDiff = hFirst.isNotEmpty || fFirst.isNotEmpty;
    return (header: header, headerFirst: hFirst, footer: footer, footerFirst: fFirst, firstDiff: firstDiff);
  }
}

// ================================================================== Export

class _Ctx {
  _Ctx(this.images);
  final Map<String, DocImage> images;
  final textStyles = <String, String>{};
  final paraStyles = <(String, String), String>{};
  final media = <String, String>{};
  final footnotes = <String>[];
  var tables = 0;
  var shapes = 0;

  /// Änderungsbereiche für `text:tracked-changes`.
  final changes = <String>[];

  String change(String value, {String? deleted}) {
    final id = 'ct${changes.length + 1}';
    final c = docChange(value);
    final info = '<office:change-info><dc:creator>${odfText(c.author)}</dc:creator>'
        '<dc:date>${odfText(c.date.isEmpty ? '1970-01-01T00:00:00' : c.date.replaceAll('Z', ''))}</dc:date></office:change-info>';
    changes.add(
      '<text:changed-region xml:id="$id" text:id="$id">'
      '${deleted == null ? '<text:insertion>$info</text:insertion>' : '<text:deletion>$info$deleted</text:deletion>'}'
      '</text:changed-region>',
    );
    return id;
  }
  final tableStyles = StringBuffer();

  String textStyle(String props) => textStyles.putIfAbsent(props, () => 'T${textStyles.length + 1}');
  String paraStyle(String key, [String parent = 'Standard']) =>
      paraStyles.putIfAbsent((key, parent), () => 'P${paraStyles.length + 1}');
  Map<String, DocStyle> styles = const {};

  /// XML-Name einer Vorlage; eigene tragen ein Präfix, damit sie beim Lesen erhalten bleiben.
  String styleName(String id) {
    final safe = id.replaceAll(RegExp('[^A-Za-z0-9_]'), '_');
    return safe.startsWith(_ownStylePrefix) ? safe : '$_ownStylePrefix$safe';
  }

  String mediaName(String imageId) {
    final meta = images[imageId]!;
    return media.putIfAbsent(imageId, () => 'Pictures/img${media.length + 1}.${meta.ext == 'png' ? 'png' : 'jpg'}');
  }
}

/// Schreibt .odt-Dateien (OpenDocument-Text) für LibreOffice, OpenOffice, Word u. a.
abstract class OdtExport {
  static String _hex(int argb) => '#${(argb & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';

  static String _textProps(DocPara para, DocRun run, [DocStyle? style]) {
    final font = DocDefaults.fonts[run.font ?? DocDefaults.defaultFont] ?? 'Arial';
    final headerSize = para.header == null ? null : DocDefaults.headerSizes[para.header];
    final size = run.size ?? headerSize ?? DocDefaults.fontSize;
    final bold = run.bold || para.header != null;
    final b = StringBuffer('fo:font-family="$font" style:font-name="$font" fo:font-size="${_n(size)}pt"');
    if (bold) b.write(' fo:font-weight="bold"');
    if (run.italic) b.write(' fo:font-style="italic"');
    if (run.underline) b.write(' style:text-underline-style="solid" style:text-underline-width="auto" style:text-underline-color="font-color"');
    if (run.strike) b.write(' style:text-line-through-style="solid"');
    if (run.color != null) b.write(' fo:color="${_hex(run.color!)}"');
    if (run.bg != null) b.write(' fo:background-color="${_hex(run.bg!)}"');
    if (run.script != null) b.write(' style:text-position="${run.script == 'sub' ? 'sub 58%' : 'super 58%'}"');
    var out = b.toString();
    if (style == null) return out;
    // Wie bei Word: Was die Vorlage sagt, nicht wiederholen; Abweichendes ausschalten.
    final t = style.text;
    if (t['bold'] == true) out = bold ? out.replaceFirst(' fo:font-weight="bold"', '') : '$out fo:font-weight="normal"';
    if (t['italic'] == true) out = run.italic ? out.replaceFirst(' fo:font-style="italic"', '') : '$out fo:font-style="normal"';
    if (t['underline'] == true) {
      out = run.underline
          ? out.replaceFirst(RegExp(' style:text-underline-style="solid"[^/]*font-color"'), '')
          : '$out style:text-underline-style="none"';
    }
    if (t['strike'] == true) {
      out = run.strike ? out.replaceFirst(' style:text-line-through-style="solid"', '') : '$out style:text-line-through-style="none"';
    }
    if (t['font'] != null && t['font'] == run.font) out = out.replaceFirst('fo:font-family="$font" style:font-name="$font" ', '');
    if (t['size'] != null && double.tryParse('${t['size']}') == run.size) out = out.replaceFirst('fo:font-size="${_n(size)}pt"', '');
    if (t['color'] != null) {
      if (run.color == null) {
        out = '$out fo:color="#000000"';
      } else if (run.color == parseDocColor(t['color'])) {
        out = out.replaceFirst(' fo:color="${_hex(run.color!)}"', '');
      }
    }
    return out.trim();
  }

  /// Die benannten Absatzvorlagen für `styles.xml`.
  static String _namedStyles(_Ctx ctx) {
    final out = StringBuffer();
    for (final e in ctx.styles.entries) {
      final sample = parseDelta([
        {'insert': 'x', 'attributes': e.value.text},
        {'insert': '\n', 'attributes': e.value.block},
      ]).first;
      final align = switch (sample.align) {
        'center' => 'center',
        'right' => 'end',
        'justify' => 'justify',
        _ => null,
      };
      final lh = sample.lineHeight;
      out.write(
        '<style:style style:name="${_xml(ctx.styleName(e.key))}" style:display-name="${_xml(e.value.name)}" style:family="paragraph" style:parent-style-name="Standard">'
        '<style:paragraph-properties${align == null ? '' : ' fo:text-align="$align"'}${lh == null ? '' : ' fo:line-height="${(lh * 100).round()}%"'}/>'
        '<style:text-properties ${_textProps(sample, sample.runs.first)}/></style:style>',
      );
    }
    return out.toString();
  }

  static String _xml(String s) => s.replaceAll('&', '&amp;').replaceAll('<', '&lt;').replaceAll('>', '&gt;').replaceAll('"', '&quot;');

  static String _n(double v) => v == v.roundToDouble() ? '${v.round()}' : v.toStringAsFixed(2);

  static String _paraKey(DocPara p, {bool tight = false, bool listItem = false, DocStyle? style}) {
    final b = StringBuffer();
    final align = switch (p.align) {
      'center' => 'center',
      'right' => 'end',
      'justify' => 'justify',
      _ => 'start',
    };
    if (style == null || style.block['align'] != p.align) b.write('fo:text-align="$align"');
    final lh = ((p.lineHeight ?? 1.15) * 100).round();
    if (style == null || style.block['line-height'] != p.lineHeight) b.write(' fo:line-height="$lh%"');
    b.write(tight ? ' fo:margin-top="0cm" fo:margin-bottom="0cm"' : ' fo:margin-top="0cm" fo:margin-bottom="0.21cm"');
    if (!listItem && p.indent > 0) b.write(' fo:margin-left="${_n(p.indent * DocDefaults.indentCm)}cm"');
    return b.toString();
  }

  static String _runXml(_Ctx ctx, DocPara para, DocRun run, {String? textOverride, DocStyle? style}) {
    final text = textOverride ?? run.text;
    if (text.isEmpty) return '';
    final st = ctx.textStyle(_textProps(para, run, style));
    return '<text:span text:style-name="$st">${_withTokens(text)}</text:span>';
  }

  static final _token = RegExp(r'\{(Seiten|Seite|Tagesdatum)\}');

  /// Text, in dem die Platzhalter `{Seite}`, `{Seiten}`, `{Tagesdatum}` zu ODF-Feldern werden.
  static String _withTokens(String s) {
    final b = StringBuffer();
    var pos = 0;
    for (final m in _token.allMatches(s)) {
      b.write(odfText(s.substring(pos, m.start)));
      b.write(switch (m.group(1)) {
        'Seite' => '<text:page-number text:select-page="current">1</text:page-number>',
        'Seiten' => '<text:page-count>1</text:page-count>',
        _ => '<text:date text:fixed="false">${_today()}</text:date>',
      });
      pos = m.end;
    }
    b.write(odfText(s.substring(pos)));
    return b.toString();
  }

  static String _today() {
    final t = DateTime.now();
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(t.day)}.${two(t.month)}.${t.year}';
  }

  static String _frame(_Ctx ctx, String id, double maxW) {
    final meta = ctx.images[id];
    if (meta == null || meta.rows != null) return '';
    final w = math.min(meta.wPt, maxW);
    final h = meta.hPt * (w / meta.wPt);
    if (meta.shape != null) return _shapeXml(ctx, meta.shape!, w, h);
    final name = ctx.mediaName(id);
    return '<draw:frame draw:style-name="fr1" draw:name="Bild${ctx.media.length}" text:anchor-type="as-char" svg:width="${_n(w)}pt" svg:height="${_n(h)}pt">'
        '<draw:image xlink:href="$name" xlink:type="simple" xlink:show="embed" xlink:actuate="onLoad"/></draw:frame>';
  }

  static String _shapeXml(_Ctx ctx, DocShape s, double w, double h) {
    String clr(int c) => '#${(c & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';
    final n = ++ctx.shapes;
    final style = 'gr$n';
    final gp = StringBuffer()
      ..write(s.fill == null || s.isLine ? 'draw:fill="none"' : 'draw:fill="solid" draw:fill-color="${clr(s.fill!)}"')
      ..write(s.line == null ? ' draw:stroke="none"' : ' draw:stroke="solid" svg:stroke-color="${clr(s.line!)}" svg:stroke-width="${_n(s.lineWidth)}pt"')
      ..write(s.kind == 'lineArrow' ? ' draw:marker-end="Arrow" draw:marker-end-width="${_n(6 + s.lineWidth * 2)}pt"' : '')
      ..write(' draw:textarea-vertical-align="${s.kind == 'textbox' ? 'top' : 'middle'}"')
      ..write(' draw:auto-grow-height="false" fo:padding="3.6pt"');
    ctx.tableStyles.write('<style:style style:name="$style" style:family="graphic"><style:graphic-properties $gp/></style:style>');
    final text = StringBuffer();
    if (!s.isLine && s.text.isNotEmpty) {
      final ps = 'grP$n';
      final align = switch (s.align) { 'center' => 'center', 'right' => 'end', _ => 'start' };
      ctx.tableStyles.write(
        '<style:style style:name="$ps" style:family="paragraph"><style:paragraph-properties fo:text-align="$align"/>'
        '<style:text-properties fo:font-size="${_n(s.size)}pt" fo:color="${clr(s.color)}"'
        '${s.bold ? ' fo:font-weight="bold"' : ''}${s.italic ? ' fo:font-style="italic"' : ''}/></style:style>',
      );
      for (final line in s.text.split('\n')) {
        text.write('<text:p text:style-name="$ps">${odfText(line)}</text:p>');
      }
    }
    final head = 'draw:style-name="$style" text:anchor-type="as-char"';
    final size = 'svg:width="${_n(w)}pt" svg:height="${_n(h)}pt"';
    if (s.isLine) {
      final flat = h <= 4;
      final y1 = flat ? h / 2 : (s.flip ? h : 0.0), y2 = flat ? h / 2 : (s.flip ? 0.0 : h);
      return '<draw:line $head draw:name="Feder-${s.kind}-$n" svg:x1="0pt" svg:y1="${_n(y1)}pt" svg:x2="${_n(w)}pt" svg:y2="${_n(y2)}pt"/>';
    }
    if (s.kind == 'textbox') {
      return '<draw:frame $head draw:name="Feder-textbox-$n" $size><draw:text-box>$text</draw:text-box></draw:frame>';
    }
    final points = DocShape.outline(s.kind);
    if (points != null) {
      final vw = (w * 100).round(), vh = (h * 100).round();
      final pts = [for (final (x, y) in points) '${(x * vw).round()},${(y * vh).round()}'].join(' ');
      return '<draw:polygon $head draw:name="Feder-${s.kind}-$n" $size svg:viewBox="0 0 $vw $vh" draw:points="$pts">$text</draw:polygon>';
    }
    final tag = s.kind == 'ellipse' ? 'draw:ellipse' : 'draw:rect';
    final radius = s.kind == 'round' ? ' draw:corner-radius="${_n(math.min(w, h) / 6)}pt"' : '';
    return '<$tag $head draw:name="Feder-${s.kind}-$n" $size$radius>$text</$tag>';
  }

  /// Ein gelöschter Zeilenumbruch verbindet in ODF die beiden Absätze; der Umbruch steht dann
  /// im Änderungsbereich. Hier wird er als eigener Lauf zwischen die Absätze gesetzt.
  static List<DocPara> _joinDeleted(List<DocPara> paras) {
    final out = <DocPara>[];
    DocPara? open;
    for (final p in paras) {
      var cur = p;
      if (open != null) {
        cur = DocPara()
          ..align = p.align
          ..header = p.header
          ..list = p.list
          ..indent = p.indent
          ..lineHeight = p.lineHeight
          ..markIns = p.markIns
          ..markDel = p.markDel;
        cur.runs
          ..addAll(open.runs)
          ..add(DocRun('\n', del: open.markDel))
          ..addAll(p.runs);
        open = null;
      }
      if (cur.markDel != null && cur.row == null && !identical(p, paras.last)) {
        open = cur;
      } else {
        out.add(cur);
      }
    }
    return out;
  }

  static String _paragraphs(List<DocPara> paras, _Ctx ctx, {bool hf = false, bool track = true, double maxImageW = 450}) {
    final body = StringBuffer();
    String? insertedBreak;
    if (track) paras = _joinDeleted(paras);
    // offene Listen: Ebene → Art
    final open = <String>[];
    void closeLists([int keep = 0]) {
      while (open.length > keep) {
        body.write('</text:list-item></text:list>');
        open.removeLast();
      }
    }

    String? tableId;
    final tbl = StringBuffer();
    var tblRows = 0;
    var tblHeaderDone = false;
    void closeTable() {
      if (tableId == null) return;
      if (tblHeaderDone) tbl.write('</table:table-header-rows>');
      tbl.write('</table:table>');
      body.write(tbl);
      tbl.clear();
      tableId = null;
      tblRows = 0;
      tblHeaderDone = false;
    }

    for (final para in paras) {
      final rw = para.row;
      if (rw != null && !hf) {
        closeLists();
        final row = DocTableRow.parse(rw);
        if (tableId != row.table) {
          closeTable();
          tableId = row.table;
          ctx.tables++;
          final tn = 'Tbl${ctx.tables}';
          final totalCm = maxImageW * 2.54 / 72;
          ctx.tableStyles.write('<style:style style:name="$tn" style:family="table"><style:table-properties style:width="${_n(totalCm)}cm" table:align="left"/></style:style>');
          tbl.write('<table:table table:name="Tabelle${ctx.tables}" table:style-name="$tn">');
          for (var i = 0; i < row.widths.length; i++) {
            final cn = '$tn.${String.fromCharCode(65 + (i % 26))}${i ~/ 26 == 0 ? '' : i ~/ 26}';
            ctx.tableStyles.write(
              '<style:style style:name="$cn" style:family="table-column"><style:table-column-properties style:column-width="${_n(row.widths[i] * totalCm)}cm"/></style:style>',
            );
            tbl.write('<table:table-column table:style-name="$cn"/>');
          }
        }
        if (row.header && tblRows == 0) {
          tbl.write('<table:table-header-rows>');
          tblHeaderDone = true;
        }
        tbl.write('<table:table-row>');
        for (final cell in row.cells) {
          tbl.write('<table:table-cell table:style-name="CellBorder" office:value-type="string">');
          final inner = parseDelta(cell);
          if (inner.isEmpty) {
            tbl.write('<text:p/>');
          } else {
            tbl.write(_paragraphs([for (final p in inner) if (p.row == null) p], ctx, hf: true, maxImageW: maxImageW / math.max(1, row.cells.length)));
          }
          tbl.write('</table:table-cell>');
        }
        tbl.write('</table:table-row>');
        if (tblHeaderDone && tblRows == 0) {
          tbl.write('</table:table-header-rows>');
          tblHeaderDone = false;
        }
        tblRows++;
        continue;
      }
      closeTable();

      if (para.isPageBreak && !hf) {
        closeLists();
        body.write('<text:p text:style-name="PB"/>');
        continue;
      }

      final isList = !hf && para.list != null;
      if (isList) {
        final kind = para.list == 'ordered' ? 'ordered' : 'bullet';
        final level = para.indent + 1;
        if (open.length > level) closeLists(level);
        if (open.length == level && open.last != kind) closeLists(level - 1);
        if (open.length == level) {
          body.write('</text:list-item><text:list-item>');
        }
        while (open.length < level) {
          body.write('<text:list text:style-name="${kind == 'ordered' ? 'LNum' : 'LBul'}"><text:list-item>');
          open.add(kind);
        }
      } else {
        closeLists();
      }

      // Tabellen als Objekt (Einbettung `DocImage.rows`) werden nur als Text übergangen.
      final style = !hf && para.style != null ? ctx.styles[para.style] : null;
      final ps = ctx.paraStyle(
        _paraKey(para, tight: hf, listItem: isList, style: style),
        style == null ? 'Standard' : ctx.styleName(para.style!),
      );
      final headerLevel = para.header;
      final prefix = !hf && (para.list == 'checked' || para.list == 'unchecked') ? (para.list == 'checked' ? '☑\t' : '☐\t') : null;
      final inner = StringBuffer();
      if (prefix != null) inner.write(_runXml(ctx, para, DocRun('', font: para.runs.firstOrNull?.font), textOverride: prefix));
      if (insertedBreak != null) {
        inner.write('<text:change-end text:change-id="$insertedBreak"/>');
        insertedBreak = null;
      }
      final gone = <DocRun>[];
      void flushDeleted() {
        if (gone.isEmpty) return;
        final region = StringBuffer('<text:p text:style-name="$ps">');
        for (final r in gone) {
          if (r.text == '\n') {
            region.write('</text:p><text:p text:style-name="$ps">');
          } else if (r.image != null) {
            region.write(_frame(ctx, r.image!, maxImageW));
          } else if (r.fn == null && r.cm == null && r.idx == null && r.row == null && !r.pageBreak) {
            region.write(_runXml(ctx, para, r));
          }
        }
        region.write('</text:p>');
        inner.write('<text:change text:change-id="${ctx.change(gone.first.del!, deleted: '$region')}"/>');
        gone.clear();
      }

      for (final run in para.runs) {
        if (run.del != null) {
          if (track) {
            if (gone.isNotEmpty && gone.first.del != run.del) flushDeleted();
            gone.add(run);
          }
          continue;
        }
        flushDeleted();
        if (run.toc != null || run.idxl != null) continue;
        if (run.cm != null) {
          if (!hf) {
            final c = docComment(run.cm!);
            inner.write(
              '<office:annotation>${c.author.isEmpty ? '' : '<dc:creator>${odfText(c.author)}</dc:creator>'}'
              '${c.text.split('\n').map((l) => '<text:p>${odfText(l)}</text:p>').join()}</office:annotation>',
            );
          }
          continue;
        }
        if (run.fn != null) {
          if (!hf) {
            ctx.footnotes.add(run.fn!);
            final n = ctx.footnotes.length;
            inner.write(
              '<text:note text:id="ftn$n" text:note-class="footnote"><text:note-citation>$n</text:note-citation>'
              '<text:note-body><text:p text:style-name="Footnote">${odfText(run.fn!)}</text:p></text:note-body></text:note>',
            );
          }
          continue;
        }
        if (run.idx != null || run.row != null) continue;
        if (run.pageBreak) continue;
        final id = run.image;
        if (id != null) {
          inner.write(_inserted(ctx, run, _frame(ctx, id, maxImageW), track));
          continue;
        }
        inner.write(_inserted(ctx, run, _runXml(ctx, para, run, style: style), track));
      }
      flushDeleted();
      if (track && para.markIns != null) {
        insertedBreak = ctx.change(para.markIns!);
        inner.write('<text:change-start text:change-id="$insertedBreak"/>');
      }
      if (headerLevel != null) {
        body.write('<text:h text:style-name="$ps" text:outline-level="$headerLevel">$inner</text:h>');
      } else {
        body.write('<text:p text:style-name="$ps">$inner</text:p>');
      }
      if (para.hasBreak && !hf && !para.isPageBreak) body.write('<text:p text:style-name="PB"/>');
    }
    closeTable();
    closeLists();
    if (paras.isEmpty) body.write('<text:p/>');
    return body.toString();
  }

  static String _inserted(_Ctx ctx, DocRun run, String xml, bool track) {
    if (!track || run.ins == null || xml.isEmpty) return xml;
    final id = ctx.change(run.ins!);
    return '<text:change-start text:change-id="$id"/>$xml<text:change-end text:change-id="$id"/>';
  }

  static String _autoStyles(_Ctx ctx) {
    final b = StringBuffer();
    for (final e in ctx.textStyles.entries) {
      b.write('<style:style style:name="${e.value}" style:family="text"><style:text-properties ${e.key}/></style:style>');
    }
    for (final e in ctx.paraStyles.entries) {
      b.write('<style:style style:name="${e.value}" style:family="paragraph" style:parent-style-name="${e.key.$2}"><style:paragraph-properties ${e.key.$1}/></style:style>');
    }
    b.write(
      '<style:style style:name="PB" style:family="paragraph" style:parent-style-name="Standard"><style:paragraph-properties fo:break-after="page"/></style:style>'
      '<style:style style:name="fr1" style:family="graphic"><style:graphic-properties style:wrap="none" style:vertical-pos="top" style:vertical-rel="baseline"/></style:style>'
      '<style:style style:name="CellBorder" style:family="table-cell"><style:table-cell-properties fo:padding="0.1cm" fo:border="0.5pt solid #000000"/></style:style>'
      '<text:list-style style:name="LBul"><text:list-level-style-bullet text:level="1" text:bullet-char="•"><style:list-level-properties text:list-level-position-and-space-mode="label-alignment"><style:list-level-label-alignment text:label-followed-by="listtab" text:list-tab-stop-position="0.64cm" fo:text-indent="-0.64cm" fo:margin-left="0.64cm"/></style:list-level-properties></text:list-level-style-bullet>',
    );
    for (var l = 2; l <= 8; l++) {
      final cm = _n(0.64 * l);
      b.write(
        '<text:list-level-style-bullet text:level="$l" text:bullet-char="•"><style:list-level-properties text:list-level-position-and-space-mode="label-alignment"><style:list-level-label-alignment text:label-followed-by="listtab" text:list-tab-stop-position="${cm}cm" fo:text-indent="-0.64cm" fo:margin-left="${cm}cm"/></style:list-level-properties></text:list-level-style-bullet>',
      );
    }
    b.write('</text:list-style><text:list-style style:name="LNum">');
    for (var l = 1; l <= 8; l++) {
      final cm = _n(0.64 * l);
      b.write(
        '<text:list-level-style-number text:level="$l" style:num-suffix="." style:num-format="1"><style:list-level-properties text:list-level-position-and-space-mode="label-alignment"><style:list-level-label-alignment text:label-followed-by="listtab" text:list-tab-stop-position="${cm}cm" fo:text-indent="-0.64cm" fo:margin-left="${cm}cm"/></style:list-level-properties></text:list-level-style-number>',
      );
    }
    b.write('</text:list-style>');
    b.write(ctx.tableStyles);
    return b.toString();
  }

  static Map<String, List<int>> parts(FederDoc doc) {
    final ctx = _Ctx(doc.images)..styles = doc.styles;
    final contentW = doc.pageW - (doc.margins.left + doc.margins.right) * DocLayout.ptPerCm;

    final hdr = doc.header.isNotEmpty ? _paragraphs(parseDelta(doc.header), ctx, hf: true, track: false, maxImageW: contentW) : '';
    final ftr = doc.footer.isNotEmpty ? _paragraphs(parseDelta(doc.footer), ctx, hf: true, track: false, maxImageW: contentW) : '';
    final hdrFirst = doc.firstDiff ? _paragraphs(parseDelta(doc.headerFirst), ctx, hf: true, track: false, maxImageW: contentW) : '';
    final ftrFirst = doc.firstDiff ? _paragraphs(parseDelta(doc.footerFirst), ctx, hf: true, track: false, maxImageW: contentW) : '';
    final paras = parseDelta(doc.delta);
    final columns = doc.columns;
    final colW = (contentW - doc.colGap * DocLayout.ptPerCm * (columns - 1)) / columns;
    final span = columns > 1 ? math.min(doc.colSpan, paras.length) : 0;
    final cols = columns > 1 ? '<style:columns fo:column-count="$columns" fo:column-gap="${_n(doc.colGap)}cm"/>' : '';
    // Mit Absätzen über die ganze Breite steht der Rest in einem mehrspaltigen Bereich.
    final body = span == 0
        ? _paragraphs(paras, ctx, maxImageW: colW)
        : '${_paragraphs(paras.sublist(0, span), ctx, maxImageW: contentW)}'
              '<text:section text:style-name="Sect1" text:name="Spalten">'
              '${_paragraphs(paras.sublist(span), ctx, maxImageW: colW)}</text:section>';
    final sect = span == 0
        ? ''
        : '<style:style style:name="Sect1" style:family="section"><style:section-properties text:dont-balance-text-columns="true">$cols</style:section-properties></style:style>';
    final auto = '${_autoStyles(ctx)}$sect';
    final tracked = ctx.changes.isEmpty && !doc.trackChanges
        ? ''
        : '<text:tracked-changes text:track-changes="${doc.trackChanges}">${ctx.changes.join()}</text:tracked-changes>';

    final m = doc.margins;
    final content =
        '$odfXmlHead<office:document-content $odfNs office:version="1.3">'
        '<office:automatic-styles>$auto</office:automatic-styles>'
        '<office:body><office:text>$tracked$body</office:text></office:body></office:document-content>';

    final pageLayout =
        '<style:page-layout style:name="pm1"><style:page-layout-properties fo:page-width="${_n(doc.pageW / 72 * 2.54)}cm" fo:page-height="${_n(doc.pageH / 72 * 2.54)}cm" style:print-orientation="${doc.pageW > doc.pageH ? 'landscape' : 'portrait'}" '
        'fo:margin-top="${_n(m.top)}cm" fo:margin-bottom="${_n(m.bottom)}cm" fo:margin-left="${_n(m.left)}cm" fo:margin-right="${_n(m.right)}cm">'
        '${span == 0 ? cols : ''}</style:page-layout-properties></style:page-layout>';
    final master = StringBuffer('<style:master-page style:name="Standard" style:page-layout-name="pm1"');
    if (doc.firstDiff) master.write(' style:next-style-name="Standard"');
    master.write('>');
    if (hdr.isNotEmpty) master.write('<style:header>$hdr</style:header>');
    if (doc.firstDiff && hdrFirst.isNotEmpty) master.write('<style:header-first>$hdrFirst</style:header-first>');
    if (ftr.isNotEmpty) master.write('<style:footer>$ftr</style:footer>');
    if (doc.firstDiff && ftrFirst.isNotEmpty) master.write('<style:footer-first>$ftrFirst</style:footer-first>');
    master.write('</style:master-page>');
    final stylesXml =
        '$odfXmlHead<office:document-styles $odfNs office:version="1.3">'
        '<office:styles>'
        '<draw:marker draw:name="Arrow" svg:viewBox="0 0 20 30" svg:d="M10 0l-10 30h20z"/>'
        '<style:default-style style:family="paragraph"><style:text-properties fo:font-family="Arial" fo:font-size="11pt" fo:language="de" fo:country="DE"/></style:default-style>'
        '<style:style style:name="Standard" style:family="paragraph" style:class="text"/>'
        '<style:style style:name="Footnote" style:family="paragraph" style:parent-style-name="Standard"><style:text-properties fo:font-size="9pt"/></style:style>'
        '${_namedStyles(ctx)}'
        '</office:styles>'
        '<office:automatic-styles>$pageLayout$auto</office:automatic-styles>'
        '<office:master-styles>$master</office:master-styles></office:document-styles>';

    final out = <String, List<int>>{
      'content.xml': utf8.encode(content),
      'styles.xml': utf8.encode(stylesXml),
      'meta.xml': utf8.encode(
        '$odfXmlHead<office:document-meta $odfNs office:version="1.3"><office:meta><meta:generator>Feder</meta:generator></office:meta></office:document-meta>',
      ),
    };
    for (final e in ctx.media.entries) {
      final meta = doc.images[e.key];
      if (meta != null) out[e.value] = meta.data;
    }
    out['META-INF/manifest.xml'] = utf8.encode(odfManifest(odtMime, out.keys));
    return out;
  }

  /// Die fertige .odt-Datei als Bytes.
  static Uint8List build(FederDoc doc) => OdfPackage.build(odtMime, parts(doc));
}
