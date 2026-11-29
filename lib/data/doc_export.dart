import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:archive/archive_io.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:saber/data/doc_layout.dart';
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
  });

  final String text;
  final bool bold, italic, underline, strike;
  final double? size;
  final String? font;

  /// Textfarbe als ARGB-Zahl.
  final int? color;

  /// Bild-ID, wenn dieses Zeichen ein eingebettetes Bild ist.
  final String? image;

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
  int? header; // 1–3
  String? list; // bullet, ordered, checked, unchecked
  int indent = 0;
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
    if (insert is Map) {
      final id = insert[docImageEmbed];
      if (id is String) cur.runs.add(DocRun('\uFFFC', image: id));
      continue;
    }
    if (insert is! String) continue;
    final attrs = (op['attributes'] as Map?)?.cast<String, dynamic>() ?? {};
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
          ),
        );
      }
      if (i < parts.length - 1) {
        cur
          ..align = attrs['align'] as String?
          ..header = attrs['header'] as int?
          ..list = attrs['list'] as String?
          ..indent = (attrs['indent'] as int?) ?? 0;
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
    if (op is Map && op['insert'] is String) {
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

  /// Bild-ID → Dateiname in `word/media/`.
  final media = <String, String>{};
  var _drawingId = 0;

  int nextDrawing() => ++_drawingId;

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

  static String _rpr(DocPara para, DocRun run) {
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
    return rpr.toString();
  }

  static String _runXml(DocPara para, DocRun run, {String? textOverride}) {
    final out = StringBuffer('<w:r><w:rPr>${_rpr(para, run)}</w:rPr>');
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

  static final _token = RegExp(r'\{Seiten?\}');

  /// Text mit Seitenzahl-Feldern (für Kopf-/Fußzeilen).
  static String _fieldRuns(DocPara para, DocRun run) {
    final out = StringBuffer();
    var pos = 0;
    for (final m in _token.allMatches(run.text)) {
      if (m.start > pos) out.write(_runXml(para, run, textOverride: run.text.substring(pos, m.start)));
      final instr = m.group(0) == '{Seite}' ? 'PAGE' : 'NUMPAGES';
      out.write(
        '<w:fldSimple w:instr=" $instr "><w:r><w:rPr>${_rpr(para, run)}</w:rPr><w:t>1</w:t></w:r></w:fldSimple>',
      );
      pos = m.end;
    }
    if (pos < run.text.length) out.write(_runXml(para, run, textOverride: run.text.substring(pos)));
    return out.toString();
  }

  static String _drawing(DocImage m, String relId, int n) {
    final cx = (m.wPt * 12700).round();
    final cy = (m.hPt * 12700).round();
    final rot = (m.rot * 60000).round();
    final graphic =
        '<a:graphic xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main">'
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
    double maxImageW = 10000,
  }) {
    final body = StringBuffer();
    var counter = 0;
    for (final para in paras) {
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
      final ppr = StringBuffer('<w:pPr>')
        ..write(
          hf
              ? '<w:spacing w:before="0" w:after="0" w:line="276" w:lineRule="auto"/>'
              : '<w:spacing w:after="120" w:line="276" w:lineRule="auto"/>',
        );
      if (left > 0 || prefix != null) {
        ppr.write(
          prefix != null
              ? '<w:ind w:left="$left" w:hanging="360"/>'
              : '<w:ind w:left="$left"/>',
        );
      }
      if (jc != null) ppr.write('<w:jc w:val="$jc"/>');
      ppr.write('</w:pPr>');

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
        final id = run.image;
        if (id != null) {
          final meta = ctx.images[id];
          if (meta == null) continue;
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
          );
          final rel = rels.image(ctx, id);
          body.write('<w:r>${_drawing(shown, rel, ctx.nextDrawing())}</w:r>');
        } else if (hf && run.text.contains('{Seite')) {
          body.write(_fieldRuns(para, run));
        } else {
          body.write(_runXml(para, run));
        }
      }
      body.write('</w:p>');
    }
    if (paras.isEmpty) body.write('<w:p/>');
    return body.toString();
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
    final contentW = DocLayout.pageW - (m.left + m.right) * DocLayout.ptPerCm;
    final body = StringBuffer(_paragraphs(paras, c, r, maxImageW: contentW));
    body.write('<w:sectPr>');
    for (final e in hfRefs.entries) {
      // Schlüssel: header-default, header-first, footer-default, footer-first
      final parts = e.key.split('-');
      body.write('<w:${parts[0]}Reference w:type="${parts[1]}" r:id="${e.value}"/>');
    }
    body.write(
      '<w:pgSz w:w="11906" w:h="16838"/>'
      '<w:pgMar w:top="${_twips(m.top)}" w:right="${_twips(m.right)}" '
      'w:bottom="${_twips(m.bottom)}" w:left="${_twips(m.left)}" '
      'w:header="709" w:footer="709" w:gutter="0"/>'
      '${doc != null && doc.firstDiff ? '<w:titlePg/>' : ''}</w:sectPr>',
    );
    return '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<w:document $_ns><w:body>$body</w:body></w:document>';
  }

  /// Inhalt der .docx-Datei als Dateiname → Bytes.
  static Map<String, List<int>> parts(FederDoc doc) {
    final ctx = _DocxCtx(doc.images);
    final docRels = _Rels();
    final out = <String, List<int>>{};
    final overrides = StringBuffer();
    final hfRefs = <String, String>{};

    void hfPart(String kind, String type, List<dynamic> delta, int n) {
      final rels = _Rels();
      final contentW = DocLayout.pageW - (doc.margins.left + doc.margins.right) * DocLayout.ptPerCm;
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

    final relXml = StringBuffer(
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">',
    );
    for (final e in docRels.items.entries) {
      final isHf = e.value.startsWith('header') || e.value.startsWith('footer');
      final type = isHf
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

  static Future<Uint8List> build(FederDoc doc) async {
    final fonts = <String, List<pw.Font>>{
      for (final name in _files.keys) name: await _family(name),
    };
    final m = doc.margins;
    const cm = PdfPageFormat.cm;
    final contentW = DocLayout.pageW - (m.left + m.right) * DocLayout.ptPerCm;
    final layout = DocLayout.build(doc);
    final provider = <DocImage, pw.MemoryImage>{};

    pw.Widget picture(DocImage meta, double w, double h) {
      final img = provider[meta] ??= pw.MemoryImage(meta.data);
      final box = pw.SizedBox(width: w, height: h, child: pw.Image(img, fit: pw.BoxFit.fill));
      return meta.rot == 0 ? box : pw.Transform.rotate(angle: meta.rot * math.pi / 180, child: box);
    }

    pw.TextStyle styleFor(DocPara para, DocRun run) {
      final f = fonts[run.font] ?? fonts[DocDefaults.defaultFont]!;
      final bold = run.bold || para.header != null;
      final index = (bold ? 1 : 0) + (run.italic ? 2 : 0);
      final size = run.size ?? DocDefaults.headerSizes[para.header] ?? DocDefaults.fontSize;
      final deco = [
        if (run.underline) pw.TextDecoration.underline,
        if (run.strike) pw.TextDecoration.lineThrough,
      ];
      return pw.TextStyle(
        font: f[index],
        fontSize: size,
        color: run.color == null ? null : PdfColor.fromInt(run.color!),
        lineSpacing: size * 0.18,
        decoration: deco.isEmpty ? null : pw.TextDecoration.combine(deco),
      );
    }

    List<pw.Widget> paraWidgets(
      List<DocPara> paras, {
      int? pageNo,
      int? total,
      double after = 6,
      bool lists = true,
    }) {
      final widgets = <pw.Widget>[];
      var counter = 0;
      for (final para in paras) {
        String? prefix;
        if (lists && para.list == 'ordered') {
          counter++;
          prefix = '$counter.';
        } else {
          counter = 0;
          if (lists && para.list == 'bullet') prefix = '•';
          if (lists && para.list == 'checked') prefix = '[x]';
          if (lists && para.list == 'unchecked') prefix = '[ ]';
        }
        final align = switch (para.align) {
          'center' => pw.TextAlign.center,
          'right' => pw.TextAlign.right,
          'justify' => pw.TextAlign.justify,
          _ => pw.TextAlign.left,
        };
        // Freie Bilder werden getrennt gezeichnet
        final runs = [
          for (final r in para.runs)
            // Bilder mit Umfluss stehen im PDF als eigener Block im Text
            if (r.image == null || (doc.images[r.image!]?.isFree == false) || (doc.images[r.image!]?.wrapsText ?? false)) r,
        ];
        if (runs.isEmpty) {
          widgets.add(pw.SizedBox(height: DocDefaults.fontSize * 1.3));
          continue;
        }
        // Absätze mit Bild werden in Text- und Bildteile zerlegt: ein einzelnes
        // RichText mit WidgetSpan ist im pdf-Paket nicht teilbar und sprengt
        // bei langen Absätzen die Seite („Widget won't fit into the page“).
        final maxH = DocLayout.pageH - (m.top + m.bottom) * DocLayout.ptPerCm - 24;
        pw.TextSpan spanOf(List<DocRun> rs) => pw.TextSpan(
          children: [
            for (final run in rs)
              pw.TextSpan(
                text: pageNo == null
                    ? run.text
                    : run.text.replaceAll('{Seite}', '$pageNo').replaceAll('{Seiten}', '$total'),
                style: styleFor(para, run),
              ),
          ],
        );
        final parts = <pw.Widget>[];
        var pending = <DocRun>[];
        void flush() {
          if (pending.isEmpty) return;
          parts.add(pw.RichText(text: spanOf(pending), textAlign: align));
          pending = <DocRun>[];
        }

        for (final run in runs) {
          if (run.image == null) {
            pending.add(run);
            continue;
          }
          flush();
          final meta = doc.images[run.image!]!;
          var w = math.min(meta.wPt, contentW);
          var h = meta.hPt * (w / meta.wPt);
          final rad = meta.rot * math.pi / 180;
          final bound = (w * math.sin(rad).abs()) + (h * math.cos(rad).abs());
          if (bound > maxH) {
            final k = maxH / bound;
            w *= k;
            h *= k;
          }
          final pic = picture(meta, w, h);
          parts.add(
            pw.Align(
              alignment: switch (para.align) {
                'center' => pw.Alignment.center,
                'right' => pw.Alignment.centerRight,
                _ => pw.Alignment.centerLeft,
              },
              child: pic,
            ),
          );
        }
        flush();
        final rich = parts.length == 1
            ? parts.first
            : pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: parts);
        final indentPt = para.indent * DocDefaults.indentCm * cm;
        if (para.indent == 0 && prefix == null) {
          // Teile einzeln einfügen, damit lange Texte über Seiten umbrechen.
          widgets
            ..addAll(parts)
            ..add(pw.SizedBox(height: after));
        } else {
          widgets.add(
            pw.Padding(
              padding: pw.EdgeInsets.only(left: indentPt, bottom: after),
              child: prefix == null
                  ? rich
                  : pw.Row(
                      crossAxisAlignment: pw.CrossAxisAlignment.start,
                      children: [
                        pw.SizedBox(width: 18, child: pw.Text(prefix, style: styleFor(para, para.runs.first))),
                        pw.Expanded(child: rich),
                      ],
                    ),
            ),
          );
        }
      }
      return widgets;
    }

    pw.Widget hfBlock(List<dynamic> delta, int pageNo, int total, double height, {required bool bottom}) {
      final content = delta.isEmpty
          ? <pw.Widget>[]
          : paraWidgets(parseDelta(delta), pageNo: pageNo, total: total, after: 0, lists: false);
      return pw.SizedBox(
        height: math.max(0, height),
        child: pw.Align(
          alignment: bottom ? pw.Alignment.bottomLeft : pw.Alignment.topLeft,
          child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: content),
        ),
      );
    }

    List<dynamic> hdr(int page) => doc.firstDiff && page == 0 ? doc.headerFirst : doc.header;
    List<dynamic> ftr(int page) => doc.firstDiff && page == 0 ? doc.footerFirst : doc.footer;

    final headerDist = DocLayout.headerDist;
    final pageTop = math.min(headerDist, math.min(layout.topOf(0), layout.topOf(1)));
    final pageBottom = math.min(
      headerDist,
      math.min(DocLayout.pageH - layout.bottomOf(0), DocLayout.pageH - layout.bottomOf(1)),
    );

    final body = paraWidgets(parseDelta(doc.delta));

    final pdf = pw.Document();
    pdf.addPage(
      pw.MultiPage(
        maxPages: 2000,
        pageTheme: pw.PageTheme(
          pageFormat: PdfPageFormat.a4,
          margin: pw.EdgeInsets.fromLTRB(m.left * cm, pageTop, m.right * cm, pageBottom),
          buildForeground: (ctx) {
            final page = ctx.pageNumber - 1;
            final placed = <PlacedImage>[
              if (page >= 0 && page < layout.pages.length) ...[
                ...layout.hfFree(false, page),
                ...layout.hfFree(true, page),
                ...layout.pages[page].free.where((f) => !(doc.images[f.id]?.wrapsText ?? false)),
              ],
            ];
            if (placed.isEmpty) return pw.SizedBox();
            return pw.FullPage(
              ignoreMargins: true,
              child: pw.Stack(
                children: [
                  for (final p in placed)
                    if (doc.images[p.id] != null)
                      pw.Positioned(
                        left: p.rect.left,
                        top: p.rect.top,
                        child: picture(doc.images[p.id]!, p.rect.width, p.rect.height),
                      ),
                ],
              ),
            );
          },
        ),
        header: (ctx) {
          final page = ctx.pageNumber - 1;
          return hfBlock(
            hdr(page),
            ctx.pageNumber,
            ctx.pagesCount,
            layout.topOf(page == 0 ? 0 : 1) - pageTop,
            bottom: false,
          );
        },
        footer: (ctx) {
          final page = ctx.pageNumber - 1;
          return hfBlock(
            ftr(page),
            ctx.pageNumber,
            ctx.pagesCount,
            DocLayout.pageH - layout.bottomOf(page == 0 ? 0 : 1) - pageBottom,
            bottom: true,
          );
        },
        build: (context) => body.isEmpty ? [pw.SizedBox()] : body,
      ),
    );
    return pdf.save();
  }
}
