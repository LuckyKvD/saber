import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:saber/data/pptx/pptx_model.dart';
import 'package:saber/data/pptx/pres_fonts.dart';

/// Schreibt eine Präsentation als neue .pptx-Datei mit einem
/// schlichten Folienmaster.
abstract class PptxExport {
  static const _emu = 12700;
  static const _head = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>';
  static const _ns =
      'xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" '
      'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships" '
      'xmlns:p="http://schemas.openxmlformats.org/presentationml/2006/main"';
  static const _rel = 'http://schemas.openxmlformats.org/officeDocument/2006/relationships';
  static const _type = 'application/vnd.openxmlformats-officedocument';
  static const _tree = '<p:nvGrpSpPr><p:cNvPr id="1" name=""/><p:cNvGrpSpPr/><p:nvPr/></p:nvGrpSpPr><p:grpSpPr/>';
  static const _clrMap =
      '<p:clrMap bg1="lt1" tx1="dk1" bg2="lt2" tx2="dk2" accent1="accent1" accent2="accent2" accent3="accent3" '
      'accent4="accent4" accent5="accent5" accent6="accent6" hlink="hlink" folHlink="folHlink"/>';

  static Uint8List build(PptxDeck deck) {
    final zip = Archive();
    void addBytes(String name, List<int> b) => zip.addFile(ArchiveFile(name, b.length, b));
    void add(String name, String xml) => addBytes(name, utf8.encode('$_head$xml'));

    final overrides = StringBuffer();
    void override(String part, String type) => overrides.write('<Override PartName="/$part" ContentType="$_type.$type+xml"/>');

    // Bilder nur einmal ablegen, auch wenn mehrere Folien sie zeigen.
    final media = <Uint8List, String>{};
    final extensions = <String>{};
    String mediaName(Uint8List bytes) => media.putIfAbsent(bytes, () {
      final ext = imageExtension(bytes);
      extensions.add(ext);
      final name = 'image${media.length + 1}.$ext';
      addBytes('ppt/media/$name', bytes);
      return name;
    });

    final hasNotes = deck.slides.any((s) => s.notes.isNotEmpty);
    final slideIds = StringBuffer();
    final presRels = <String>[_relation('rId1', 'slideMaster', 'slideMasters/slideMaster1.xml'), _relation('rId2', 'theme', 'theme/theme1.xml')];
    if (hasNotes) presRels.add(_relation('rId3', 'notesMaster', 'notesMasters/notesMaster1.xml'));

    for (var i = 0; i < deck.slides.length; i++) {
      final n = i + 1;
      final slide = deck.effective(deck.slides[i]);
      final rels = <String>[_relation('rId1', 'slideLayout', '../slideLayouts/slideLayout1.xml')];
      var next = 2;
      String image(Uint8List bytes) {
        final id = 'rId${next++}';
        rels.add(_relation(id, 'image', '../media/${mediaName(bytes)}'));
        return id;
      }

      final background = slide.backgroundImage != null
          ? '<p:bg><p:bgPr><a:blipFill><a:blip r:embed="${image(slide.backgroundImage!)}"/><a:stretch><a:fillRect/></a:stretch></a:blipFill><a:effectLst/></p:bgPr></p:bg>'
          : '<p:bg><p:bgPr>${_solid(slide.background ?? 0xFFFFFFFF)}<a:effectLst/></p:bgPr></p:bg>';
      final shapes = StringBuffer();
      final animated = <(int, String)>[];
      var id = 2;
      for (final s in slide.shapes) {
        if (s.anim.isNotEmpty && s.kind != PptxKind.unsupported) animated.add((id, s.anim));
        switch (s.kind) {
          case PptxKind.image:
            shapes.write(_picture(id++, s, image(s.image!)));
          case PptxKind.table:
            shapes.write(_table(id++, s));
          case PptxKind.text:
          case PptxKind.shape:
            shapes.write(_shape(id++, s));
          case PptxKind.unsupported:
            break;
        }
      }
      if (slide.notes.isNotEmpty) {
        rels.add(_relation('rId${next++}', 'notesSlide', '../notesSlides/notesSlide$n.xml'));
        add('ppt/notesSlides/notesSlide$n.xml', _notes(slide.notes));
        add(
          'ppt/notesSlides/_rels/notesSlide$n.xml.rels',
          _relations([_relation('rId1', 'notesMaster', '../notesMasters/notesMaster1.xml'), _relation('rId2', 'slide', '../slides/slide$n.xml')]),
        );
        override('ppt/notesSlides/notesSlide$n.xml', 'presentationml.notesSlide');
      }
      add('ppt/slides/slide$n.xml', '<p:sld $_ns><p:cSld>$background<p:spTree>$_tree$shapes</p:spTree></p:cSld><p:clrMapOvr><a:masterClrMapping/></p:clrMapOvr>${_transition(slide.transition)}${_timing(animated)}</p:sld>');
      add('ppt/slides/_rels/slide$n.xml.rels', _relations(rels));
      override('ppt/slides/slide$n.xml', 'presentationml.slide');
      slideIds.write('<p:sldId id="${255 + n}" r:id="rId${100 + n}"/>');
      presRels.add(_relation('rId${100 + n}', 'slide', 'slides/slide$n.xml'));
    }

    add(
      'ppt/presentation.xml',
      '<p:presentation $_ns><p:sldMasterIdLst><p:sldMasterId id="2147483648" r:id="rId1"/></p:sldMasterIdLst>'
      '${hasNotes ? '<p:notesMasterIdLst><p:notesMasterId r:id="rId3"/></p:notesMasterIdLst>' : ''}'
      '<p:sldIdLst>$slideIds</p:sldIdLst><p:sldSz cx="${_e(deck.width)}" cy="${_e(deck.height)}"/><p:notesSz cx="6858000" cy="9144000"/></p:presentation>',
    );
    add('ppt/_rels/presentation.xml.rels', _relations(presRels));
    override('ppt/presentation.xml', 'presentationml.presentation.main');

    add(
      'ppt/slideMasters/slideMaster1.xml',
      '<p:sldMaster $_ns><p:cSld><p:spTree>$_tree</p:spTree></p:cSld>$_clrMap'
      '<p:sldLayoutIdLst><p:sldLayoutId id="2147483649" r:id="rId1"/></p:sldLayoutIdLst></p:sldMaster>',
    );
    add(
      'ppt/slideMasters/_rels/slideMaster1.xml.rels',
      _relations([_relation('rId1', 'slideLayout', '../slideLayouts/slideLayout1.xml'), _relation('rId2', 'theme', '../theme/theme1.xml')]),
    );
    override('ppt/slideMasters/slideMaster1.xml', 'presentationml.slideMaster');
    add(
      'ppt/slideLayouts/slideLayout1.xml',
      '<p:sldLayout $_ns type="blank"><p:cSld name="Leer"><p:spTree>$_tree</p:spTree></p:cSld><p:clrMapOvr><a:masterClrMapping/></p:clrMapOvr></p:sldLayout>',
    );
    add('ppt/slideLayouts/_rels/slideLayout1.xml.rels', _relations([_relation('rId1', 'slideMaster', '../slideMasters/slideMaster1.xml')]));
    override('ppt/slideLayouts/slideLayout1.xml', 'presentationml.slideLayout');
    add('ppt/theme/theme1.xml', _theme());
    override('ppt/theme/theme1.xml', 'theme');

    if (hasNotes) {
      add('ppt/notesMasters/notesMaster1.xml', '<p:notesMaster $_ns><p:cSld><p:spTree>$_tree</p:spTree></p:cSld>$_clrMap</p:notesMaster>');
      add('ppt/notesMasters/_rels/notesMaster1.xml.rels', _relations([_relation('rId1', 'theme', '../theme/theme2.xml')]));
      override('ppt/notesMasters/notesMaster1.xml', 'presentationml.notesMaster');
      add('ppt/theme/theme2.xml', _theme());
      override('ppt/theme/theme2.xml', 'theme');
    }

    add('_rels/.rels', _relations([_relation('rId1', 'officeDocument', 'ppt/presentation.xml')]));
    final defaults = StringBuffer(
      '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
      '<Default Extension="xml" ContentType="application/xml"/>',
    );
    for (final e in extensions) {
      defaults.write('<Default Extension="$e" ContentType="image/${e == 'jpg' ? 'jpeg' : e}"/>');
    }
    add('[Content_Types].xml', '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">$defaults$overrides</Types>');
    return Uint8List.fromList(ZipEncoder().encode(zip));
  }

  static String _transition(String t) => switch (t) {
    'fade' => '<p:transition><p:fade/></p:transition>',
    'push' => '<p:transition><p:push dir="l"/></p:transition>',
    'wipe' => '<p:transition><p:wipe dir="l"/></p:transition>',
    'fallin' => '<p:transition><p:cover dir="d"/></p:transition>',
    'fallout' => '<p:transition><p:pull dir="d"/></p:transition>',
    // Würfel und Umblättern kennen erst neuere Programme; ältere zeigen den Ersatz.
    'cube' => _newer('p14', 'http://schemas.microsoft.com/office/powerpoint/2010/main', '<p14:prism/>', '<p:push dir="l"/>'),
    'page' => _newer('p15', 'http://schemas.microsoft.com/office/powerpoint/2012/main', '<p15:prstTrans prst="pageCurlSingle"/>', '<p:wipe dir="l"/>'),
    _ => '',
  };

  static String _newer(String prefix, String ns, String effect, String fallback) =>
      '<mc:AlternateContent xmlns:mc="http://schemas.openxmlformats.org/markup-compatibility/2006">'
      '<mc:Choice xmlns:$prefix="$ns" Requires="$prefix"><p:transition spd="slow">$effect</p:transition></mc:Choice>'
      '<mc:Fallback><p:transition spd="slow">$fallback</p:transition></mc:Fallback></mc:AlternateContent>';

  /// Animationen: je Antippen erscheint ein Objekt.
  static String _timing(List<(int, String)> animated) {
    if (animated.isEmpty) return '';
    var n = 2;
    String visible(int shape) =>
        '<p:set><p:cBhvr><p:cTn id="${++n}" dur="1" fill="hold"><p:stCondLst><p:cond delay="0"/></p:stCondLst></p:cTn>'
        '<p:tgtEl><p:spTgt spid="$shape"/></p:tgtEl><p:attrNameLst><p:attrName>style.visibility</p:attrName></p:attrNameLst></p:cBhvr>'
        '<p:to><p:strVal val="visible"/></p:to></p:set>';
    String move(int shape, String attr, String from, String to) =>
        '<p:anim calcmode="lin" valueType="num"><p:cBhvr additive="base"><p:cTn id="${++n}" dur="500" fill="hold"/>'
        '<p:tgtEl><p:spTgt spid="$shape"/></p:tgtEl><p:attrNameLst><p:attrName>$attr</p:attrName></p:attrNameLst></p:cBhvr>'
        '<p:tavLst><p:tav tm="0"><p:val><p:strVal val="$from"/></p:val></p:tav><p:tav tm="100000"><p:val><p:strVal val="$to"/></p:val></p:tav></p:tavLst></p:anim>';
    final clicks = StringBuffer();
    for (final (shape, anim) in animated) {
      final preset = switch (anim) { 'fade' => 10, 'fly' => 2, 'rise' => 2, 'zoom' => 23, 'pixel' => 9, _ => 1 };
      final subtype = switch (anim) { 'fly' => 8, 'rise' => 4, 'zoom' => 16, _ => 0 };
      final outer = ++n, middle = ++n, effect = ++n;
      final set = visible(shape);
      final extra = switch (anim) {
        'fade' =>
          '<p:animEffect transition="in" filter="fade"><p:cBhvr><p:cTn id="${++n}" dur="500"/><p:tgtEl><p:spTgt spid="$shape"/></p:tgtEl></p:cBhvr></p:animEffect>',
        'fly' => '${move(shape, 'ppt_x', '0-#ppt_w/2', '#ppt_x')}${move(shape, 'ppt_y', '#ppt_y', '#ppt_y')}',
        'rise' => '${move(shape, 'ppt_x', '#ppt_x', '#ppt_x')}${move(shape, 'ppt_y', '1+#ppt_h/2', '#ppt_y')}',
        'zoom' => '${move(shape, 'ppt_w', '0', '#ppt_w')}${move(shape, 'ppt_h', '0', '#ppt_h')}',
        'pixel' =>
          '<p:animEffect transition="in" filter="dissolve"><p:cBhvr><p:cTn id="${++n}" dur="500"/><p:tgtEl><p:spTgt spid="$shape"/></p:tgtEl></p:cBhvr></p:animEffect>',
        _ => '',
      };
      clicks.write(
        '<p:par><p:cTn id="$outer" fill="hold"><p:stCondLst><p:cond delay="indefinite"/></p:stCondLst><p:childTnLst>'
        '<p:par><p:cTn id="$middle" fill="hold"><p:stCondLst><p:cond delay="0"/></p:stCondLst><p:childTnLst>'
        '<p:par><p:cTn id="$effect" presetID="$preset" presetClass="entr" presetSubtype="$subtype" fill="hold" nodeType="clickEffect">'
        '<p:stCondLst><p:cond delay="0"/></p:stCondLst><p:childTnLst>$set$extra</p:childTnLst></p:cTn></p:par>'
        '</p:childTnLst></p:cTn></p:par></p:childTnLst></p:cTn></p:par>',
      );
    }
    return '<p:timing><p:tnLst><p:par><p:cTn id="1" dur="indefinite" restart="never" nodeType="tmRoot"><p:childTnLst>'
        '<p:seq concurrent="1" nextAc="seek"><p:cTn id="2" dur="indefinite" nodeType="mainSeq"><p:childTnLst>$clicks</p:childTnLst></p:cTn>'
        '<p:prevCondLst><p:cond evt="onPrev" delay="0"><p:tgtEl><p:sldTgt/></p:tgtEl></p:cond></p:prevCondLst>'
        '<p:nextCondLst><p:cond evt="onNext" delay="0"><p:tgtEl><p:sldTgt/></p:tgtEl></p:cond></p:nextCondLst>'
        '</p:seq></p:childTnLst></p:cTn></p:par></p:tnLst></p:timing>';
  }

  static String imageExtension(Uint8List b) {
    if (b.length > 3 && b[0] == 0x89 && b[1] == 0x50) return 'png';
    if (b.length > 3 && b[0] == 0x47 && b[1] == 0x49) return 'gif';
    if (b.length > 3 && b[0] == 0x42 && b[1] == 0x4D) return 'bmp';
    if (b.length > 11 && b[0] == 0x52 && b[8] == 0x57) return 'webp';
    return 'jpg';
  }

  static String _relation(String id, String type, String target) => '<Relationship Id="$id" Type="$_rel/$type" Target="$target"/>';

  static String _relations(List<String> r) => '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">${r.join()}</Relationships>';

  static int _e(double pt) => (pt * _emu).round();

  static String _esc(String s) => s
      .replaceAll(RegExp(r'[\u0000-\u0008\u000B\u000C\u000E-\u001F]'), '')
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;')
      .replaceAll('"', '&quot;');

  static String _solid(int argb) {
    final alpha = (argb >> 24) & 0xFF;
    final rgb = (argb & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase();
    final a = alpha == 0xFF ? '' : '<a:alpha val="${(alpha / 255 * 100000).round()}"/>';
    return '<a:solidFill><a:srgbClr val="$rgb">$a</a:srgbClr></a:solidFill>';
  }

  static String _xfrm(PptxShape s, {String tag = 'a:xfrm'}) {
    final rot = s.rot == 0 ? '' : ' rot="${(s.rot * 60000).round()}"';
    return '<$tag$rot><a:off x="${_e(s.x)}" y="${_e(s.y)}"/><a:ext cx="${_e(s.w < 0 ? 0 : s.w)}" cy="${_e(s.h < 0 ? 0 : s.h)}"/></$tag>';
  }

  static String _shape(int id, PptxShape s) {
    final geom = const {'rect', 'roundRect', 'ellipse', 'line'}.contains(s.geom) ? s.geom : 'rect';
    final fill = s.fill == null ? '<a:noFill/>' : _solid(s.fill!);
    final line = s.line == null ? '' : '<a:ln w="${_e(s.lineWidth)}">${_solid(s.line!)}</a:ln>';
    final ins = s.insets;
    final text = geom == 'line'
        ? ''
        : '<p:txBody><a:bodyPr wrap="square" lIns="${_e(ins[0])}" tIns="${_e(ins[1])}" rIns="${_e(ins[2])}" bIns="${_e(ins[3])}" anchor="${s.anchor}"><a:normAutofit/></a:bodyPr><a:lstStyle/>${_paras(s.paras)}</p:txBody>';
    return '<p:sp><p:nvSpPr><p:cNvPr id="$id" name="Objekt $id"/><p:cNvSpPr/><p:nvPr/></p:nvSpPr>'
        '<p:spPr>${_xfrm(s)}<a:prstGeom prst="$geom"><a:avLst/></a:prstGeom>$fill$line</p:spPr>$text</p:sp>';
  }

  static String _paras(List<PptxPara> paras) {
    if (paras.isEmpty) return '<a:p/>';
    final out = StringBuffer();
    for (final p in paras) {
      final align = const ['l', 'ctr', 'r', 'just'][p.align.clamp(0, 3)];
      final size = p.runs.isEmpty ? 18.0 : p.runs.first.size;
      final indent = _e(size * 1.2);
      final marL = _e(p.level * 20.0) + (p.bullet == null ? 0 : indent);
      final String bullet;
      if (p.bullet == null) {
        bullet = '<a:buNone/>';
      } else if (RegExp(r'^\d+\.$').hasMatch(p.bullet!)) {
        bullet = '<a:buAutoNum type="arabicPeriod" startAt="${p.bullet!.substring(0, p.bullet!.length - 1)}"/>';
      } else {
        bullet = '<a:buChar char="${_esc(p.bullet!)}"/>';
      }
      out.write('<a:p><a:pPr marL="$marL" lvl="${p.level.clamp(0, 8)}" indent="${p.bullet == null ? 0 : -indent}" algn="$align">$bullet</a:pPr>');
      for (final r in p.runs) {
        if (r.text.isEmpty) continue;
        out.write('<a:r>${_run('a:rPr', r)}<a:t>${_esc(r.text)}</a:t></a:r>');
      }
      final last = p.runs.isEmpty ? const PptxRun('') : p.runs.last;
      out.write('${_run('a:endParaRPr', last)}</a:p>');
    }
    return out.toString();
  }

  static String _run(String tag, PptxRun r) {
    final size = (r.size * 100).round().clamp(100, 400000);
    return '<$tag lang="de-DE" sz="$size" b="${r.bold ? 1 : 0}" i="${r.italic ? 1 : 0}"${r.underline ? ' u="sng"' : ''}>${_solid(r.color)}${_font(r.font)}</$tag>';
  }

  static String _font(String? family) {
    final name = family == null ? null : PresFonts.officeName(family);
    return name == null ? '' : '<a:latin typeface="$name"/>';
  }

  static String _picture(int id, PptxShape s, String rel) =>
      '<p:pic><p:nvPicPr><p:cNvPr id="$id" name="Bild $id"/><p:cNvPicPr/><p:nvPr/></p:nvPicPr>'
      '<p:blipFill><a:blip r:embed="$rel"/><a:stretch><a:fillRect/></a:stretch></p:blipFill>'
      '<p:spPr>${_xfrm(s)}<a:prstGeom prst="rect"><a:avLst/></a:prstGeom></p:spPr></p:pic>';

  static String _table(int id, PptxShape s) {
    final t = s.table!;
    final grid = [for (final w in t.colWidths) '<a:gridCol w="${_e(w)}"/>'].join();
    final rows = StringBuffer();
    for (final r in t.rows) {
      rows.write('<a:tr h="${_e(r.height <= 0 ? 24 : r.height)}">');
      for (var i = 0; i < t.colWidths.length; i++) {
        final c = i < r.cells.length ? r.cells[i] : const PptxCell([]);
        final span = c.span > 1 ? ' gridSpan="${c.span}"' : '';
        final merged = c.skip ? ' hMerge="1"' : '';
        rows.write('<a:tc$span$merged><a:txBody><a:bodyPr/><a:lstStyle/>${_paras(c.paras)}</a:txBody><a:tcPr>${c.fill == null ? '' : _solid(c.fill!)}</a:tcPr></a:tc>');
      }
      rows.write('</a:tr>');
    }
    return '<p:graphicFrame><p:nvGraphicFramePr><p:cNvPr id="$id" name="Tabelle $id"/><p:cNvGraphicFramePr/><p:nvPr/></p:nvGraphicFramePr>'
        '${_xfrm(s, tag: 'p:xfrm')}<a:graphic><a:graphicData uri="http://schemas.openxmlformats.org/drawingml/2006/table">'
        '<a:tbl><a:tblPr/><a:tblGrid>$grid</a:tblGrid>$rows</a:tbl></a:graphicData></a:graphic></p:graphicFrame>';
  }

  static String _notes(String notes) {
    final paras = [for (final l in notes.split('\n')) '<a:p><a:r><a:rPr lang="de-DE"/><a:t>${_esc(l)}</a:t></a:r></a:p>'].join();
    return '<p:notes $_ns><p:cSld><p:spTree>$_tree<p:sp><p:nvSpPr><p:cNvPr id="2" name="Notizen"/><p:cNvSpPr/><p:nvPr><p:ph type="body" idx="1"/></p:nvPr></p:nvSpPr>'
        '<p:spPr/><p:txBody><a:bodyPr/><a:lstStyle/>$paras</p:txBody></p:sp></p:spTree></p:cSld><p:clrMapOvr><a:masterClrMapping/></p:clrMapOvr></p:notes>';
  }

  static String _theme() {
    const colors = {
      'dk1': '000000', 'lt1': 'FFFFFF', 'dk2': '1F2A44', 'lt2': 'EEECE1', 'accent1': '4472C4', 'accent2': 'ED7D31',
      'accent3': 'A5A5A5', 'accent4': 'FFC000', 'accent5': '5B9BD5', 'accent6': '70AD47', 'hlink': '0563C1', 'folHlink': '954F72',
    };
    final scheme = [for (final e in colors.entries) '<a:${e.key}><a:srgbClr val="${e.value}"/></a:${e.key}>'].join();
    const font = '<a:latin typeface="Calibri"/><a:ea typeface=""/><a:cs typeface=""/>';
    const fill = '<a:solidFill><a:schemeClr val="phClr"/></a:solidFill>';
    const line = '<a:ln w="9525"><a:solidFill><a:schemeClr val="phClr"/></a:solidFill></a:ln>';
    const effect = '<a:effectStyle><a:effectLst/></a:effectStyle>';
    return '<a:theme xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" name="Feder"><a:themeElements>'
        '<a:clrScheme name="Feder">$scheme</a:clrScheme>'
        '<a:fontScheme name="Feder"><a:majorFont>$font</a:majorFont><a:minorFont>$font</a:minorFont></a:fontScheme>'
        '<a:fmtScheme name="Feder"><a:fillStyleLst>$fill$fill$fill</a:fillStyleLst><a:lnStyleLst>$line$line$line</a:lnStyleLst>'
        '<a:effectStyleLst>$effect$effect$effect</a:effectStyleLst><a:bgFillStyleLst>$fill$fill$fill</a:bgFillStyleLst></a:fmtScheme>'
        '</a:themeElements></a:theme>';
  }
}
