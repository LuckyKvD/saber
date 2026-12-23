import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:saber/data/pptx/pptx_model.dart';
import 'package:saber/data/pptx/pres_fonts.dart';
import 'package:xml/xml.dart';

/// Liest .pptx-Dateien. Die Quelldatei wird nie verändert.
///
/// Unterstützt: Text (Größe, fett, kursiv, unterstrichen, Farbe, Ausrichtung, Aufzählungen), Platzhalter mit
/// Übernahme von Lage, Schrift und Farbe aus Layout und Folienmaster, Bilder (PNG, JPEG, GIF, WebP, BMP),
/// einfache Formen (Rechteck, Rundrechteck, Ellipse, Linie), Gruppen, Tabellen, Hintergrundfarben,
/// Sprechernotizen. Nicht dargestellt: Diagramme, SmartArt, Animationen, Übergänge, Videos, Verläufe
/// (statt Verlauf erscheint die erste Farbe), Zuschnitt und Spiegelung von Bildern.
abstract class PptxImport {
  static PptxDeck parse(Uint8List bytes) {
    final Archive zip;
    try {
      zip = ZipDecoder().decodeBytes(bytes);
    } catch (_) {
      throw PptxException('Die Datei ist keine gültige Präsentation (.pptx).');
    }
    final files = <String, List<int>>{};
    for (final f in zip) {
      if (!f.isFile) continue;
      final c = f.content;
      if (c is List<int>) files[f.name.replaceAll('\\', '/')] = c;
    }
    if (!files.containsKey('ppt/presentation.xml')) {
      throw PptxException('Die Datei enthält keine Präsentation (ppt/presentation.xml fehlt). Alte .ppt-Dateien werden nicht unterstützt.');
    }
    return _Importer(files).run();
  }
}

// ------------------------------------------------------------------ XML-Helfer

XmlElement? _c(XmlElement? e, String local) {
  if (e == null) return null;
  for (final n in e.childElements) {
    if (n.name.local == local) return n;
  }
  return null;
}

Iterable<XmlElement> _cs(XmlElement? e, String local) =>
    e == null ? const <XmlElement>[] : e.childElements.where((n) => n.name.local == local);

String? _a(XmlElement? e, String name) {
  if (e == null) return null;
  for (final a in e.attributes) {
    if (a.name.local == name) return a.value;
  }
  return null;
}

double? _d(String? s) => s == null ? null : double.tryParse(s);

const _emuPerPt = 12700.0;

class _Part {
  _Part(this.path, this.root, this.rels, this.relTypes);
  final String path;
  final XmlElement root;
  final Map<String, String> rels;
  final Map<String, String> relTypes;

  XmlElement? get tree => _c(_c(root, 'cSld'), 'spTree');

  String? relOfType(String suffix) {
    for (final e in relTypes.entries) {
      if (e.value.endsWith(suffix)) return rels[e.key];
    }
    return null;
  }
}

class _X {
  _X(this.x, this.y, this.w, this.h, this.rot);
  final double x, y, w, h, rot;
}

/// Abbildung von Kind- auf Folienkoordinaten (für Gruppen): X = ax * x + bx.
class _Map {
  const _Map(this.ax, this.bx, this.ay, this.by);
  static const identity = _Map(1, 0, 1, 0);
  final double ax, bx, ay, by;
}

class _Importer {
  _Importer(this.files);
  final Map<String, List<int>> files;
  final notes = <String>[];
  final _theme = <String, int>{};
  var _clrMap = <String, String>{'bg1': 'lt1', 'tx1': 'dk1', 'bg2': 'lt2', 'tx2': 'dk2'};
  var _skippedImages = 0, _skippedCharts = 0, _skippedOther = 0, _gradients = 0;

  XmlElement? _xml(String path) {
    final b = files[path];
    if (b == null) return null;
    try {
      return XmlDocument.parse(utf8.decode(b, allowMalformed: true)).rootElement;
    } catch (_) {
      return null;
    }
  }

  static String _dir(String path) {
    final i = path.lastIndexOf('/');
    return i < 0 ? '' : path.substring(0, i);
  }

  static String _resolve(String baseDir, String target) {
    if (target.startsWith('/')) return target.substring(1);
    final parts = baseDir.isEmpty ? <String>[] : baseDir.split('/');
    for (final s in target.split('/')) {
      if (s == '..') {
        if (parts.isNotEmpty) parts.removeLast();
      } else if (s != '.' && s.isNotEmpty) {
        parts.add(s);
      }
    }
    return parts.join('/');
  }

  _Part? _part(String? path) {
    if (path == null) return null;
    final root = _xml(path);
    if (root == null) return null;
    final dir = _dir(path);
    final name = path.substring(dir.isEmpty ? 0 : dir.length + 1);
    final relsRoot = _xml('${dir.isEmpty ? '' : '$dir/'}_rels/$name.rels');
    final rels = <String, String>{};
    final types = <String, String>{};
    for (final r in _cs(relsRoot, 'Relationship')) {
      final id = _a(r, 'Id');
      final target = _a(r, 'Target');
      if (id == null || target == null || _a(r, 'TargetMode') == 'External') continue;
      rels[id] = _resolve(dir, target);
      types[id] = _a(r, 'Type') ?? '';
    }
    return _Part(path, root, rels, types);
  }

  // ------------------------------------------------------------------ Farben

  void _loadTheme(String? path) {
    final root = path == null ? null : _xml(path);
    final scheme = _c(_c(root, 'themeElements'), 'clrScheme');
    for (final e in scheme?.childElements ?? const <XmlElement>[]) {
      final child = e.childElements.isEmpty ? null : e.childElements.first;
      if (child == null) continue;
      String? hex;
      if (child.name.local == 'srgbClr') hex = _a(child, 'val');
      if (child.name.local == 'sysClr') hex = _a(child, 'lastClr') ?? _a(child, 'val');
      final v = hex == null ? null : int.tryParse(hex, radix: 16);
      if (v != null) _theme[e.name.local] = 0xFF000000 | v;
    }
    _theme.putIfAbsent('dk1', () => 0xFF000000);
    _theme.putIfAbsent('lt1', () => 0xFFFFFFFF);
  }

  int? _color(XmlElement? holder) {
    if (holder == null) return null;
    for (final c in holder.childElements) {
      final n = c.name.local;
      int? base;
      if (n == 'srgbClr') {
        final v = int.tryParse(_a(c, 'val') ?? '', radix: 16);
        if (v != null) base = 0xFF000000 | v;
      } else if (n == 'sysClr') {
        final v = int.tryParse(_a(c, 'lastClr') ?? '', radix: 16);
        if (v != null) base = 0xFF000000 | v;
      } else if (n == 'schemeClr') {
        final val = _a(c, 'val') ?? '';
        base = _theme[_clrMap[val] ?? val];
      } else if (n == 'prstClr') {
        const named = {'black': 0xFF000000, 'white': 0xFFFFFFFF, 'red': 0xFFFF0000, 'green': 0xFF008000, 'blue': 0xFF0000FF, 'yellow': 0xFFFFFF00, 'gray': 0xFF808080};
        base = named[_a(c, 'val')];
      } else {
        continue;
      }
      return base == null ? null : _mods(base, c);
    }
    return null;
  }

  static int _mods(int argb, XmlElement c) {
    double lumMod = 1, lumOff = 0;
    double? tint, shade;
    for (final m in c.childElements) {
      final v = (_d(_a(m, 'val')) ?? 100000) / 100000;
      switch (m.name.local) {
        case 'lumMod':
          lumMod = v;
        case 'lumOff':
          lumOff = v;
        case 'tint':
          tint = v;
        case 'shade':
          shade = v;
      }
    }
    var r = (argb >> 16) & 255, g = (argb >> 8) & 255, b = argb & 255;
    if (lumMod != 1 || lumOff != 0) {
      final hsl = _toHsl(r, g, b);
      final l = (hsl[2] * lumMod + lumOff).clamp(0.0, 1.0);
      final out = _fromHsl(hsl[0], hsl[1], l);
      r = (out >> 16) & 255;
      g = (out >> 8) & 255;
      b = out & 255;
    }
    if (tint != null) {
      r = (r * tint + 255 * (1 - tint)).round().clamp(0, 255);
      g = (g * tint + 255 * (1 - tint)).round().clamp(0, 255);
      b = (b * tint + 255 * (1 - tint)).round().clamp(0, 255);
    }
    if (shade != null) {
      r = (r * shade).round().clamp(0, 255);
      g = (g * shade).round().clamp(0, 255);
      b = (b * shade).round().clamp(0, 255);
    }
    return 0xFF000000 | (r << 16) | (g << 8) | b;
  }

  static List<double> _toHsl(int r, int g, int b) {
    final rf = r / 255, gf = g / 255, bf = b / 255;
    final mx = math.max(rf, math.max(gf, bf)), mn = math.min(rf, math.min(gf, bf));
    final l = (mx + mn) / 2;
    double h = 0, s = 0;
    final d = mx - mn;
    if (d != 0) {
      s = l > 0.5 ? d / (2 - mx - mn) : d / (mx + mn);
      if (mx == rf) {
        h = (gf - bf) / d + (gf < bf ? 6 : 0);
      } else if (mx == gf) {
        h = (bf - rf) / d + 2;
      } else {
        h = (rf - gf) / d + 4;
      }
      h /= 6;
    }
    return [h, s, l];
  }

  static int _fromHsl(double h, double s, double l) {
    double f(double p, double q, double t) {
      if (t < 0) t += 1;
      if (t > 1) t -= 1;
      if (t < 1 / 6) return p + (q - p) * 6 * t;
      if (t < 1 / 2) return q;
      if (t < 2 / 3) return p + (q - p) * (2 / 3 - t) * 6;
      return p;
    }

    double r, g, b;
    if (s == 0) {
      r = g = b = l;
    } else {
      final q = l < 0.5 ? l * (1 + s) : l + s - l * s;
      final p = 2 * l - q;
      r = f(p, q, h + 1 / 3);
      g = f(p, q, h);
      b = f(p, q, h - 1 / 3);
    }
    int c(double v) => (v * 255).round().clamp(0, 255);
    return 0xFF000000 | (c(r) << 16) | (c(g) << 8) | c(b);
  }

  /// Füllfarbe eines Elements mit `solidFill`/`gradFill`/`noFill`. `null` mit [none] = ausdrücklich keine Füllung.
  int? _fillColor(XmlElement? holder, {required void Function() none}) {
    if (holder == null) return null;
    if (_c(holder, 'noFill') != null) {
      none();
      return null;
    }
    final solid = _c(holder, 'solidFill');
    if (solid != null) return _color(solid);
    final grad = _c(holder, 'gradFill');
    if (grad != null) {
      _gradients++;
      final gs = _c(_c(grad, 'gsLst'), 'gs');
      return _color(gs);
    }
    return null;
  }

  // ------------------------------------------------------------------ Hauptablauf

  PptxDeck run() {
    final pres = _part('ppt/presentation.xml')!;
    final sz = _c(pres.root, 'sldSz');
    final width = (_d(_a(sz, 'cx')) ?? 9144000) / _emuPerPt;
    final height = (_d(_a(sz, 'cy')) ?? 5143500) / _emuPerPt;

    final slides = <PptxSlide>[];
    final ids = _c(pres.root, 'sldIdLst');
    for (final id in _cs(ids, 'sldId')) {
      String? path;
      for (final at in id.attributes) {
        if (at.name.prefix == 'r' && at.name.local == 'id') path = pres.rels[at.value];
      }
      if (path == null) continue;
      final part = _part(path);
      if (part == null) continue;
      slides.add(_slide(part));
    }
    if (slides.isEmpty) throw PptxException('Die Präsentation enthält keine Folien.');

    if (_skippedImages > 0) notes.add('$_skippedImages Bild(er) in einem nicht darstellbaren Format (z. B. EMF/WMF/SVG) fehlen.');
    if (_skippedCharts > 0) notes.add('$_skippedCharts Diagramm(e)/SmartArt/Objekt(e) werden nicht dargestellt.');
    if (_skippedOther > 0) notes.add('$_skippedOther Objekt(e) werden nicht dargestellt.');
    if (_gradients > 0) notes.add('Farbverläufe erscheinen einfarbig.');
    return PptxDeck(width: width, height: height, slides: slides, notes: notes);
  }

  PptxSlide _slide(_Part slide) {
    final layout = _part(slide.relOfType('/slideLayout'));
    final master = _part(layout?.relOfType('/slideMaster'));
    if (master != null && _theme.isEmpty) {
      _loadTheme(master.relOfType('/theme'));
      final cm = _c(master.root, 'clrMap');
      if (cm != null) {
        _clrMap = {for (final a in cm.attributes) a.name.local: a.value};
      }
    }
    if (_theme.isEmpty) _loadTheme('ppt/theme/theme1.xml');

    final shapes = <PptxShape>[];
    final hideInherited = _a(slide.root, 'showMasterSp') == '0';
    final hideMaster = hideInherited || _a(layout?.root, 'showMasterSp') == '0';
    if (master != null && !hideMaster) {
      shapes.addAll(_shapes(master.tree, master, _Map.identity, layout: null, master: null, decor: true));
    }
    if (layout != null && !hideInherited) {
      shapes.addAll(_shapes(layout.tree, layout, _Map.identity, layout: null, master: master, decor: true));
    }
    final anims = _animations(slide);
    shapes.addAll(_shapes(slide.tree, slide, _Map.identity, layout: layout, master: master, decor: false, anims: anims));

    int? bg;
    Uint8List? bgImage;
    for (final p in [slide, layout, master]) {
      if (p == null) continue;
      final r = _background(p);
      if (r.color != null || r.image != null) {
        bg = r.color;
        bgImage = r.image;
        break;
      }
    }
    bg ??= _theme[_clrMap['bg1'] ?? 'lt1'] ?? 0xFFFFFFFF;

    return PptxSlide(shapes: shapes, background: bg, backgroundImage: bgImage, notes: _notes(slide), transition: _transition(slide));
  }

  ({int? color, Uint8List? image}) _background(_Part p) {
    final bg = _c(_c(p.root, 'cSld'), 'bg');
    if (bg == null) return (color: null, image: null);
    final pr = _c(bg, 'bgPr');
    if (pr != null) {
      final blip = _c(_c(pr, 'blipFill'), 'blip');
      if (blip != null) {
        final bytes = _imageBytes(p, blip);
        if (bytes != null) return (color: null, image: bytes);
      }
      return (color: _fillColor(pr, none: () {}), image: null);
    }
    final ref = _c(bg, 'bgRef');
    return (color: _color(ref), image: null);
  }

  /// Nur die einfachen Übergänge; alle anderen werden zu „Überblenden“.
  String _transition(_Part slide) {
    final t = slide.root.descendants.whereType<XmlElement>().where((e) => e.name.local == 'transition').firstOrNull;
    final kind = t?.childElements.map((e) => e.name.local).where((n) => n != 'sndAc' && n != 'extLst').firstOrNull;
    final dir = t?.childElements.map((e) => _a(e, 'dir')).firstOrNull;
    return switch (kind) {
      null => '',
      'push' => 'push',
      'wipe' => 'wipe',
      'prism' => 'cube',
      'prstTrans' => 'page',
      'cover' when dir == 'd' => 'fallin',
      'pull' when dir == 'd' => 'fallout',
      _ => 'fade',
    };
  }

  /// Einblend-Animationen je Objekt-Nummer; unbekannte werden zu „Erscheinen“.
  Map<String, String> _animations(_Part slide) {
    final out = <String, String>{};
    for (final e in slide.root.descendants.whereType<XmlElement>()) {
      if (e.name.local != 'cTn' || _a(e, 'presetClass') != 'entr') continue;
      final id = _a(e.descendants.whereType<XmlElement>().where((c) => c.name.local == 'spTgt').firstOrNull, 'spid');
      if (id == null) continue;
      out[id] = switch (_a(e, 'presetID')) {
        '10' => 'fade',
        '2' => _a(e, 'presetSubtype') == '4' ? 'rise' : 'fly',
        '23' => 'zoom',
        '9' => 'pixel',
        _ => 'appear',
      };
    }
    return out;
  }

  String _notes(_Part slide) {
    final n = _part(slide.relOfType('/notesSlide'));
    if (n == null) return '';
    final lines = <String>[];
    for (final sp in _cs(n.tree, 'sp')) {
      final ph = _c(_c(_c(sp, 'nvSpPr'), 'nvPr'), 'ph');
      if (ph == null || _a(ph, 'type') != 'body') continue;
      for (final p in _cs(_c(sp, 'txBody'), 'p')) {
        final t = StringBuffer();
        for (final r in p.childElements) {
          if (r.name.local == 'r' || r.name.local == 'fld') t.write(_c(r, 't')?.innerText ?? '');
          if (r.name.local == 'br') t.write('\n');
        }
        lines.add(t.toString());
      }
    }
    return lines.join('\n').trim();
  }

  // ------------------------------------------------------------------ Objekte

  List<PptxShape> _shapes(
    XmlElement? tree,
    _Part part,
    _Map m, {
    required _Part? layout,
    required _Part? master,
    required bool decor,
    Map<String, String> anims = const {},
  }) {
    final out = <PptxShape>[];
    if (tree == null) return out;
    PptxShape animated(XmlElement e, PptxShape shape) {
      if (anims.isEmpty) return shape;
      final nv = e.childElements.firstOrNull;
      final anim = anims[_a(_c(nv, 'cNvPr'), 'id')];
      return anim == null ? shape : shape.copyWith(anim: anim);
    }
    for (final e in tree.childElements) {
      switch (e.name.local) {
        case 'sp':
        case 'cxnSp':
          final s1 = _sp(e, part, m, layout, master, decor);
          if (s1 != null) out.add(animated(e, s1));
        case 'pic':
          final s2 = _pic(e, part, m);
          if (s2 != null) out.add(animated(e, s2));
        case 'grpSp':
          final x = _c(_c(e, 'grpSpPr'), 'xfrm');
          var inner = m;
          if (x != null) {
            final off = _c(x, 'off'), ext = _c(x, 'ext'), cho = _c(x, 'chOff'), che = _c(x, 'chExt');
            final ox = _d(_a(off, 'x')) ?? 0, oy = _d(_a(off, 'y')) ?? 0;
            final ex = _d(_a(ext, 'cx')) ?? 1, ey = _d(_a(ext, 'cy')) ?? 1;
            final cx = _d(_a(cho, 'x')) ?? 0, cy = _d(_a(cho, 'y')) ?? 0;
            final cex = _d(_a(che, 'cx')) ?? ex, cey = _d(_a(che, 'cy')) ?? ey;
            final kx = cex == 0 ? 1.0 : ex / cex, ky = cey == 0 ? 1.0 : ey / cey;
            inner = _Map(m.ax * kx, m.ax * (ox - cx * kx) + m.bx, m.ay * ky, m.ay * (oy - cy * ky) + m.by);
          }
          out.addAll(_shapes(e, part, inner, layout: layout, master: master, decor: decor, anims: anims));
        case 'graphicFrame':
          final s3 = _frame(e, part, m);
          if (s3 != null) out.add(animated(e, s3));
      }
    }
    return out;
  }

  _X? _xfrm(XmlElement? x) {
    if (x == null) return null;
    final off = _c(x, 'off'), ext = _c(x, 'ext');
    if (off == null || ext == null) return null;
    return _X(
      _d(_a(off, 'x')) ?? 0,
      _d(_a(off, 'y')) ?? 0,
      _d(_a(ext, 'cx')) ?? 0,
      _d(_a(ext, 'cy')) ?? 0,
      (_d(_a(x, 'rot')) ?? 0) / 60000,
    );
  }

  static String _normType(String? t) {
    if (t == 'title' || t == 'ctrTitle') return 'title';
    if (t == null || t == 'body' || t == 'subTitle' || t == 'obj') return 'body';
    return t;
  }

  XmlElement? _findPh(_Part? p, XmlElement ph) {
    if (p == null) return null;
    final idx = _a(ph, 'idx');
    final type = _normType(_a(ph, 'type'));
    XmlElement? byType;
    for (final sp in _cs(p.tree, 'sp')) {
      final p2 = _c(_c(_c(sp, 'nvSpPr'), 'nvPr'), 'ph');
      if (p2 == null) continue;
      if (idx != null && _a(p2, 'idx') == idx) return sp;
      byType ??= _normType(_a(p2, 'type')) == type ? sp : null;
    }
    return byType;
  }

  PptxShape? _sp(XmlElement e, _Part part, _Map m, _Part? layout, _Part? master, bool decor) {
    final ph = _c(_c(_c(e, 'nvSpPr'), 'nvPr'), 'ph') ?? _c(_c(_c(e, 'nvCxnSpPr'), 'nvPr'), 'ph');
    if (decor && ph != null) return null;
    final spPr = _c(e, 'spPr');
    final lSp = ph == null ? null : _findPh(layout, ph);
    final mSp = ph == null ? null : _findPh(master, ph);

    _X? x = _xfrm(_c(spPr, 'xfrm'));
    x ??= _xfrm(_c(_c(lSp, 'spPr'), 'xfrm'));
    x ??= _xfrm(_c(_c(mSp, 'spPr'), 'xfrm'));
    if (x == null) return null;

    final style = _c(e, 'style');
    var explicitNone = false;
    var fill = _fillColor(spPr, none: () => explicitNone = true);
    if (fill == null && !explicitNone && style != null && ph == null) {
      final ref = _c(style, 'fillRef');
      if ((_a(ref, 'idx') ?? '0') != '0') fill = _color(ref);
    }
    if (fill == null && !explicitNone && ph != null) {
      fill = _fillColor(_c(lSp, 'spPr'), none: () {}) ?? _fillColor(_c(mSp, 'spPr'), none: () {});
    }

    int? line;
    var lineW = 1.0;
    final ln = _c(spPr, 'ln');
    var lineNone = false;
    if (ln != null) {
      lineW = (_d(_a(ln, 'w')) ?? 12700) / _emuPerPt;
      line = _fillColor(ln, none: () => lineNone = true);
    }
    if (line == null && !lineNone && ph == null && style != null) {
      final ref = _c(style, 'lnRef');
      if ((_a(ref, 'idx') ?? '0') != '0') line = _color(ref);
    }

    final geom = _a(_c(spPr, 'prstGeom'), 'prst') ?? 'rect';
    final isLine = e.name.local == 'cxnSp' || geom == 'line' || geom.contains('Connector');

    final tx = _c(e, 'txBody');
    final fontRefColor = _color(_c(style, 'fontRef'));
    final paras = tx == null ? const <PptxPara>[] : _paras(tx, ph, lSp, mSp, master, fontRefColor);

    if (fill == null && line == null && !paras.any((p) => p.text.trim().isNotEmpty)) return null;

    // Anker und Ränder: Form, dann Layout, dann Master.
    XmlElement? bodyPr = _c(tx, 'bodyPr');
    String? anchor = _a(bodyPr, 'anchor');
    anchor ??= _a(_c(_c(lSp, 'txBody'), 'bodyPr'), 'anchor') ?? _a(_c(_c(mSp, 'txBody'), 'bodyPr'), 'anchor');
    double ins(String a, double def) {
      final v = _d(_a(bodyPr, a)) ??
          _d(_a(_c(_c(lSp, 'txBody'), 'bodyPr'), a)) ??
          _d(_a(_c(_c(mSp, 'txBody'), 'bodyPr'), a));
      return v == null ? def : v / _emuPerPt;
    }

    final px = (m.ax * x.x + m.bx) / _emuPerPt, py = (m.ay * x.y + m.by) / _emuPerPt;
    return PptxShape(
      kind: paras.isNotEmpty && fill == null && line == null ? PptxKind.text : PptxKind.shape,
      x: px,
      y: py,
      w: x.w * m.ax / _emuPerPt,
      h: x.h * m.ay / _emuPerPt,
      rot: x.rot,
      fill: fill,
      line: line,
      lineWidth: lineW,
      geom: isLine ? 'line' : (geom == 'ellipse' || geom == 'roundRect' ? geom : 'rect'),
      paras: paras,
      anchor: anchor ?? 't',
      insets: [ins('lIns', 7.2), ins('tIns', 3.6), ins('rIns', 7.2), ins('bIns', 3.6)],
    );
  }

  Uint8List? _imageBytes(_Part part, XmlElement blip) {
    String? rid;
    for (final a in blip.attributes) {
      if (a.name.local == 'embed') rid = a.value;
    }
    final path = rid == null ? null : part.rels[rid];
    if (path == null) return null;
    final lower = path.toLowerCase();
    if (!(lower.endsWith('.png') || lower.endsWith('.jpg') || lower.endsWith('.jpeg') || lower.endsWith('.gif') || lower.endsWith('.webp') || lower.endsWith('.bmp'))) {
      _skippedImages++;
      return null;
    }
    final b = files[path];
    if (b == null) return null;
    return b is Uint8List ? b : Uint8List.fromList(b);
  }

  PptxShape? _pic(XmlElement e, _Part part, _Map m) {
    final x = _xfrm(_c(_c(e, 'spPr'), 'xfrm'));
    final blip = _c(_c(e, 'blipFill'), 'blip');
    if (x == null || blip == null) return null;
    final bytes = _imageBytes(part, blip);
    if (bytes == null) return null;
    return PptxShape(
      kind: PptxKind.image,
      x: (m.ax * x.x + m.bx) / _emuPerPt,
      y: (m.ay * x.y + m.by) / _emuPerPt,
      w: x.w * m.ax / _emuPerPt,
      h: x.h * m.ay / _emuPerPt,
      rot: x.rot,
      image: bytes,
    );
  }

  PptxShape? _frame(XmlElement e, _Part part, _Map m) {
    final x = _xfrm(_c(e, 'xfrm'));
    if (x == null) return null;
    final data = _c(_c(e, 'graphic'), 'graphicData');
    final tbl = _c(data, 'tbl');
    final px = (m.ax * x.x + m.bx) / _emuPerPt, py = (m.ay * x.y + m.by) / _emuPerPt;
    final pw = x.w * m.ax / _emuPerPt, ph = x.h * m.ay / _emuPerPt;
    if (tbl == null) {
      final uri = _a(data, 'uri') ?? '';
      if (uri.contains('chart') || uri.contains('diagram')) {
        _skippedCharts++;
        return PptxShape(kind: PptxKind.unsupported, x: px, y: py, w: pw, h: ph, label: uri.contains('chart') ? 'Diagramm' : 'SmartArt');
      }
      _skippedOther++;
      return null;
    }
    final cols = [for (final g in _cs(_c(tbl, 'tblGrid'), 'gridCol')) (_d(_a(g, 'w')) ?? 0) / _emuPerPt];
    final sum = cols.fold<double>(0, (a, b) => a + b);
    final scale = sum <= 0 ? 1.0 : pw / sum;
    final rows = <PptxRow>[];
    for (final tr in _cs(tbl, 'tr')) {
      final cells = <PptxCell>[];
      for (final tc in _cs(tr, 'tc')) {
        final tx = _c(tc, 'txBody');
        final paras = tx == null ? const <PptxPara>[] : _paras(tx, null, null, null, null, null);
        var none = false;
        final fill = _fillColor(_c(tc, 'tcPr'), none: () => none = true);
        cells.add(PptxCell(
          paras,
          fill: none ? null : fill,
          span: int.tryParse(_a(tc, 'gridSpan') ?? '') ?? 1,
          skip: _a(tc, 'hMerge') == '1',
        ));
      }
      rows.add(PptxRow((_d(_a(tr, 'h')) ?? 0) / _emuPerPt, cells));
    }
    return PptxShape(
      kind: PptxKind.table,
      x: px,
      y: py,
      w: pw,
      h: ph,
      table: PptxTable([for (final c in cols) c * scale], rows),
    );
  }

  // ------------------------------------------------------------------ Text

  List<PptxPara> _paras(XmlElement tx, XmlElement? ph, XmlElement? lSp, XmlElement? mSp, _Part? master, int? fontRefColor) {
    final out = <PptxPara>[];
    final kind = ph == null ? 'other' : (_normType(_a(ph, 'type')) == 'title' ? 'titleStyle' : (_normType(_a(ph, 'type')) == 'body' ? 'bodyStyle' : 'otherStyle'));
    final styleRoot = master == null ? null : _c(master.root, 'txStyles');
    final styleEl = ph == null ? _c(styleRoot, 'otherStyle') : _c(styleRoot, kind);

    // Quellen für Ebenen-Eigenschaften, von der speziellsten zur allgemeinsten.
    XmlElement? lvlOf(XmlElement? holder, int lvl) => _c(holder, 'lvl${lvl + 1}pPr');
    final sources = <XmlElement?>[
      _c(tx, 'lstStyle'),
      _c(_c(lSp, 'txBody'), 'lstStyle'),
      _c(_c(mSp, 'txBody'), 'lstStyle'),
      styleEl,
    ];
    String? attr(int lvl, String name, {bool def = false}) {
      for (final s in sources) {
        final l = lvlOf(s, lvl);
        final el = def ? _c(l, 'defRPr') : l;
        final v = _a(el, name);
        if (v != null) return v;
      }
      return null;
    }

    int? colorOf(int lvl) {
      for (final s in sources) {
        final d = _c(lvlOf(s, lvl), 'defRPr');
        final c = _color(_c(d, 'solidFill'));
        if (c != null) return c;
      }
      return null;
    }

    XmlElement? bulletOf(int lvl) {
      for (final s in sources) {
        final l = lvlOf(s, lvl);
        if (l == null) continue;
        for (final b in l.childElements) {
          final n = b.name.local;
          if (n == 'buNone' || n == 'buChar' || n == 'buAutoNum') return b;
        }
      }
      return null;
    }

    final defaultText = _theme[_clrMap['tx1'] ?? 'dk1'] ?? 0xFF000000;
    var counter = 0;
    for (final p in _cs(tx, 'p')) {
      final pPr = _c(p, 'pPr');
      final lvl = (int.tryParse(_a(pPr, 'lvl') ?? '') ?? 0).clamp(0, 8);
      final algn = _a(pPr, 'algn') ?? attr(lvl, 'algn');
      final align = switch (algn) { 'ctr' => 1, 'r' => 2, 'just' => 3, _ => 0 };

      String? bullet;
      XmlElement? bu;
      for (final b in pPr?.childElements ?? const <XmlElement>[]) {
        final n = b.name.local;
        if (n == 'buNone' || n == 'buChar' || n == 'buAutoNum') bu = b;
      }
      bu ??= bulletOf(lvl);
      if (bu != null) {
        if (bu.name.local == 'buChar') {
          bullet = _a(bu, 'char') ?? '•';
          counter = 0;
        } else if (bu.name.local == 'buAutoNum') {
          counter = counter == 0 ? int.tryParse(_a(bu, 'startAt') ?? '') ?? 1 : counter + 1;
          bullet = '$counter.';
        } else {
          counter = 0;
        }
      } else {
        counter = 0;
      }

      final runs = <PptxRun>[];
      for (final r in p.childElements) {
        final n = r.name.local;
        String text;
        XmlElement? rPr;
        if (n == 'r' || n == 'fld') {
          text = _c(r, 't')?.innerText ?? '';
          rPr = _c(r, 'rPr');
        } else if (n == 'br') {
          text = '\n';
          rPr = _c(r, 'rPr');
        } else {
          continue;
        }
        if (text.isEmpty) continue;
        final sz = _d(_a(rPr, 'sz')) ?? _d(attr(lvl, 'sz', def: true)) ?? 1800;
        final bold = (_a(rPr, 'b') ?? attr(lvl, 'b', def: true)) == '1';
        final italic = (_a(rPr, 'i') ?? attr(lvl, 'i', def: true)) == '1';
        final u = _a(rPr, 'u') ?? attr(lvl, 'u', def: true);
        final color = _color(_c(rPr, 'solidFill')) ?? colorOf(lvl) ?? fontRefColor ?? defaultText;
        final font = PresFonts.fromOffice(_a(_c(rPr, 'latin'), 'typeface'));
        runs.add(PptxRun(text, bold: bold, italic: italic, underline: u != null && u != 'none', size: sz / 100, color: color, font: font));
      }
      if (runs.isEmpty) {
        // Leerer Absatz: hält die Zeilenhöhe.
        final sz = _d(_a(_c(p, 'endParaRPr'), 'sz')) ?? _d(attr(lvl, 'sz', def: true)) ?? 1800;
        out.add(PptxPara([PptxRun(' ', size: sz / 100, color: defaultText)], align: align, level: lvl));
      } else {
        out.add(PptxPara(runs, align: align, bullet: bullet, level: lvl));
      }
    }
    return out;
  }
}
