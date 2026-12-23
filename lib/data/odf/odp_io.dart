import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:saber/data/odf/odf_common.dart';
import 'package:saber/data/pptx/pptx_model.dart';
import 'package:saber/data/pptx/pres_ops.dart';
import 'package:xml/xml.dart';

const _mime = 'application/vnd.oasis.opendocument.presentation';

const _ns =
    '$odfNs '
    'xmlns:presentation="urn:oasis:names:tc:opendocument:xmlns:presentation:1.0" '
    'xmlns:smil="urn:oasis:names:tc:opendocument:xmlns:smil-compatible:1.0"';

String _n(double v) => '${(v * 100).round() / 100}pt';

String _color(int argb) => '#${(argb & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';

/// Feder-Präsentation → OpenDocument (.odp). Masterfolie und Hintergrund werden
/// in jede Folie übernommen; Animationen und Verknüpfungen entfallen.
abstract class OdpExport {
  static Uint8List build(PptxDeck deck) => _Writer(deck).build();
}

class _Writer {
  _Writer(this.deck);
  final PptxDeck deck;
  final parts = <String, List<int>>{};
  final _styles = <String, String>{};
  final _auto = StringBuffer();
  var _images = 0;

  /// Gleiche Eigenschaften teilen sich eine Formatvorlage.
  String _style(String family, String body, {String prefix = 's', String attrs = ''}) {
    final key = '$family|$attrs|$body';
    return _styles.putIfAbsent(key, () {
      final name = '$prefix${_styles.length + 1}';
      _auto.write('<style:style style:name="$name" style:family="$family"$attrs>$body</style:style>');
      return name;
    });
  }

  String _picture(Uint8List bytes) {
    final jpg = bytes.length > 2 && bytes[0] == 0xFF && bytes[1] == 0xD8;
    final name = 'Pictures/bild${++_images}.${jpg ? 'jpg' : 'png'}';
    parts[name] = bytes;
    return name;
  }

  String _textProps(PptxRun r) =>
      '<style:text-properties fo:font-size="${r.size}pt" style:font-size-asian="${r.size}pt" fo:color="${_color(r.color)}"'
      '${r.bold ? ' fo:font-weight="bold"' : ''}${r.italic ? ' fo:font-style="italic"' : ''}'
      '${r.underline ? ' style:text-underline-style="solid" style:text-underline-width="auto" style:text-underline-color="font-color"' : ''}'
      '${r.font == null ? '' : ' fo:font-family="${odfEsc("'${r.font}'")}"'}/>';

  String _paragraph(PptxPara p) {
    final style = _style(
      'paragraph',
      '<style:paragraph-properties fo:text-align="${const ['start', 'center', 'end', 'justify'][p.align.clamp(0, 3)]}"/>'
          '${p.runs.isEmpty ? '' : _textProps(p.runs.first)}',
      prefix: 'P',
    );
    final b = StringBuffer('<text:p text:style-name="$style">');
    for (final r in p.runs) {
      if (r.text.isEmpty) continue;
      b.write('<text:span text:style-name="${_style('text', _textProps(r), prefix: 'T')}">${odfText(r.text)}</text:span>');
    }
    b.write('</text:p>');
    return b.toString();
  }

  /// Absätze; aufeinanderfolgende Punkte werden eine Liste (mit Ebenen).
  String _paragraphs(List<PptxPara> paras) {
    final b = StringBuffer();
    var i = 0;
    while (i < paras.length) {
      if (paras[i].bullet == null) {
        b.write(_paragraph(paras[i++]));
        continue;
      }
      final numbered = PresOps.isNumbered(paras[i]);
      final items = <PptxPara>[];
      while (i < paras.length && paras[i].bullet != null && PresOps.isNumbered(paras[i]) == numbered) {
        items.add(paras[i++]);
      }
      b.write('<text:list text:style-name="${numbered ? 'Lnum' : 'Lbul'}">');
      for (final p in items) {
        final level = p.level.clamp(0, 8);
        b
          ..write('<text:list-item>')
          ..write('<text:list><text:list-item>' * level)
          ..write(_paragraph(p))
          ..write('</text:list-item></text:list>' * level)
          ..write('</text:list-item>');
      }
      b.write('</text:list>');
    }
    return b.toString();
  }

  String _graphic(PptxShape s) {
    final b = StringBuffer('<style:graphic-properties');
    b.write(s.fill == null ? ' draw:fill="none"' : ' draw:fill="solid" draw:fill-color="${_color(s.fill!)}"');
    b.write(s.line == null ? ' draw:stroke="none"' : ' draw:stroke="solid" svg:stroke-color="${_color(s.line!)}" svg:stroke-width="${_n(s.lineWidth)}"');
    b.write(' draw:textarea-vertical-align="${switch (s.anchor) { 'ctr' => 'middle', 'b' => 'bottom', _ => 'top' }}"');
    b.write(' draw:auto-grow-height="false" draw:auto-grow-width="false"');
    b.write(' fo:padding-left="${_n(s.insets[0])}" fo:padding-top="${_n(s.insets[1])}" fo:padding-right="${_n(s.insets[2])}" fo:padding-bottom="${_n(s.insets[3])}"/>');
    return _style('graphic', b.toString(), prefix: 'G');
  }

  /// Lage; gedrehte Objekte bekommen Drehung um ihre Mitte.
  String _place(PptxShape s) {
    final size = 'svg:width="${_n(s.w)}" svg:height="${_n(s.h)}"';
    if (s.rot == 0) return '$size svg:x="${_n(s.x)}" svg:y="${_n(s.y)}"';
    final a = s.rot * math.pi / 180;
    final cx = s.x + s.w / 2, cy = s.y + s.h / 2;
    final rx = math.cos(a) * s.w / 2 - math.sin(a) * s.h / 2;
    final ry = math.sin(a) * s.w / 2 + math.cos(a) * s.h / 2;
    return '$size draw:transform="rotate (${-a}) translate (${_n(cx - rx)} ${_n(cy - ry)})"';
  }

  String _table(PptxShape s) {
    final t = s.table!;
    final b = StringBuffer('<draw:frame ${_place(s)}><table:table>');
    for (final w in t.colWidths) {
      b.write('<table:table-column table:style-name="${_style('table-column', '<style:table-column-properties style:column-width="${_n(w)}"/>', prefix: 'co')}"/>');
    }
    for (final r in t.rows) {
      b.write('<table:table-row table:style-name="${_style('table-row', '<style:table-row-properties style:row-height="${_n(r.height)}"/>', prefix: 'ro')}">');
      for (final c in r.cells) {
        if (c.skip) {
          b.write('<table:covered-table-cell/>');
          continue;
        }
        final cell = _style(
          'table-cell',
          '<style:graphic-properties ${c.fill == null ? 'draw:fill="none"' : 'draw:fill="solid" draw:fill-color="${_color(c.fill!)}"'}/>'
              '<style:paragraph-properties fo:border="0.5pt solid #808080"/>',
          prefix: 'ce',
        );
        b.write('<table:table-cell table:style-name="$cell"${c.span > 1 ? ' table:number-columns-spanned="${c.span}"' : ''}>${_paragraphs(c.paras)}</table:table-cell>');
      }
      b.write('</table:table-row>');
    }
    b.write('</table:table></draw:frame>');
    return b.toString();
  }

  String _shape(PptxShape s) {
    switch (s.kind) {
      case PptxKind.table:
        return s.table == null ? '' : _table(s);
      case PptxKind.image:
        if (s.image == null) return '';
        return '<draw:frame draw:style-name="${_graphic(s)}" ${_place(s)}><draw:image xlink:href="${_picture(s.image!)}" xlink:type="simple" xlink:show="embed" xlink:actuate="onLoad"/></draw:frame>';
      case PptxKind.unsupported:
        return '';
      case PptxKind.text:
        if (s.fill == null && s.line == null) {
          return '<draw:frame draw:style-name="${_graphic(s)}" ${_place(s)}><draw:text-box>${_paragraphs(s.paras)}</draw:text-box></draw:frame>';
        }
        return _geometry(s);
      case PptxKind.shape:
        return _geometry(s);
    }
  }

  String _geometry(PptxShape s) {
    final style = _graphic(s);
    final text = s.hasText ? _paragraphs(s.paras) : '';
    return switch (s.geom) {
      'line' => '<draw:line draw:style-name="$style" svg:x1="${_n(s.x)}" svg:y1="${_n(s.y)}" svg:x2="${_n(s.x + s.w)}" svg:y2="${_n(s.y + s.h)}"/>',
      'ellipse' => '<draw:ellipse draw:style-name="$style" ${_place(s)}>$text</draw:ellipse>',
      'roundRect' => '<draw:rect draw:style-name="$style" draw:corner-radius="${_n(math.min(s.w, s.h) / 6)}" ${_place(s)}>$text</draw:rect>',
      _ => '<draw:rect draw:style-name="$style" ${_place(s)}>$text</draw:rect>',
    };
  }

  /// Von LibreOffice verstandene Übergänge; die übrigen werden zum Überblenden.
  static String _transition(String t) => switch (t) {
    '' => '',
    'push' => ' presentation:transition-type="automatic" smil:type="pushWipe" smil:subtype="fromRight"',
    'wipe' => ' smil:type="barWipe" smil:subtype="leftToRight"',
    _ => ' smil:type="fade" smil:subtype="crossfade"',
  };

  Uint8List build() {
    final body = StringBuffer();
    for (var i = 0; i < deck.slides.length; i++) {
      final slide = deck.effective(deck.slides[i]);
      final page = _style(
        'drawing-page',
        '<style:drawing-page-properties draw:fill="solid" draw:fill-color="${_color(slide.background ?? 0xFFFFFFFF)}"'
            ' presentation:background-visible="true"${_transition(slide.transition).replaceFirst(' presentation:transition-type="automatic"', '')}/>',
        prefix: 'dp',
      );
      body.write('<draw:page draw:name="Folie ${i + 1}" draw:style-name="$page" draw:master-page-name="Standard">');
      if (slide.backgroundImage != null) {
        final full = PptxShape(kind: PptxKind.image, x: 0, y: 0, w: deck.width, h: deck.height, image: slide.backgroundImage);
        body.write(_shape(full));
      }
      for (final s in slide.shapes) {
        body.write(_shape(s));
      }
      if (slide.notes.isNotEmpty) {
        body.write(
          '<presentation:notes><draw:frame presentation:class="notes" svg:x="60pt" svg:y="420pt" svg:width="475pt" svg:height="340pt"><draw:text-box>'
          '${slide.notes.split('\n').map((l) => '<text:p>${odfText(l)}</text:p>').join()}'
          '</draw:text-box></draw:frame></presentation:notes>',
        );
      }
      body.write('</draw:page>');
    }
    String levels(String element) => [
      for (var l = 1; l <= 9; l++)
        '<text:list-level-style-$element text:level="$l"${element == 'bullet' ? ' text:bullet-char="•"' : ' style:num-format="1" style:num-suffix="."'}>'
            '<style:list-level-properties text:space-before="${(l - 1) * 18}pt" text:min-label-width="18pt"/></text:list-level-style-$element>',
    ].join();
    final content =
        '$odfXmlHead<office:document-content $_ns office:version="1.2"><office:automatic-styles>$_auto'
        '<text:list-style style:name="Lbul">${levels('bullet')}</text:list-style>'
        '<text:list-style style:name="Lnum">${levels('number')}</text:list-style>'
        '</office:automatic-styles><office:body><office:presentation>$body</office:presentation></office:body></office:document-content>';
    final styles =
        '$odfXmlHead<office:document-styles $_ns office:version="1.2"><office:automatic-styles>'
        '<style:page-layout style:name="PM1"><style:page-layout-properties fo:page-width="${_n(deck.width)}" fo:page-height="${_n(deck.height)}" fo:margin="0pt" style:print-orientation="${deck.width >= deck.height ? 'landscape' : 'portrait'}"/></style:page-layout>'
        '</office:automatic-styles><office:master-styles><style:master-page style:name="Standard" style:page-layout-name="PM1"/></office:master-styles></office:document-styles>';
    parts['content.xml'] = utf8.encode(content);
    parts['styles.xml'] = utf8.encode(styles);
    parts['META-INF/manifest.xml'] = utf8.encode(odfManifest(_mime, parts.keys));
    return OdfPackage.build(_mime, parts);
  }
}

/// OpenDocument (.odp) → Feder-Präsentation.
abstract class OdpImport {
  static PptxDeck parse(Uint8List bytes) => _Reader(OdfPackage.open(bytes, kind: 'presentation', label: 'Präsentation (.odp)')).run();
}

class _Reader {
  _Reader(this.pack);
  final OdfPackage pack;
  final _styles = <String, XmlElement>{};
  final _numbered = <String>{};
  final notes = <String>{};

  void _collect(XmlElement? root) {
    if (root == null) return;
    for (final e in root.descendants.whereType<XmlElement>()) {
      final name = odfAttr(e, 'name');
      if (name == null) continue;
      if (e.name.local == 'style') _styles[name] = e;
      if (e.name.local == 'list-style' && e.childElements.any((x) => x.name.local == 'list-level-style-number')) _numbered.add(name);
    }
  }

  /// Eigenschaft entlang der Vorlagenkette.
  String? _prop(String? style, String group, String attr) {
    var name = style;
    for (var i = 0; i < 12 && name != null; i++) {
      final s = _styles[name];
      final v = odfAttr(odfChild(s, '$group-properties'), attr);
      if (v != null) return v;
      name = odfAttr(s, 'parent-style-name');
    }
    return null;
  }

  static int? _argb(String? c) {
    final v = odfColor(c);
    return v == null ? null : 0xFF000000 | int.parse(v.substring(1), radix: 16);
  }

  /// Zeichenformat: die Vorlagen von außen nach innen.
  PptxRun _run(String text, List<String?> chain) {
    String? first(String attr) {
      for (final s in chain.reversed) {
        final v = _prop(s, 'text', attr);
        if (v != null) return v;
      }
      return null;
    }

    final underline = first('text-underline-style');
    final font = (first('font-family') ?? first('font-name'))?.replaceAll("'", '');
    return PptxRun(
      text,
      size: odfPt(first('font-size')) ?? 18,
      color: _argb(first('color')) ?? 0xFF000000,
      bold: first('font-weight') == 'bold',
      italic: first('font-style') == 'italic',
      underline: underline != null && underline != 'none',
      font: font,
    );
  }

  void _inline(XmlNode node, List<String?> chain, List<PptxRun> out) {
    for (final c in node.children) {
      if (c is XmlText) {
        out.add(_run(c.value, chain));
      } else if (c is XmlElement) {
        switch (c.name.local) {
          case 's':
            out.add(_run(' ' * (int.tryParse(odfAttr(c, 'c') ?? '') ?? 1).clamp(1, 200), chain));
          case 'tab':
            out.add(_run('\t', chain));
          case 'line-break':
            out.add(_run('\n', chain));
          default:
            _inline(c, [...chain, odfAttr(c, 'style-name')], out);
        }
      }
    }
  }

  void _paragraphs(XmlElement box, List<String?> chain, List<PptxPara> out, {int level = -1, String? list}) {
    for (final e in box.childElements) {
      switch (e.name.local) {
        case 'p' || 'h':
          final style = odfAttr(e, 'style-name');
          final runs = <PptxRun>[];
          _inline(e, [...chain, style], runs);
          final align = switch (_prop(style, 'paragraph', 'text-align')) { 'center' => 1, 'end' || 'right' => 2, 'justify' => 3, _ => 0 };
          final bullet = level < 0 ? null : (list != null && _numbered.contains(list) ? '1.' : '•');
          out.add(PptxPara(runs.isEmpty ? [_run('', [...chain, style])] : runs, align: align, bullet: bullet, level: level < 0 ? 0 : level));
        case 'list':
          _paragraphs(e, chain, out, level: level + 1, list: odfAttr(e, 'style-name') ?? list);
        case 'list-item' || 'list-header':
          _paragraphs(e, chain, out, level: level, list: list);
      }
    }
  }

  List<PptxPara> _text(XmlElement box, List<String?> chain) {
    final out = <PptxPara>[];
    _paragraphs(box, chain, out);
    return PresOps.renumber(out);
  }

  ({double x, double y, double w, double h, double rot}) _place(XmlElement e) {
    final w = odfPt(odfAttr(e, 'width')) ?? 0, h = odfPt(odfAttr(e, 'height')) ?? 0;
    final transform = odfAttr(e, 'transform');
    if (transform != null) {
      final r = RegExp(r'rotate\s*\(\s*(-?[\d.eE-]+)\s*\)').firstMatch(transform);
      final t = RegExp(r'translate\s*\(\s*(\S+?)[\s,]+(\S+?)\s*\)').firstMatch(transform);
      final a = -(double.tryParse(r?[1] ?? '') ?? 0);
      final tx = odfPt(t?[1]) ?? 0, ty = odfPt(t?[2]) ?? 0;
      final cx = tx + math.cos(a) * w / 2 - math.sin(a) * h / 2;
      final cy = ty + math.sin(a) * w / 2 + math.cos(a) * h / 2;
      return (x: cx - w / 2, y: cy - h / 2, w: w, h: h, rot: (a * 180 / math.pi * 100).round() / 100);
    }
    return (x: odfPt(odfAttr(e, 'x')) ?? 0, y: odfPt(odfAttr(e, 'y')) ?? 0, w: w, h: h, rot: 0);
  }

  ({int? fill, int? line, double width, String anchor, List<double> insets}) _look(String? style) {
    final fill = _prop(style, 'graphic', 'fill');
    final stroke = _prop(style, 'graphic', 'stroke');
    double inset(String side, double d) => odfPt(_prop(style, 'graphic', 'padding-$side')) ?? d;
    return (
      fill: fill == 'solid' ? _argb(_prop(style, 'graphic', 'fill-color')) : null,
      line: stroke == null || stroke == 'none' ? null : _argb(_prop(style, 'graphic', 'stroke-color')) ?? 0xFF000000,
      width: odfPt(_prop(style, 'graphic', 'stroke-width')) ?? 1,
      anchor: switch (_prop(style, 'graphic', 'textarea-vertical-align')) { 'middle' => 'ctr', 'bottom' => 'b', _ => 't' },
      insets: [inset('left', 7.2), inset('top', 3.6), inset('right', 7.2), inset('bottom', 3.6)],
    );
  }

  PptxTable? _table(XmlElement table, double width) {
    final widths = <double>[];
    for (final c in table.descendants.whereType<XmlElement>().where((e) => e.name.local == 'table-column')) {
      final w = odfPt(_prop(odfAttr(c, 'style-name'), 'table-column', 'column-width')) ?? 0;
      final repeat = (int.tryParse(odfAttr(c, 'number-columns-repeated') ?? '') ?? 1).clamp(1, 64);
      widths.addAll(List.filled(repeat, w));
    }
    final rows = <PptxRow>[];
    for (final r in table.descendants.whereType<XmlElement>().where((e) => e.name.local == 'table-row').take(200)) {
      final cells = <PptxCell>[];
      for (final c in r.childElements) {
        if (c.name.local == 'covered-table-cell') {
          cells.add(const PptxCell([], skip: true));
        } else if (c.name.local == 'table-cell') {
          final style = odfAttr(c, 'style-name');
          cells.add(
            PptxCell(
              _text(c, [style]),
              fill: _prop(style, 'graphic', 'fill') == 'solid' ? _argb(_prop(style, 'graphic', 'fill-color')) : null,
              span: (int.tryParse(odfAttr(c, 'number-columns-spanned') ?? '') ?? 1).clamp(1, 64),
            ),
          );
        }
      }
      if (cells.isNotEmpty) rows.add(PptxRow(odfPt(_prop(odfAttr(r, 'style-name'), 'table-row', 'row-height')) ?? 30, cells));
    }
    if (rows.isEmpty) return null;
    final columns = rows.map((r) => r.cells.length).reduce(math.max);
    final known = widths.length == columns && widths.every((w) => w > 0);
    return PptxTable(known ? widths : List.filled(columns, width / columns), rows);
  }

  void _element(XmlElement e, List<PptxShape> out) {
    final style = odfAttr(e, 'style-name');
    final textStyle = odfAttr(e, 'text-style-name');
    final chain = [style, textStyle];
    switch (e.name.local) {
      case 'g':
        for (final c in e.childElements) {
          _element(c, out);
        }
      case 'frame':
        final p = _place(e);
        final look = _look(style);
        final table = odfChild(e, 'table');
        final box = odfChild(e, 'text-box');
        final image = odfChild(e, 'image');
        if (table != null) {
          final t = _table(table, p.w);
          if (t != null) out.add(PptxShape(kind: PptxKind.table, x: p.x, y: p.y, w: p.w, h: p.h, table: t));
        } else if (box != null) {
          out.add(PptxShape(kind: PptxKind.text, x: p.x, y: p.y, w: p.w, h: p.h, rot: p.rot, fill: look.fill, line: look.line, lineWidth: look.width, anchor: look.anchor, insets: look.insets, paras: _text(box, chain)));
        } else if (image != null) {
          final bytes = pack.files[odfAttr(image, 'href')?.replaceFirst('./', '')];
          if (bytes == null) {
            notes.add('Ein verknüpftes Bild fehlt in der Datei.');
          } else {
            out.add(PptxShape(kind: PptxKind.image, x: p.x, y: p.y, w: p.w, h: p.h, rot: p.rot, image: Uint8List.fromList(bytes)));
          }
        } else {
          notes.add('Videos, Diagramme und eingebettete Objekte werden nicht übernommen.');
        }
      case 'rect' || 'ellipse' || 'custom-shape':
        final p = _place(e);
        final look = _look(style);
        final type = odfAttr(odfChild(e, 'enhanced-geometry'), 'type') ?? '';
        final geom = e.name.local == 'ellipse' || type == 'ellipse'
            ? 'ellipse'
            : (odfPt(odfAttr(e, 'corner-radius')) != null || type == 'round-rectangle' ? 'roundRect' : 'rect');
        final paras = _text(e, chain);
        out.add(PptxShape(kind: PptxKind.shape, x: p.x, y: p.y, w: p.w, h: p.h, rot: p.rot, geom: geom, fill: look.fill, line: look.line, lineWidth: look.width, anchor: look.anchor, insets: look.insets, paras: paras));
      case 'line' || 'connector':
        final x1 = odfPt(odfAttr(e, 'x1')) ?? 0, y1 = odfPt(odfAttr(e, 'y1')) ?? 0;
        final x2 = odfPt(odfAttr(e, 'x2')) ?? 0, y2 = odfPt(odfAttr(e, 'y2')) ?? 0;
        final look = _look(style);
        out.add(PptxShape(kind: PptxKind.shape, geom: 'line', x: math.min(x1, x2), y: math.min(y1, y2), w: (x2 - x1).abs(), h: (y2 - y1).abs(), line: look.line ?? 0xFF000000, lineWidth: look.width));
    }
  }

  PptxDeck run() {
    final content = pack.xml('content.xml');
    final styles = pack.xml('styles.xml');
    if (content == null) throw OdfException('Der Inhalt der Präsentation ist nicht lesbar.');
    _collect(styles);
    _collect(content);

    var width = 793.7, height = 446.4; // 28 × 15,75 cm
    final master = styles?.descendants.whereType<XmlElement>().where((e) => e.name.local == 'master-page').firstOrNull;
    final layout = styles?.descendants
        .whereType<XmlElement>()
        .where((e) => e.name.local == 'page-layout' && odfAttr(e, 'name') == odfAttr(master, 'page-layout-name'))
        .firstOrNull;
    final props = odfChild(layout, 'page-layout-properties');
    width = odfPt(odfAttr(props, 'page-width')) ?? width;
    height = odfPt(odfAttr(props, 'page-height')) ?? height;

    final slides = <PptxSlide>[];
    for (final page in content.descendants.whereType<XmlElement>().where((e) => e.name.local == 'page').take(500)) {
      final shapes = <PptxShape>[];
      var note = '';
      for (final e in page.childElements) {
        if (e.name.local == 'notes') {
          note = [
            for (final box in e.descendants.whereType<XmlElement>().where((x) => x.name.local == 'text-box'))
              _text(box, const []).map((p) => p.text).join('\n'),
          ].join('\n').trim();
        } else {
          _element(e, shapes);
        }
      }
      final style = odfAttr(page, 'style-name');
      final background = _prop(style, 'drawing-page', 'fill') == 'solid' ? _argb(_prop(style, 'drawing-page', 'fill-color')) : null;
      final transition = switch (_prop(style, 'drawing-page', 'type')) { 'fade' => 'fade', 'pushWipe' => 'push', 'barWipe' => 'wipe', _ => '' };
      slides.add(PptxSlide(shapes: shapes, background: background, notes: note, transition: transition));
    }
    if (slides.isEmpty) throw OdfException('Die Präsentation enthält keine Folien.');
    return PptxDeck(width: width, height: height, slides: slides, notes: notes.toList());
  }
}
