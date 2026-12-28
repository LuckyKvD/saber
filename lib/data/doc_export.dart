import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show Offset, Rect;

import 'package:archive/archive_io.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:saber/data/doc_changes.dart';
import 'package:saber/data/doc_styles.dart';
import 'package:saber/data/doc_layout.dart';
import 'package:saber/data/doc_shape.dart';
import 'package:saber/data/documents.dart';

/// Ein Textabschnitt mit einheitlicher Formatierung.
class DocRun {
  DocRun(
    this.text, {
    this.bold = false,
    this.italic = false,
    this.underline = false,
    this.strike = false,
    this.size,
    this.font,
    this.color,
    this.image,
    this.row,
    this.script,
    this.bg,
    this.pageBreak = false,
    this.toc,
    this.fn,
    this.cm,
    this.idx,
    this.idxl,
    this.ins,
    this.del,
  });

  final String text;
  final bool bold, italic, underline, strike;
  final double? size;
  final String? font;

  /// Textfarbe als ARGB-Zahl.
  final int? color;

  /// Bild-ID, wenn dieses Zeichen ein eingebettetes Bild ist.
  final String? image;

  /// Kodierte Tabellenzeile ([DocTableRow]), wenn dieses Zeichen eine ist.
  final String? row;

  /// 'sub' oder 'super' (tief-/hochgestellt).
  final String? script;

  /// Hintergrundfarbe (Textmarker) als ARGB-Zahl.
  final int? bg;

  /// Harter Seitenumbruch (Einbettung).
  final bool pageBreak;

  /// Marke des Inhaltsverzeichnisses: Zahl der Eintragszeilen darunter.
  final int? toc;

  /// Fußnotentext, wenn dieses Zeichen eine Fußnotenmarke ist.
  final String? fn;

  /// Kommentar-Marke an dieser Stelle, siehe `docComment`.
  final String? cm;

  /// Änderungsverfolgung: eingefügt bzw. gelöscht, siehe `docChange`.
  final String? ins, del;

  /// Stichwort, wenn dieses Zeichen eine (unsichtbare) Stichwortmarke ist.
  final String? idx;

  /// Marke des Stichwortverzeichnisses: Zahl der Eintragszeilen darunter.
  final int? idxl;

  DocRun withText(String t) => DocRun(
    t,
    bold: bold,
    italic: italic,
    underline: underline,
    strike: strike,
    size: size,
    font: font,
    color: color,
    image: image,
    row: row,
    script: script,
    bg: bg,
    pageBreak: pageBreak,
    toc: toc,
    fn: fn,
    cm: cm,
    idx: idx,
    idxl: idxl,
    ins: ins,
    del: del,
  );

  DocRun tracked(String? ins, String? del) => DocRun(
    text,
    bold: bold,
    italic: italic,
    underline: underline,
    strike: strike,
    size: size,
    font: font,
    color: color,
    image: image,
    row: row,
    script: script,
    bg: bg,
    pageBreak: pageBreak,
    toc: toc,
    fn: fn,
    cm: cm,
    idx: idx,
    idxl: idxl,
    ins: ins,
    del: del,
  );

  DocRun withBold() => DocRun(
    text,
    bold: true,
    italic: italic,
    underline: underline,
    strike: strike,
    size: size,
    font: font,
    color: color,
    image: image,
    row: row,
    script: script,
    bg: bg,
    pageBreak: pageBreak,
    toc: toc,
    fn: fn,
    cm: cm,
    idx: idx,
    idxl: idxl,
    ins: ins,
    del: del,
  );
}

/// Quill-Farbe (`#RRGGBB` / `#AARRGGBB`) → ARGB-Zahl.
int? parseDocColor(Object? v) {
  if (v is! String) return null;
  var h = v.trim();
  if (h.startsWith('#')) h = h.substring(1);
  if (h.length == 6) h = 'FF$h';
  if (h.length != 8) return null;
  return int.tryParse(h, radix: 16);
}

/// Ein Absatz.
class DocPara {
  final runs = <DocRun>[];
  String? align; // left, center, right, justify

  /// Änderungsverfolgung am Absatzende (Zeilenumbruch eingefügt bzw. gelöscht).
  String? markIns, markDel;
  String? style; // Kennung der Formatvorlage
  int? header; // 1–3
  String? list; // bullet, ordered, checked, unchecked
  int indent = 0;
  double? lineHeight; // Zeilenabstand (Vielfaches der Schrifthöhe), null = Standard 1,15

  /// Kodierte Tabellenzeile, wenn der Absatz nur aus einer solchen besteht.
  String? get row => runs.length == 1 ? runs.first.row : null;

  /// Enthält der Absatz einen harten Seitenumbruch? Danach beginnt eine neue Seite.
  bool get hasBreak => runs.any((r) => r.pageBreak);

  /// Nur der Seitenumbruch (ohne weiteren Inhalt).
  bool get isPageBreak => runs.length == 1 && runs.first.pageBreak;
}

/// Gemeinsame Zahlen für Bildschirm und Export.
abstract class DocDefaults {
  static const fontSize = 11.0;
  static const defaultFont = 'LiberationSans';
  static const headerSizes = {1: 20.0, 2: 16.0, 3: 14.0};

  /// Einzug pro Ebene in Zentimetern.
  static const indentCm = 1.27;

  /// Schriftfamilie → (Word-Name, Anzeigename)
  static const fonts = {
    'LiberationSans': 'Arial',
    'LiberationSerif': 'Times New Roman',
    'LiberationMono': 'Courier New',
    'Carlito': 'Calibri',
  };
}

/// Zerlegt ein Quill-Delta (JSON) in Absätze. Eingebettete Bilder werden zu
/// einem Zeichen (U+FFFC) mit Bild-ID, andere Einbettungen entfallen.
List<DocPara> parseDelta(List<dynamic> ops) {
  final paras = <DocPara>[];
  var cur = DocPara();
  for (final op in ops) {
    if (op is! Map) continue;
    final insert = op['insert'];
    final attrs = (op['attributes'] as Map?)?.cast<String, dynamic>() ?? {};
    final ins = attrs[docInsAttr] as String?;
    final del = attrs[docDelAttr] as String?;
    if (insert is Map) {
      final from = cur.runs.length;
      final id = insert[docImageEmbed];
      if (id is String) cur.runs.add(DocRun('\uFFFC', image: id));
      final row = insert[docRowEmbed];
      if (row is String) cur.runs.add(DocRun('\uFFFC', row: row));
      if (insert[docBreakEmbed] != null) cur.runs.add(DocRun('\uFFFC', pageBreak: true));
      final toc = insert[docTocEmbed];
      if (toc != null) cur.runs.add(DocRun('\uFFFC', toc: int.tryParse('$toc') ?? 0));
      final fn = insert[docFootnoteEmbed];
      if (fn != null) cur.runs.add(DocRun('\uFFFC', fn: '$fn'));
      final cm = insert[docCommentEmbed];
      if (cm != null) cur.runs.add(DocRun('\uFFFC', cm: '$cm'));
      final idx = insert[docIndexEmbed];
      if (idx != null) cur.runs.add(DocRun('\uFFFC', idx: '$idx'));
      final idxl = insert[docIndexListEmbed];
      if (idxl != null) cur.runs.add(DocRun('\uFFFC', idxl: int.tryParse('$idxl') ?? 0));
      if (ins != null || del != null) {
        for (var k = from; k < cur.runs.length; k++) {
          cur.runs[k] = cur.runs[k].tracked(ins, del);
        }
      }
      continue;
    }
    if (insert is! String) continue;
    final parts = insert.split('\n');
    for (var i = 0; i < parts.length; i++) {
      final text = parts[i];
      if (text.isNotEmpty) {
        cur.runs.add(
          DocRun(
            text,
            bold: attrs['bold'] == true,
            italic: attrs['italic'] == true,
            underline: attrs['underline'] == true,
            strike: attrs['strike'] == true,
            size: double.tryParse('${attrs['size'] ?? ''}'),
            font: attrs['font'] as String?,
            color: parseDocColor(attrs['color']),
            script: attrs['script'] == 'sub' || attrs['script'] == 'super' ? attrs['script'] as String : null,
            bg: parseDocColor(attrs['background']),
            ins: ins,
            del: del,
          ),
        );
      }
      if (i < parts.length - 1) {
        cur
          ..markIns = ins
          ..markDel = del
          ..style = attrs[docStyleAttr] as String?
          ..align = attrs['align'] as String?
          ..header = attrs['header'] as int?
          ..list = attrs['list'] as String?
          ..indent = (attrs['indent'] as int?) ?? 0
          ..lineHeight = (attrs['line-height'] as num?)?.toDouble();
        paras.add(cur);
        cur = DocPara();
      }
    }
  }
  if (cur.runs.isNotEmpty) paras.add(cur);
  return paras;
}

/// Wörter im Delta (grobe Zählung).
int countWords(List<dynamic> ops) {
  var n = 0;
  for (final op in ops) {
    if (op is Map && op['insert'] is String && (op['attributes'] as Map?)?[docDelAttr] == null) {
      n += RegExp(r'\S+').allMatches(op['insert'] as String).length;
    }
  }
  return n;
}

// ---------------------------------------------------------------- Word

/// Sammelt Bilder und Beziehungen für ein Word-Paket.
class _DocxCtx {
  _DocxCtx(this.images);
  final Map<String, DocImage> images;
  Map<String, DocStyle> styles = const {};

  /// Bild-ID → Dateiname in `word/media/`.
  final media = <String, String>{};

  /// Fußnotentexte in der Reihenfolge ihrer Marken (Word-Nummer = Index + 1).
  final footnotes = <String>[];
  final comments = <String>[];
  var _drawingId = 0;
  var _revision = 1000;

  int nextDrawing() => ++_drawingId;
  int nextRevision() => ++_revision;

  String mediaFor(String id) =>
      media.putIfAbsent(id, () => 'image${media.length + 1}.${images[id]?.ext == 'png' ? 'png' : 'jpg'}');
}

/// Beziehungen (relId → Ziel) eines Teils.
class _Rels {
  final items = <String, String>{};

  String image(_DocxCtx ctx, String id) {
    final rel = 'rImg${items.length + 1}';
    items[rel] = 'media/${ctx.mediaFor(id)}';
    return rel;
  }

  String toXml(String type) =>
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
      '${items.entries.map((e) => '<Relationship Id="${e.key}" Type="$type" Target="${e.value}"/>').join()}'
      '</Relationships>';
}

abstract class DocxExport {
  static String _esc(String s) => s
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;');

  static int _twips(double cm) => (cm * 567).round();

  static const _ns =
      'xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main" '
      'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships" '
      'xmlns:wp="http://schemas.openxmlformats.org/drawingml/2006/wordprocessingDrawing"';

  static const _imgRel =
      'http://schemas.openxmlformats.org/officeDocument/2006/relationships/image';

  static String _rpr(DocPara para, DocRun run, [DocStyle? style]) {
    final font = DocDefaults.fonts[run.font ?? DocDefaults.defaultFont] ?? 'Arial';
    final headerSize = para.header == null ? null : DocDefaults.headerSizes[para.header];
    final size = run.size ?? headerSize ?? DocDefaults.fontSize;
    final bold = run.bold || para.header != null;
    final rpr = StringBuffer()
      ..write('<w:rFonts w:ascii="$font" w:hAnsi="$font" w:cs="$font"/>')
      ..write(bold ? '<w:b/>' : '')
      ..write(run.italic ? '<w:i/>' : '')
      ..write(run.strike ? '<w:strike/>' : '')
      ..write(run.underline ? '<w:u w:val="single"/>' : '');
    if (run.color != null) {
      final hex = (run.color! & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase();
      rpr.write('<w:color w:val="$hex"/>');
    }
    rpr
      ..write('<w:sz w:val="${(size * 2).round()}"/>')
      ..write('<w:szCs w:val="${(size * 2).round()}"/>');
    if (run.bg != null) {
      final hex = (run.bg! & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase();
      rpr.write('<w:shd w:val="clear" w:color="auto" w:fill="$hex"/>');
    }
    if (run.script != null) {
      rpr.write('<w:vertAlign w:val="${run.script == 'sub' ? 'subscript' : 'superscript'}"/>');
    }
    var out = rpr.toString();
    if (style == null) return out;
    // Was die Vorlage schon sagt, nicht noch einmal am Text festschreiben; Abweichendes
    // ausdrücklich ausschalten.
    final t = style.text;
    String drop(String o, String key, String tag, bool on, String off) {
      if (t[key] != true) return o;
      return on ? o.replaceFirst(tag, '') : '$o$off';
    }

    out = drop(out, 'bold', '<w:b/>', bold, '<w:b w:val="0"/>');
    out = drop(out, 'italic', '<w:i/>', run.italic, '<w:i w:val="0"/>');
    out = drop(out, 'strike', '<w:strike/>', run.strike, '<w:strike w:val="0"/>');
    out = drop(out, 'underline', '<w:u w:val="single"/>', run.underline, '<w:u w:val="none"/>');
    if (t['font'] != null && t['font'] == run.font) out = out.replaceFirst(RegExp('<w:rFonts[^>]*/>'), '');
    if (t['size'] != null && double.tryParse('${t['size']}') == run.size) {
      out = out.replaceFirst(RegExp('<w:sz [^>]*/>'), '').replaceFirst(RegExp('<w:szCs [^>]*/>'), '');
    }
    if (t['color'] != null) {
      if (run.color == null) {
        out = '$out<w:color w:val="auto"/>';
      } else if (run.color == parseDocColor(t['color'])) {
        out = out.replaceFirst(RegExp('<w:color [^>]*/>'), '');
      }
    }
    return out;
  }

  /// Die Formatvorlagen als `word/styles.xml`.
  static String _stylesXml(Map<String, DocStyle> styles) {
    final out = StringBuffer(
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?><w:styles $_ns>'
      '<w:style w:type="paragraph" w:default="1" w:styleId="Standard"><w:name w:val="Normal"/></w:style>',
    );
    for (final e in styles.entries) {
      final sample = parseDelta([
        {'insert': 'x', 'attributes': e.value.text},
        {'insert': '\n', 'attributes': e.value.block},
      ]).first;
      final jc = switch (sample.align) {
        'center' => 'center',
        'right' => 'right',
        'justify' => 'both',
        _ => null,
      };
      final lh = sample.lineHeight;
      final ppr =
          '${lh == null ? '' : '<w:spacing w:line="${(lh * 240).round()}" w:lineRule="auto"/>'}'
          '${jc == null ? '' : '<w:jc w:val="$jc"/>'}';
      out.write(
        '<w:style w:type="paragraph" w:customStyle="1" w:styleId="${_esc(e.key)}"><w:name w:val="${_esc(e.value.name)}"/>'
        '<w:basedOn w:val="Standard"/><w:qFormat/><w:pPr>$ppr</w:pPr><w:rPr>${_rpr(sample, sample.runs.first)}</w:rPr></w:style>',
      );
    }
    out.write('</w:styles>');
    return out.toString();
  }

  static String _revAttrs(_DocxCtx ctx, String value) {
    final c = docChange(value);
    return 'w:id="${ctx.nextRevision()}" w:author="${_esc(c.author)}"${c.date.isEmpty ? '' : ' w:date="${_esc(c.date)}"'}';
  }

  /// Umschließt [xml] mit den Elementen der Änderungsverfolgung.
  static String _tracked(_DocxCtx ctx, DocRun run, String xml) {
    var out = xml;
    if (run.del != null) {
      out = out.replaceAll('<w:t ', '<w:delText ').replaceAll('<w:t>', '<w:delText>').replaceAll('</w:t>', '</w:delText>');
      out = '<w:del ${_revAttrs(ctx, run.del!)}>$out</w:del>';
    }
    if (run.ins != null) out = '<w:ins ${_revAttrs(ctx, run.ins!)}>$out</w:ins>';
    return out;
  }

  static String _runXml(DocPara para, DocRun run, {String? textOverride, DocStyle? style}) {
    final out = StringBuffer('<w:r><w:rPr>${_rpr(para, run, style)}</w:rPr>');
    final text = textOverride ?? run.text;
    final segments = text.split('\t');
    for (var i = 0; i < segments.length; i++) {
      if (i > 0) out.write('<w:tab/>');
      if (segments[i].isNotEmpty) {
        out.write('<w:t xml:space="preserve">${_esc(segments[i])}</w:t>');
      }
    }
    out.write('</w:r>');
    return out.toString();
  }

  static final _token = RegExp(r'\{(?:Seiten?|Tagesdatum)\}', caseSensitive: false);

  /// Text mit Seitenzahl-Feldern (für Kopf-/Fußzeilen).
  static String _fieldRuns(DocPara para, DocRun run) {
    final out = StringBuffer();
    var pos = 0;
    for (final m in _token.allMatches(run.text)) {
      if (m.start > pos) out.write(_runXml(para, run, textOverride: run.text.substring(pos, m.start)));
      final tok = m.group(0)!.toLowerCase();
      final instr = switch (tok) {
        '{seite}' => 'PAGE',
        '{seiten}' => 'NUMPAGES',
        _ => 'DATE \\@ &quot;dd.MM.yyyy&quot;',
      };
      final shown = tok == '{tagesdatum}' ? todayText() : '1';
      out.write(
        '<w:fldSimple w:instr=" $instr "><w:r><w:rPr>${_rpr(para, run)}</w:rPr><w:t>$shown</w:t></w:r></w:fldSimple>',
      );
      pos = m.end;
    }
    if (pos < run.text.length) out.write(_runXml(para, run, textOverride: run.text.substring(pos)));
    return out.toString();
  }

  /// Form bzw. Textfeld als Word-Zeichnungsform (wps).
  static String _shapeGraphic(DocImage m, int cx, int cy, int rot) {
    final s = m.shape!;
    String clr(int c) => (c & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase();
    final prst = switch (s.kind) {
      'round' => 'roundRect',
      'ellipse' => 'ellipse',
      'triangle' => 'triangle',
      'diamond' => 'diamond',
      'arrow' => 'rightArrow',
      'line' || 'lineArrow' => 'line',
      _ => 'rect',
    };
    final fill = s.fill == null || s.isLine ? '<a:noFill/>' : '<a:solidFill><a:srgbClr val="${clr(s.fill!)}"/></a:solidFill>';
    final ln = s.line == null
        ? '<a:ln><a:noFill/></a:ln>'
        : '<a:ln w="${(s.lineWidth * 12700).round()}"><a:solidFill><a:srgbClr val="${clr(s.line!)}"/></a:solidFill>'
              '${s.kind == 'lineArrow' ? '<a:tailEnd type="triangle"/>' : ''}</a:ln>';
    final text = StringBuffer();
    if (!s.isLine && s.text.isNotEmpty) {
      final jc = switch (s.align) { 'center' => 'center', 'right' => 'right', _ => 'left' };
      final rpr =
          '<w:rPr>${s.bold ? '<w:b/>' : ''}${s.italic ? '<w:i/>' : ''}<w:color w:val="${clr(s.color)}"/>'
          '<w:sz w:val="${(s.size * 2).round()}"/></w:rPr>';
      text.write('<wps:txbx><w:txbxContent>');
      for (final line in s.text.split('\n')) {
        text.write(
          '<w:p><w:pPr><w:spacing w:before="0" w:after="0"/><w:jc w:val="$jc"/></w:pPr>'
          '<w:r>$rpr<w:t xml:space="preserve">${_esc(line)}</w:t></w:r></w:p>',
        );
      }
      text.write('</w:txbxContent></wps:txbx>');
    }
    return '<a:graphic xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main">'
        '<a:graphicData uri="http://schemas.microsoft.com/office/word/2010/wordprocessingShape">'
        '<wps:wsp xmlns:wps="http://schemas.microsoft.com/office/word/2010/wordprocessingShape">'
        '${s.kind == 'textbox' ? '<wps:cNvSpPr txBox="1"/>' : '<wps:cNvSpPr/>'}'
        '<wps:spPr><a:xfrm${rot != 0 ? ' rot="$rot"' : ''}${s.flip ? ' flipV="1"' : ''}><a:off x="0" y="0"/><a:ext cx="$cx" cy="$cy"/></a:xfrm>'
        '<a:prstGeom prst="$prst"><a:avLst/></a:prstGeom>$fill$ln</wps:spPr>$text'
        '<wps:bodyPr wrap="square" lIns="91440" tIns="45720" rIns="91440" bIns="45720" anchor="${s.kind == 'textbox' ? 't' : 'ctr'}"/>'
        '</wps:wsp></a:graphicData></a:graphic>';
  }

  static String _drawing(DocImage m, String relId, int n) {
    final cx = (m.wPt * 12700).round();
    final cy = (m.hPt * 12700).round();
    final rot = (m.rot * 60000).round();
    final graphic = m.shape != null
        ? _shapeGraphic(m, cx, cy, rot)
        : '<a:graphic xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main">'
        '<a:graphicData uri="http://schemas.openxmlformats.org/drawingml/2006/picture">'
        '<pic:pic xmlns:pic="http://schemas.openxmlformats.org/drawingml/2006/picture">'
        '<pic:nvPicPr><pic:cNvPr id="$n" name="Bild $n"/><pic:cNvPicPr/></pic:nvPicPr>'
        '<pic:blipFill><a:blip r:embed="$relId"/><a:stretch><a:fillRect/></a:stretch></pic:blipFill>'
        '<pic:spPr><a:xfrm${rot != 0 ? ' rot="$rot"' : ''}><a:off x="0" y="0"/><a:ext cx="$cx" cy="$cy"/></a:xfrm>'
        '<a:prstGeom prst="rect"><a:avLst/></a:prstGeom></pic:spPr></pic:pic>'
        '</a:graphicData></a:graphic>';
    if (!m.isFree) {
      return '<w:drawing><wp:inline distT="0" distB="0" distL="0" distR="0">'
          '<wp:extent cx="$cx" cy="$cy"/><wp:docPr id="$n" name="Bild $n"/>'
          '<wp:cNvGraphicFramePr/>$graphic</wp:inline></w:drawing>';
    }
    final h = m.hrel == 'page' ? 'page' : 'margin';
    final v = switch (m.vrel) {
      'page' => 'page',
      'margin' => 'margin',
      _ => 'paragraph',
    };
    const gap = 101600; // 8 pt Abstand zum Text
    final wrap = switch (m.mode) {
      'wrap' => '<wp:wrapSquare wrapText="bothSides" distT="$gap" distB="$gap" distL="$gap" distR="$gap"/>',
      'tb' => '<wp:wrapTopAndBottom/>',
      _ => '<wp:wrapNone/>',
    };
    return '<w:drawing><wp:anchor distT="0" distB="0" distL="0" distR="0" simplePos="0" '
        'relativeHeight="251658240" behindDoc="0" locked="0" layoutInCell="1" allowOverlap="1">'
        '<wp:simplePos x="0" y="0"/>'
        '<wp:positionH relativeFrom="$h"><wp:posOffset>${(m.x * 12700).round()}</wp:posOffset></wp:positionH>'
        '<wp:positionV relativeFrom="$v"><wp:posOffset>${(m.y * 12700).round()}</wp:posOffset></wp:positionV>'
        '<wp:extent cx="$cx" cy="$cy"/><wp:effectExtent l="0" t="0" r="0" b="0"/>$wrap'
        '<wp:docPr id="$n" name="Bild $n"/><wp:cNvGraphicFramePr/>$graphic</wp:anchor></w:drawing>';
  }

  static String _paragraphs(
    List<DocPara> paras,
    _DocxCtx ctx,
    _Rels rels, {
    bool hf = false,
    bool tight = false,
    double maxImageW = 10000,
  }) {
    final body = StringBuffer();
    var counter = 0;
    var tocLeft = 0;
    String? tableId;
    StringBuffer? tbl;
    void closeTable() {
      final t = tbl;
      if (t == null) return;
      t.write('</w:tbl><w:p/>');
      body.write(t);
      tbl = null;
      tableId = null;
    }

    for (final para in paras) {
      final rw = para.row;
      if (rw != null && !hf && !tight) {
        final row = DocTableRow.parse(rw);
        if (tbl == null || tableId != row.table) {
          closeTable();
          tableId = row.table;
          tbl = StringBuffer(_tableStart(row, maxImageW));
        }
        tbl!.write(_tableRow(row, ctx, rels, maxImageW));
        continue;
      }
      closeTable();
      var tocEntry = false;
      if (!hf && !tight) {
        final t0 = para.runs.firstOrNull?.toc ?? para.runs.firstOrNull?.idxl;
        if (t0 != null) {
          tocLeft = t0;
        } else if (tocLeft > 0) {
          tocLeft--;
          tocEntry = true;
        }
      }
      String? prefix;
      if (!hf && para.list == 'ordered') {
        counter++;
        prefix = '$counter.';
      } else {
        counter = 0;
        if (!hf && para.list == 'bullet') prefix = '•';
        if (!hf && para.list == 'checked') prefix = '☑';
        if (!hf && para.list == 'unchecked') prefix = '☐';
      }
      final left = _twips(para.indent * DocDefaults.indentCm) + (prefix != null ? 720 : 0);
      final jc = switch (para.align) {
        'center' => 'center',
        'right' => 'right',
        'justify' => 'both',
        _ => null,
      };
      final tabPos = maxImageW < 5000 ? (maxImageW * 20).round() : 9000;
      final style = !hf && !tight && para.style != null ? ctx.styles[para.style] : null;
      final ppr = StringBuffer('<w:pPr>')
        ..write(style == null ? '' : '<w:pStyle w:val="${_esc(para.style!)}"/>')
        ..write(tocEntry ? '<w:tabs><w:tab w:val="right" w:leader="dot" w:pos="$tabPos"/></w:tabs>' : '')
        ..write(
          (hf || tight)
              ? '<w:spacing w:before="0" w:after="0" w:line="${((para.lineHeight ?? 1.15) * 240).round()}" w:lineRule="auto"/>'
              : '<w:spacing w:after="120" w:line="${((para.lineHeight ?? 1.15) * 240).round()}" w:lineRule="auto"/>',
        );
      if (left > 0 || prefix != null) {
        ppr.write(
          prefix != null
              ? '<w:ind w:left="$left" w:hanging="360"/>'
              : '<w:ind w:left="$left"/>',
        );
      }
      if (jc != null) ppr.write('<w:jc w:val="$jc"/>');
      if (para.markIns != null || para.markDel != null) {
        ppr
          ..write('<w:rPr>')
          ..write(para.markIns == null ? '' : '<w:ins ${_revAttrs(ctx, para.markIns!)}/>')
          ..write(para.markDel == null ? '' : '<w:del ${_revAttrs(ctx, para.markDel!)}/>')
          ..write('</w:rPr>');
      }
      ppr.write('</w:pPr>');

      if (!hf && !tight) {
        for (final run in para.runs) {
          final tm = run.image == null ? null : ctx.images[run.image!];
          if (tm != null && tm.rows != null) body.write(_objTable(tm, ctx, rels));
        }
      }
      body.write('<w:p>$ppr');
      if (prefix != null) {
        body.write(
          _runXml(
            para,
            DocRun('', font: para.runs.firstOrNull?.font),
            textOverride: '$prefix\t',
          ),
        );
      }
      for (final run in para.runs) {
        if (run.toc != null || run.idxl != null) continue;
        if (run.fn != null) {
          if (!hf && !tight) {
            ctx.footnotes.add(run.fn!);
            body.write('<w:r><w:rPr><w:vertAlign w:val="superscript"/></w:rPr><w:footnoteReference w:id="${ctx.footnotes.length}"/></w:r>');
          }
          continue;
        }
        if (run.cm != null) {
          if (!hf && !tight) {
            final id = ctx.comments.length;
            ctx.comments.add(run.cm!);
            body.write('<w:commentRangeStart w:id="$id"/><w:commentRangeEnd w:id="$id"/><w:r><w:commentReference w:id="$id"/></w:r>');
          }
          continue;
        }
        if (run.idx != null) {
          // Word-Indexeintrag (Feld XE), damit Word ein eigenes Stichwortverzeichnis bauen kann
          if (!hf && !tight) {
            body.write(
              '<w:r><w:fldChar w:fldCharType="begin"/></w:r>'
              '<w:r><w:instrText xml:space="preserve"> XE "${_esc(run.idx!).replaceAll('"', "'")}" </w:instrText></w:r>'
              '<w:r><w:fldChar w:fldCharType="end"/></w:r>',
            );
          }
          continue;
        }
        if (tocEntry) {
          final m = RegExp(r'^(.*?)\s*\.{3,}[\s\u200A]*(\d[\d, ]*)$').firstMatch(run.text);
          if (m != null) {
            body.write(_tracked(ctx, run, _runXml(para, run, textOverride: '${m.group(1)}\t${m.group(2)}', style: style)));
            continue;
          }
        }
        if (run.pageBreak) {
          if (!hf && !tight) body.write('<w:r><w:br w:type="page"/></w:r>');
          continue;
        }
        final id = run.image;
        if (id != null) {
          final meta = ctx.images[id];
          if (meta == null || meta.rows != null) continue;
          final shown = DocImage(
            data: meta.data,
            ext: meta.ext,
            wPt: meta.isFree ? meta.wPt : math.min(meta.wPt, maxImageW),
            hPt: meta.isFree ? meta.hPt : meta.hPt * (math.min(meta.wPt, maxImageW) / meta.wPt),
            rot: meta.rot,
            mode: meta.mode,
            hrel: meta.hrel,
            vrel: meta.vrel,
            x: meta.x,
            y: meta.y,
            shape: meta.shape,
          );
          final rel = meta.shape != null ? '' : rels.image(ctx, id);
          body.write(_tracked(ctx, run, '<w:r>${_drawing(shown, rel, ctx.nextDrawing())}</w:r>'));
        } else if (hf && _token.hasMatch(run.text)) {
          body.write(_tracked(ctx, run, _fieldRuns(para, run)));
        } else {
          body.write(_tracked(ctx, run, _runXml(para, run, style: style)));
        }
      }
      body.write('</w:p>');
    }
    closeTable();
    if (paras.isEmpty) body.write('<w:p/>');
    return body.toString();
  }

  static String _tableStart(DocTableRow row, double widthPt, {String floating = ''}) {
    var sum = 0.0;
    for (final w in row.widths) {
      sum += w;
    }
    if (sum <= 0) sum = 1;
    const b = '<w:{0} w:val="single" w:sz="4" w:space="0" w:color="6B7280"/>';
    String border(String n) => b.replaceFirst('{0}', n);
    const mar = '<w:{0} w:w="80" w:type="dxa"/>';
    String cm(String n) => mar.replaceFirst('{0}', n);
    return '<w:tbl><w:tblPr>$floating<w:tblW w:w="${(widthPt * 20).round()}" w:type="dxa"/>'
        '<w:tblBorders>${['top', 'left', 'bottom', 'right', 'insideH', 'insideV'].map(border).join()}</w:tblBorders>'
        '<w:tblLayout w:type="fixed"/>'
        '<w:tblCellMar>${['top', 'left', 'bottom', 'right'].map(cm).join()}</w:tblCellMar></w:tblPr>'
        '<w:tblGrid>${row.widths.map((w) => '<w:gridCol w:w="${(widthPt * 20 * w / sum).round()}"/>').join()}</w:tblGrid>';
  }

  /// Frei platzierte Tabelle als schwebende Word-Tabelle (Text läuft herum).
  static String _objTable(DocImage m, _DocxCtx ctx, _Rels rels) {
    final rows = m.rows!;
    if (rows.isEmpty) return '';
    final h = m.hrel == 'page' ? 'page' : 'margin';
    final v = switch (m.vrel) {
      'page' => 'page',
      'margin' => 'margin',
      _ => 'text',
    };
    final pr =
        '<w:tblpPr w:leftFromText="142" w:rightFromText="142" w:topFromText="142" w:bottomFromText="142" '
        'w:vertAnchor="$v" w:horzAnchor="$h" w:tblpX="${(m.x * 20).round()}" w:tblpY="${(math.max(0.0, m.y) * 20).round()}"/>';
    final out = StringBuffer(_tableStart(rows.first, m.wPt, floating: pr));
    for (final r in rows) {
      out.write(_tableRow(r, ctx, rels, m.wPt));
    }
    out.write('</w:tbl>');
    return out.toString();
  }

  static String _tableRow(DocTableRow row, _DocxCtx ctx, _Rels rels, double widthPt) {
    var sum = 0.0;
    for (final w in row.widths) {
      sum += w;
    }
    if (sum <= 0) sum = 1;
    final out = StringBuffer('<w:tr><w:trPr><w:cantSplit/>${row.header ? '<w:tblHeader/>' : ''}</w:trPr>');
    for (var i = 0; i < row.cells.length; i++) {
      final cw = widthPt * row.widths[i] / sum;
      final paras = parseDelta(row.cells[i]);
      if (row.header) {
        for (final p in paras) {
          for (var k = 0; k < p.runs.length; k++) {
            p.runs[k] = p.runs[k].withBold();
          }
        }
      }
      out.write(
        '<w:tc><w:tcPr><w:tcW w:w="${(cw * 20).round()}" w:type="dxa"/>'
        '${row.header ? '<w:shd w:val="clear" w:color="auto" w:fill="EAEEF3"/>' : ''}</w:tcPr>'
        '${_paragraphs(paras, ctx, rels, tight: true, maxImageW: cw)}</w:tc>',
      );
    }
    out.write('</w:tr>');
    return out.toString();
  }

  static String documentXml(
    List<DocPara> paras,
    DocMargins m, {
    FederDoc? doc,
    _DocxCtx? ctx,
    _Rels? rels,
    Map<String, String> hfRefs = const {},
  }) {
    final c = ctx ?? _DocxCtx(doc?.images ?? {});
    final r = rels ?? _Rels();
    final contentW = (doc?.pageW ?? FederDoc.a4W) - (m.left + m.right) * DocLayout.ptPerCm;
    final columns = doc?.columns ?? 1;
    final gap = doc?.colGap ?? 1.25;
    final colW = columns > 1 ? (contentW - gap * DocLayout.ptPerCm * (columns - 1)) / columns : contentW;
    // Die ersten [span] Absätze gehen über die ganze Breite: in Word ein eigener Abschnitt.
    final span = columns > 1 ? math.min(doc!.colSpan, paras.length) : 0;
    String sectPr({required bool cols, required bool continuous, required bool title}) {
      final s = StringBuffer('<w:sectPr>');
      for (final e in hfRefs.entries) {
        // Schlüssel: header-default, header-first, footer-default, footer-first
        final parts = e.key.split('-');
        s.write('<w:${parts[0]}Reference w:type="${parts[1]}" r:id="${e.value}"/>');
      }
      s.write(
        '${continuous ? '<w:type w:val="continuous"/>' : ''}'
        '${_pgSz(doc?.pageW ?? FederDoc.a4W, doc?.pageH ?? FederDoc.a4H)}'
        '<w:pgMar w:top="${_twips(m.top)}" w:right="${_twips(m.right)}" '
        'w:bottom="${_twips(m.bottom)}" w:left="${_twips(m.left)}" '
        'w:header="709" w:footer="709" w:gutter="0"/>'
        '${cols ? '<w:cols w:num="$columns" w:space="${_twips(gap)}"/>' : ''}'
        '${title ? '<w:titlePg/>' : ''}</w:sectPr>',
      );
      return s.toString();
    }

    final body = StringBuffer();
    if (span > 0) {
      final head = _paragraphs(paras.sublist(0, span), c, r, maxImageW: contentW);
      final section = sectPr(cols: false, continuous: false, title: doc!.firstDiff);
      final at = head.lastIndexOf('</w:pPr>');
      if (head.endsWith('</w:p>') && at >= 0) {
        body.write('${head.substring(0, at)}$section${head.substring(at)}');
      } else {
        body.write('$head<w:p><w:pPr>$section</w:pPr></w:p>');
      }
    }
    body
      ..write(_paragraphs(paras.sublist(span), c, r, maxImageW: colW))
      ..write(sectPr(cols: columns > 1, continuous: span > 0, title: span == 0 && doc != null && doc.firstDiff));
    return '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<w:document $_ns><w:body>$body</w:body></w:document>';
  }

  static String _pgSz(double w, double h) =>
      '<w:pgSz w:w="${(w * 20).round()}" w:h="${(h * 20).round()}"${w > h ? ' w:orient="landscape"' : ''}/>';

  /// Inhalt der .docx-Datei als Dateiname → Bytes.
  static Map<String, List<int>> parts(FederDoc doc) {
    final ctx = _DocxCtx(doc.images);
    ctx.styles = doc.styles;
    final docRels = _Rels();
    final out = <String, List<int>>{};
    final overrides = StringBuffer();
    final hfRefs = <String, String>{};

    void hfPart(String kind, String type, List<dynamic> delta, int n) {
      final rels = _Rels();
      final contentW = doc.pageW - (doc.margins.left + doc.margins.right) * DocLayout.ptPerCm;
      final xml = _paragraphs(parseDelta(delta), ctx, rels, hf: true, maxImageW: contentW);
      final root = kind == 'header' ? 'hdr' : 'ftr';
      final name = '$kind$n.xml';
      out['word/$name'] = utf8.encode(
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?><w:$root $_ns>$xml</w:$root>',
      );
      if (rels.items.isNotEmpty) {
        out['word/_rels/$name.rels'] = utf8.encode(rels.toXml(_imgRel));
      }
      overrides.write(
        '<Override PartName="/word/$name" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.$kind+xml"/>',
      );
      final relId = 'rId${kind[0].toUpperCase()}$n';
      docRels.items[relId] = name;
      hfRefs['$kind-$type'] = relId;
    }

    // Kopf-/Fußzeilen zuerst (sie nutzen dieselben Bild-IDs)
    final hdrTypes = <(String, String, List<dynamic>, int)>[];
    if (doc.header.isNotEmpty || doc.firstDiff) hdrTypes.add(('header', 'default', doc.header, 1));
    if (doc.firstDiff) hdrTypes.add(('header', 'first', doc.headerFirst, 2));
    if (doc.footer.isNotEmpty || doc.firstDiff) hdrTypes.add(('footer', 'default', doc.footer, 1));
    if (doc.firstDiff) hdrTypes.add(('footer', 'first', doc.footerFirst, 2));
    for (final h in hdrTypes) {
      hfPart(h.$1, h.$2, h.$3, h.$4);
    }

    final docXml = documentXml(
      parseDelta(doc.delta),
      doc.margins,
      doc: doc,
      ctx: ctx,
      rels: docRels,
      hfRefs: hfRefs,
    );
    out['word/document.xml'] = utf8.encode(docXml);

    if (ctx.footnotes.isNotEmpty) {
      final fn = StringBuffer(
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?><w:footnotes $_ns>'
        '<w:footnote w:type="separator" w:id="-1"><w:p><w:r><w:separator/></w:r></w:p></w:footnote>'
        '<w:footnote w:type="continuationSeparator" w:id="0"><w:p><w:r><w:continuationSeparator/></w:r></w:p></w:footnote>',
      );
      for (var i = 0; i < ctx.footnotes.length; i++) {
        fn.write(
          '<w:footnote w:id="${i + 1}"><w:p><w:r><w:rPr><w:vertAlign w:val="superscript"/></w:rPr><w:footnoteRef/></w:r>'
          '<w:r><w:rPr><w:sz w:val="18"/></w:rPr><w:t xml:space="preserve"> ${_esc(ctx.footnotes[i])}</w:t></w:r></w:p></w:footnote>',
        );
      }
      fn.write('</w:footnotes>');
      out['word/footnotes.xml'] = utf8.encode(fn.toString());
      docRels.items['rIdFootnotes'] = 'footnotes.xml';
      overrides.write(
        '<Override PartName="/word/footnotes.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.footnotes+xml"/>',
      );
    }

    if (doc.trackChanges) {
      out['word/settings.xml'] = utf8.encode(
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?><w:settings $_ns><w:trackRevisions/></w:settings>',
      );
      docRels.items['rIdSettings'] = 'settings.xml';
      overrides.write('<Override PartName="/word/settings.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.settings+xml"/>');
    }

    if (ctx.comments.isNotEmpty) {
      final cm = StringBuffer('<?xml version="1.0" encoding="UTF-8" standalone="yes"?><w:comments $_ns>');
      for (var i = 0; i < ctx.comments.length; i++) {
        final c = docComment(ctx.comments[i]);
        cm.write('<w:comment w:id="$i" w:author="${_esc(c.author.isEmpty ? 'Feder' : c.author)}">');
        for (final line in c.text.split('\n')) {
          cm.write('<w:p><w:r><w:t xml:space="preserve">${_esc(line)}</w:t></w:r></w:p>');
        }
        cm.write('</w:comment>');
      }
      cm.write('</w:comments>');
      out['word/comments.xml'] = utf8.encode(cm.toString());
      docRels.items['rIdComments'] = 'comments.xml';
      overrides.write('<Override PartName="/word/comments.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.comments+xml"/>');
    }

    if (doc.styles.isNotEmpty) {
      out['word/styles.xml'] = utf8.encode(_stylesXml(doc.styles));
      docRels.items['rIdStyles'] = 'styles.xml';
      overrides.write('<Override PartName="/word/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.styles+xml"/>');
    }

    final relXml = StringBuffer(
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">',
    );
    for (final e in docRels.items.entries) {
      final isHf = e.value.startsWith('header') || e.value.startsWith('footer');
      final type = e.value == 'footnotes.xml'
          ? 'http://schemas.openxmlformats.org/officeDocument/2006/relationships/footnotes'
          : e.value == 'styles.xml'
          ? 'http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles'
          : e.value == 'settings.xml'
          ? 'http://schemas.openxmlformats.org/officeDocument/2006/relationships/settings'
          : e.value == 'comments.xml'
          ? 'http://schemas.openxmlformats.org/officeDocument/2006/relationships/comments'
          : isHf
          ? 'http://schemas.openxmlformats.org/officeDocument/2006/relationships/${e.value.startsWith('header') ? 'header' : 'footer'}'
          : _imgRel;
      relXml.write('<Relationship Id="${e.key}" Type="$type" Target="${e.value}"/>');
    }
    relXml.write('</Relationships>');
    out['word/_rels/document.xml.rels'] = utf8.encode(relXml.toString());

    for (final e in ctx.media.entries) {
      final meta = doc.images[e.key];
      if (meta != null) out['word/media/${e.value}'] = meta.data;
    }

    out['[Content_Types].xml'] = utf8.encode(
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
      '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
      '<Default Extension="xml" ContentType="application/xml"/>'
      '<Default Extension="jpg" ContentType="image/jpeg"/>'
      '<Default Extension="png" ContentType="image/png"/>'
      '<Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/>'
      '$overrides</Types>',
    );
    out['_rels/.rels'] = utf8.encode(
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
      '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/>'
      '</Relationships>',
    );
    return out;
  }

  /// Die .docx-Datei im Speicher (ohne Zwischendatei).
  static Uint8List bytes(FederDoc doc) {
    final archive = Archive();
    for (final e in parts(doc).entries) {
      archive.addFile(ArchiveFile(e.key, e.value.length, e.value));
    }
    return Uint8List.fromList(ZipEncoder().encode(archive));
  }

  /// Erstellt die .docx-Datei und gibt sie zurück.
  static Future<File> build(String title, FederDoc doc) async {
    final tmp = await getTemporaryDirectory();
    final work = Directory('${tmp.path}/docx_${DateTime.now().microsecondsSinceEpoch}')
      ..createSync(recursive: true);
    final safe = title.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
    final out = '${tmp.path}/$safe.docx';
    try {
      final files = parts(doc);
      if (File(out).existsSync()) File(out).deleteSync();
      final encoder = ZipFileEncoder()..create(out);
      var i = 0;
      for (final e in files.entries) {
        final f = File('${work.path}/part_${i++}');
        await f.writeAsBytes(e.value);
        await encoder.addFile(f, e.key);
      }
      await encoder.close();
    } finally {
      work.deleteSync(recursive: true);
    }
    return File(out);
  }
}

// ----------------------------------------------------------------- PDF

abstract class PdfExport {
  static const _files = {
    'LiberationSans': 'assets/fonts/liberation/LiberationSans',
    'LiberationSerif': 'assets/fonts/liberation/LiberationSerif',
    'LiberationMono': 'assets/fonts/liberation/LiberationMono',
    'Carlito': 'assets/fonts/carlito/Carlito',
  };

  static final _cache = <String, List<pw.Font>>{};

  /// [Regular, Bold, Italic, BoldItalic]
  static Future<List<pw.Font>> _family(String name) async {
    final key = _files.containsKey(name) ? name : DocDefaults.defaultFont;
    final cached = _cache[key];
    if (cached != null) return cached;
    final base = _files[key]!;
    final fonts = <pw.Font>[];
    for (final suffix in ['Regular', 'Bold', 'Italic', 'BoldItalic']) {
      fonts.add(pw.Font.ttf(await rootBundle.load('$base-$suffix.ttf')));
    }
    return _cache[key] = fonts;
  }

  static pw.Widget _pdfShape(DocShape s, double w, double h, List<pw.Font> fonts) {
    PdfColor clr(int c) => PdfColor.fromInt(c);
    void paint(PdfGraphics g, PdfPoint size) {
      // Ursprung im PDF ist unten links.
      final w = size.x, h = size.y;
      void finish() {
        final fill = s.fill != null && !s.isLine, line = s.line != null;
        if (fill) g.setFillColor(clr(s.fill!));
        if (line) {
          g
            ..setStrokeColor(clr(s.line!))
            ..setLineWidth(s.lineWidth);
        }
        if (fill && line) {
          g.fillAndStrokePath();
        } else if (fill) {
          g.fillPath();
        } else if (line) {
          g.strokePath();
        }
      }

      if (s.isLine) {
        if (s.line == null) return;
        final flat = h <= 4;
        final ax = 0.0, ay = flat ? h / 2 : (s.flip ? 0.0 : h);
        final bx = w, by = flat ? h / 2 : (s.flip ? h : 0.0);
        g.drawLine(ax, ay, bx, by);
        finish();
        if (s.kind == 'lineArrow') {
          final dir = math.atan2(by - ay, bx - ax);
          final len = 6 + s.lineWidth * 2;
          g
            ..moveTo(bx, by)
            ..lineTo(bx - len * math.cos(dir - 0.45), by - len * math.sin(dir - 0.45))
            ..lineTo(bx - len * math.cos(dir + 0.45), by - len * math.sin(dir + 0.45))
            ..closePath()
            ..setFillColor(clr(s.line!))
            ..fillPath();
        }
        return;
      }
      final points = DocShape.outline(s.kind);
      if (points != null) {
        g.moveTo(points.first.$1 * w, (1 - points.first.$2) * h);
        for (final (x, y) in points.skip(1)) {
          g.lineTo(x * w, (1 - y) * h);
        }
        g.closePath();
      } else if (s.kind == 'ellipse') {
        g.drawEllipse(w / 2, h / 2, w / 2, h / 2);
      } else if (s.kind == 'round') {
        final r = math.min(w, h) / 6;
        g.drawRRect(0, 0, w, h, r, r);
      } else {
        g.drawRect(0, 0, w, h);
      }
      finish();
    }

    return pw.SizedBox(
      width: w,
      height: h,
      child: pw.Stack(
        children: [
          pw.Positioned.fill(child: pw.CustomPaint(size: PdfPoint(w, h), painter: paint)),
          if (!s.isLine && s.text.isNotEmpty)
            pw.Positioned.fill(
              child: pw.Container(
                padding: const pw.EdgeInsets.symmetric(horizontal: 7.2, vertical: 3.6),
                alignment: s.kind == 'textbox' ? pw.Alignment.topLeft : pw.Alignment.center,
                child: pw.SizedBox(
                  width: double.infinity,
                  child: pw.Text(
                    s.text,
                    textAlign: switch (s.align) {
                      'center' => pw.TextAlign.center,
                      'right' => pw.TextAlign.right,
                      _ => pw.TextAlign.left,
                    },
                    style: pw.TextStyle(font: fonts[(s.bold ? 1 : 0) + (s.italic ? 2 : 0)], fontSize: s.size, color: clr(s.color)),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  /// Erzeugt das PDF aus demselben Seitenlayout wie der Editor: gleiche
  /// Zeilenumbrüche, gleiche Seiten, gleicher Textumfluss um Bilder.
  static Future<Uint8List> build(FederDoc doc, {bool withInk = true}) async {
    final fonts = <String, List<pw.Font>>{
      for (final name in _files.keys) name: await _family(name),
    };
    final layout = DocLayout.build(doc);
    final provider = <DocImage, pw.MemoryImage>{};

    pw.Widget picture(DocImage meta, double w, double h) {
      final pw.Widget box;
      if (meta.shape != null) {
        box = _pdfShape(meta.shape!, w, h, fonts[DocDefaults.defaultFont]!);
      } else {
        final img = provider[meta] ??= pw.MemoryImage(meta.data);
        box = pw.SizedBox(width: w, height: h, child: pw.Image(img, fit: pw.BoxFit.fill));
      }
      // Im PDF dreht ein positiver Winkel gegen den Uhrzeigersinn.
      return meta.rot == 0 ? box : pw.Transform.rotate(angle: -meta.rot * math.pi / 180, child: box);
    }

    final pdf = pw.Document();
    final left = layout.left;
    for (var pg = 0; pg < layout.pages.length; pg++) {
      final texts = <({PlacedText t, double x, double y})>[];
      final decos = <({PlacedDeco d, double x, double y})>[];
      final marks = <({String text, double x, double y})>[];
      final imgs = <({DocImage meta, Rect rect})>[];
      final cellRects = <({Rect rect, bool fill})>[];

      late void Function(TableLayout, double, double) addTable;
      late void Function(DocImage, Rect) addObjTable;

      void addPara(LaidPara lp, int from, int to, double ox, double oy) {
        final tl = lp.table;
        if (tl != null && from == 0) addTable(tl, ox, oy);
        final pt = paraText(lp, from, to);
        for (final w in pt.words) {
          texts.add((t: w, x: ox, y: oy));
        }
        for (final d in pt.decos) {
          decos.add((d: d, x: ox, y: oy));
        }
        for (final im in lp.images) {
          if (im.free) continue;
          final meta = doc.images[im.id];
          if (meta == null) continue;
          if (meta.rows != null) {
            addObjTable(meta, im.rect.shift(Offset(ox, oy)));
            continue;
          }
          final j = lp.lineAtY(im.rect.center.dy);
          if (j < from || j >= to) continue;
          imgs.add((meta: meta, rect: im.rect.shift(Offset(ox, oy))));
        }
      }

      addTable = (TableLayout tl, double ox, double oy) {
        for (final c in tl.cells) {
          cellRects.add((rect: c.rect.shift(Offset(ox, oy)), fill: tl.header));
          for (var i = 0; i < c.paras.length; i++) {
            final cp = c.paras[i];
            addPara(
              cp,
              0,
              cp.lineHeights.length,
              ox + c.rect.left + TableLayout.pad,
              oy + c.rect.top + TableLayout.pad + c.ys[i],
            );
          }
        }
      };
      addObjTable = (DocImage meta, Rect rect) {
        final t = DocLayout.objTable(meta);
        for (var i = 0; i < t.rows.length; i++) {
          addTable(t.rows[i], rect.left, rect.top + t.ys[i]);
        }
      };

      for (final part in layout.pages[pg].parts) {
        final lp = layout.paras[part.para];
        final ox = left + part.dx + lp.x;
        final oy = part.y - part.paintOffset;
        addPara(lp, part.firstLine, part.endLine, ox, oy);
        if (lp.marker != null && part.firstLine == 0) {
          final mk = switch (lp.marker) {
            '☑' => '[x]',
            '☐' => '[ ]',
            final String o => o,
            _ => '',
          };
          marks.add((text: mk, x: left + part.dx + lp.markerX, y: part.y + lineBaseline(lp, 0)));
        }
      }
      // Fußnoten am Seitenende: Trennlinie und gesetzte Absätze
      final pnotes = layout.pages[pg].notes;
      for (final dx in {for (final n in pnotes) n.dx}) {
        final top = layout.notesTop(pg, dx);
        decos.add((d: PlacedDeco(left + dx, left + dx + layout.columnW * 0.3, top + fnSep / 2, 0.5, 0xFF000000), x: 0, y: 0));
        var yy = top + fnSep;
        for (final n in pnotes.where((n) => n.dx == dx)) {
          addPara(n.lp, 0, n.lp.lineHeights.length, left + dx, yy);
          yy += n.height;
        }
      }
      for (final footer in [false, true]) {
        final hf = layout.hfLayoutFor(footer, pg);
        final originY = footer ? doc.pageH - DocLayout.headerDist - hf.height : DocLayout.headerDist;
        for (var i = 0; i < hf.paras.length; i++) {
          final lp = hf.paras[i];
          addPara(lp, 0, lp.lineHeights.length, left + lp.x, originY + hf.ys[i]);
        }
      }
      final free = <PlacedImage>[
        ...layout.hfFree(false, pg),
        ...layout.hfFree(true, pg),
        ...layout.pages[pg].free,
      ];
      for (final f in free) {
        final meta = doc.images[f.id];
        if (meta == null) continue;
        if (meta.rows != null) {
          addObjTable(meta, f.rect);
        } else {
          imgs.add((meta: meta, rect: f.rect));
        }
      }

      pdf.addPage(
        pw.Page(
          pageFormat: PdfPageFormat(doc.pageW, doc.pageH),
          margin: pw.EdgeInsets.zero,
          build: (ctx) {
            pw.Font fontOf(DocRun r, bool bold) {
              final fam = fonts[r.font] ?? fonts[DocDefaults.defaultFont]!;
              return fam[(bold ? 1 : 0) + (r.italic ? 2 : 0)];
            }

            return pw.SizedBox(
              width: doc.pageW,
              height: doc.pageH,
              child: pw.Stack(
                overflow: pw.Overflow.visible,
                children: [
                  pw.CustomPaint(
                    size: PdfPoint(doc.pageW, doc.pageH),
                    painter: (canvas, size) {
                      for (final c in cellRects) {
                        final r = c.rect;
                        if (c.fill) {
                          canvas
                            ..setFillColor(PdfColor.fromInt(0xFFEAEEF3))
                            ..drawRect(r.left, size.y - r.bottom, r.width, r.height)
                            ..fillPath();
                        }
                        canvas
                          ..setStrokeColor(PdfColor.fromInt(0xFF6B7280))
                          ..setLineWidth(0.6)
                          ..drawRect(r.left, size.y - r.bottom, r.width, r.height)
                          ..strokePath();
                      }
                      for (final e in decos) {
                        if (!e.d.fill) continue;
                        canvas
                          ..setFillColor(PdfColor.fromInt(e.d.color ?? 0xFFFFFF00))
                          ..drawRect(e.x + e.d.x1, size.y - (e.y + e.d.y + e.d.width), e.d.x2 - e.d.x1, e.d.width)
                          ..fillPath();
                      }
                      for (final e in texts) {
                        final r = e.t.run;
                        canvas.setFillColor(r.color == null ? PdfColors.black : PdfColor.fromInt(r.color!));
                        canvas.drawString(
                          fontOf(r, e.t.bold).getFont(ctx),
                          e.t.size,
                          e.t.text,
                          e.x + e.t.x,
                          size.y - (e.y + e.t.baseline),
                        );
                      }
                      for (final m in marks) {
                        canvas.setFillColor(PdfColors.black);
                        canvas.drawString(
                          fonts[DocDefaults.defaultFont]![0].getFont(ctx),
                          DocDefaults.fontSize,
                          m.text,
                          m.x,
                          size.y - m.y,
                        );
                      }
                      for (final e in decos) {
                        if (e.d.fill) continue;
                        canvas
                          ..setStrokeColor(e.d.color == null ? PdfColors.black : PdfColor.fromInt(e.d.color!))
                          ..setLineWidth(e.d.width)
                          ..drawLine(e.x + e.d.x1, size.y - (e.y + e.d.y), e.x + e.d.x2, size.y - (e.y + e.d.y))
                          ..strokePath();
                      }
                    },
                  ),
                  for (final im in imgs)
                    () {
                      // pw.Transform meldet die Größe des gedrehten Umrisses:
                      // nach dessen Mitte ausrichten, nicht nach der Ecke.
                      final a = im.meta.rot * math.pi / 180;
                      final bw = im.rect.width * math.cos(a).abs() + im.rect.height * math.sin(a).abs();
                      final bh = im.rect.width * math.sin(a).abs() + im.rect.height * math.cos(a).abs();
                      return pw.Positioned(
                        left: im.rect.center.dx - bw / 2,
                        top: im.rect.center.dy - bh / 2,
                        child: picture(im.meta, im.rect.width, im.rect.height),
                      );
                    }(),
                  // Zeichenebene (Unterschrift, Markierung): als Vektorlinien fest in
                  // den Seiteninhalt geschrieben, nicht als abtrennbare Anmerkung.
                  if (withInk && (doc.ink[pg]?.isNotEmpty ?? false))
                    pw.CustomPaint(
                      size: PdfPoint(doc.pageW, doc.pageH),
                      painter: (canvas, size) {
                        for (final st in doc.ink[pg]!) {
                          final v = st.pts;
                          if (v.length < 2) continue;
                          canvas
                            ..saveContext()
                            ..setGraphicState(PdfGraphicState(opacity: st.marker ? 0.38 : 1, strokeOpacity: st.marker ? 0.38 : 1))
                            ..setStrokeColor(PdfColor.fromInt(st.color))
                            ..setLineWidth(st.w)
                            ..setLineCap(st.marker ? PdfLineCap.butt : PdfLineCap.round)
                            ..setLineJoin(PdfLineJoin.round)
                            ..moveTo(v[0], size.y - v[1]);
                          if (v.length < 4) {
                            canvas.lineTo(v[0] + 0.01, size.y - v[1]);
                          }
                          for (var i = 2; i + 1 < v.length; i += 2) {
                            canvas.lineTo(v[i], size.y - v[i + 1]);
                          }
                          canvas
                            ..strokePath()
                            ..restoreContext();
                        }
                      },
                    ),
                ],
              ),
            );
          },
        ),
      );
    }
    return pdf.save();
  }
}
