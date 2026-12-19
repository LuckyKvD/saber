import 'package:html/dom.dart';
import 'package:html/parser.dart' as html_parser;

/// Ergebnis der Bereinigung.
class CleanHtml {
  const CleanHtml(this.html, {required this.blockedRemote});
  final String html;

  /// Es gab externe Bilder/Inhalte, die nicht geladen wurden.
  final bool blockedRemote;
}

const _dropTags = {
  'script', 'iframe', 'frame', 'frameset', 'object', 'embed', 'applet', 'form', 'input', 'button', 'select', 'textarea',
  'link', 'meta', 'base', 'style', 'audio', 'video', 'source', 'track', 'svg', 'math', 'noscript', 'template', 'title', 'head',
};

const _allowedAttrs = {
  'href', 'src', 'alt', 'title', 'width', 'height', 'align', 'valign', 'colspan', 'rowspan', 'style', 'color', 'bgcolor',
  'border', 'cellpadding', 'cellspacing', 'face', 'size', 'dir', 'start', 'type',
};

bool _isRemote(String url) {
  final u = url.trim().toLowerCase();
  return u.startsWith('http:') || u.startsWith('https:') || u.startsWith('//');
}

bool _safeHref(String url) {
  final u = url.trim().toLowerCase();
  return u.startsWith('http:') || u.startsWith('https:') || u.startsWith('mailto:') || u.startsWith('tel:') || u.startsWith('#');
}

/// Entfernt `float` (und die dazu gehörende Breite 0). Manche Absender (z. B. TikTok) hüllen die ganze Mail in
/// `float:left;width:0`: Browser lassen den Inhalt überstehen, die Anzeige dagegen drückt ihn auf Breite 0 zusammen
/// (Text Buchstabe für Buchstabe untereinander, Überschrift und Knopf unsichtbar).
String _dropFloat(String style) {
  if (!RegExp(r'(^|;)\s*float\s*:', caseSensitive: false).hasMatch(style)) return style;
  var v = style.replaceAllMapped(RegExp(r'(^|;)\s*float\s*:[^;]*', caseSensitive: false), (m) => m[1]!);
  v = v.replaceAllMapped(RegExp(r'(^|;)\s*width\s*:\s*0(px|%)?\s*(?=;|$)', caseSensitive: false), (m) => m[1]!);
  return v;
}


final _colorValue = RegExp(r'^(#?[0-9a-fA-F]{3,8}|[a-zA-Z]{3,20}|rgba?\(\s*\d{1,3}\s*,\s*\d{1,3}\s*,\s*\d{1,3}\s*(,\s*[\d.]+\s*)?\))$');

/// Farbwert für CSS: Hexwerte ohne `#` (`fed300`) bekommen eins, Namen und `rgb(…)` bleiben; alles andere fällt weg.
String? _colorCss(String raw) {
  final v = raw.replaceAll(RegExp(r'!important', caseSensitive: false), '').trim();
  if (v.isEmpty || !_colorValue.hasMatch(v)) return null;
  final bare = RegExp(r'^[0-9a-fA-F]{3,8}$').hasMatch(v) && RegExp(r'\d').hasMatch(v);
  return bare ? '#$v' : v;
}

/// Wandelt das alte Attribut `bgcolor` in CSS um. Die Anzeige wertet nur CSS aus; ohne das verschwinden die
/// Hintergründe, und weiße Schrift (dunkle Newsletter) steht unsichtbar auf dem hellen App-Grund.
String? _bgCss(Element e) {
  final c = _colorCss(e.attributes['bgcolor'] ?? '');
  return c == null ? null : 'background-color:$c';
}

String _addStyle(String style, String add) {
  if (style.trim().isEmpty) return add;
  return '${style.trimRight()}${style.trimRight().endsWith(';') ? '' : ';'}$add';
}

bool _hasCss(String style, String prop) => RegExp('(^|;)\\s*$prop\\s*:', caseSensitive: false).hasMatch(style);

String _stripCss(String style, List<String> props) {
  var v = style;
  for (final p in props) {
    v = v.replaceAllMapped(RegExp('(^|;)\\s*$p\\s*:[^;]*', caseSensitive: false), (m) => m[1]!);
  }
  return v.replaceAll(RegExp(r';{2,}'), ';').replaceAll(RegExp(r'^\s*;'), '');
}

/// Feste Pixelbreite aus dem Attribut `width` (nur Zahl oder `NNpx`, keine Prozent).
int? _pxAttr(Element e, String name) {
  final m = RegExp(r'^\s*(\d{1,4})\s*(px)?\s*$', caseSensitive: false).firstMatch(e.attributes[name] ?? '');
  final v = m == null ? null : int.tryParse(m[1]!);
  return v != null && v > 0 ? v : null;
}

/// Bilder mit nur einer Höhe (Logos: `height="36"` ohne Breite) zog die Anzeige auf die volle Spaltenbreite und
/// stauchte sie dabei. Ohne Höhenangabe behalten sie ihr Seitenverhältnis.
void _fixImages(Element root) {
  for (final img in root.querySelectorAll('img')) {
    final style = img.attributes['style'] ?? '';
    final hasW = img.attributes.containsKey('width') || _hasCss(style, 'width');
    final hasH = img.attributes.containsKey('height') || _hasCss(style, 'height') || _hasCss(style, 'max-height');
    if (hasH && !hasW) {
      img.attributes.remove('height');
      img.attributes['style'] = _addStyle(_stripCss(style, ['height', 'max-height']), 'max-width:100%');
    } else if (!_hasCss(style, 'max-width')) {
      img.attributes['style'] = _addStyle(style, 'max-width:100%');
    }
  }
}

/// Bereinigt HTML aus einer Mail mit einer Positivliste:
/// - Skripte, Formulare, eingebettete Fremdinhalte, Ereignis-Attribute fliegen raus.
/// - Links nur http(s), mailto, tel, Anker.
/// - Externe Bilder und CSS-`url()` nur mit [allowRemote]; `cid:`-Bilder werden aus
///   [cidImages] (Content-ID → data:-URI) ersetzt.
CleanHtml sanitizeMailHtml(String input, {bool allowRemote = false, Map<String, String> cidImages = const {}}) {
  final doc = html_parser.parse(input);
  var blocked = false;
  // Hintergrund der Mail (`<body bgcolor>` oder `<body style="background…">`): Der Körper selbst wird nicht
  // ausgegeben, also wandert die Farbe auf einen Umschlag.
  String? pageBg;
  final bodyEl = doc.body;
  if (bodyEl != null) {
    final bs = bodyEl.attributes['style'] ?? '';
    final m = RegExp(r'(^|;)\s*background(-color)?\s*:\s*([^;]+)', caseSensitive: false).firstMatch(bs);
    final c = m == null ? null : _colorCss(m[3]!);
    pageBg = c != null ? 'background-color:$c' : _bgCss(bodyEl);
  }

  void clean(Element e) {
    for (final child in e.children.toList()) {
      final tag = child.localName?.toLowerCase() ?? '';
      if (_dropTags.contains(tag)) {
        child.remove();
        continue;
      }
      final attrs = Map<Object, String>.from(child.attributes);
      for (final entry in attrs.entries) {
        final name = entry.key.toString().toLowerCase();
        final value = entry.value;
        if (!_allowedAttrs.contains(name)) {
          child.attributes.remove(entry.key);
          continue;
        }
        if (name == 'href' && !_safeHref(value)) child.attributes.remove(entry.key);
        if (name == 'style') {
          var v = value.replaceAll(RegExp(r'expression\s*\(', caseSensitive: false), '');
          if (!allowRemote && RegExp(r'url\s*\(', caseSensitive: false).hasMatch(v)) {
            blocked = true;
            v = v.replaceAll(RegExp(r'url\s*\([^)]*\)', caseSensitive: false), 'none');
          }
          child.attributes[entry.key] = _dropFloat(v);
        }
      }
      final bg = _bgCss(child);
      if (bg != null && !_hasCss(child.attributes['style'] ?? '', 'background(-color)?')) {
        child.attributes['style'] = _addStyle(child.attributes['style'] ?? '', bg);
      }
      if (tag == 'img') {
        final src = child.attributes['src'] ?? '';
        if (src.toLowerCase().startsWith('cid:')) {
          final data = cidImages[src.substring(4).trim().replaceAll(RegExp('[<>]'), '')];
          if (data != null) {
            child.attributes['src'] = data;
          } else {
            child.remove();
            continue;
          }
        } else if (src.toLowerCase().startsWith('data:image/')) {
          // eingebettet, unbedenklich
        } else if (_isRemote(src)) {
          if (!allowRemote) {
            blocked = true;
            // Zählpixel und Bilder nicht laden; Platzhalter nur bei sichtbaren Bildern.
            final w = int.tryParse(child.attributes['width'] ?? '') ?? 99;
            final h = int.tryParse(child.attributes['height'] ?? '') ?? 99;
            final alt = child.attributes['alt']?.trim() ?? '';
            if (w <= 2 || h <= 2) {
              child.remove();
            } else {
              child.replaceWith(Element.tag('span')..text = alt.isEmpty ? '[Bild]' : '[Bild: $alt]');
            }
            continue;
          }
        } else {
          child.remove();
          continue;
        }
      }
      clean(child);
    }
  }

  // <style>-Blöcke wertet die Anzeige nicht aus; sie fliegen mit raus (auch externe Verweise darin).
  final body = doc.body ?? doc.documentElement!;
  clean(body);
  _fixImages(body);
  _widenTables(body);
  _unwrapDeepTables(body);
  final out = body.innerHtml;
  return CleanHtml(pageBg == null ? out : '<div style="$pageBg">$out</div>', blockedRemote: blocked);
}

/// Äußere Layout-Tabellen ohne Breitenangabe bekommen 100 %. Ohne das schrumpft die
/// Anzeige verschachtelte Tabellen auf die Mindestbreite des Textes (schmale Spalte,
/// Wort für Wort umbrochen), weil die `<style>`-Regeln mit der Breite fehlen.
/// Nur die ersten zwei Tabellenebenen; tiefer liegende (Knöpfe, Ikonen) bleiben schmal.
void _widenTables(Element root) {
  for (final t in root.querySelectorAll('table')) {
    var depth = 0;
    for (Element? p = t.parent; p != null; p = p.parent) {
      if (p.localName == 'table') depth++;
    }
    final style = t.attributes['style'] ?? '';
    if (depth > 1) {
      // Tiefere Tabellen bleiben schmal (Knöpfe, Ikonen), außer sie tragen Fließtext oder mehrere Spalten mit Text:
      // Ohne Breitenangabe fällt die Anzeige dort auf die Mindestbreite zurück (Buchstabe für Buchstabe umbrochen).
      final len = t.text.trim().length;
      final cells = t.querySelectorAll('td, th').length;
      if (!(len >= 12 || (cells >= 2 && len >= 6))) continue;
    }
    final hasWidth = t.attributes.containsKey('width') || RegExp(r'(^|;)\s*width\s*:', caseSensitive: false).hasMatch(style);
    if (hasWidth) continue;
    final sep = style.isEmpty || style.trimRight().endsWith(';') ? '' : ';';
    t.attributes['style'] = '$style${sep}width:100%';
  }
}

/// Newsletter bauen ihr Layout aus vielen ineinander geschachtelten Tabellen. Die Anzeige löst dort
/// Prozentbreiten auf die Mindestbreite auf (Überschrift Buchstabe für Buchstabe umbrochen). Ab vier
/// Tabellenebenen werden deshalb alle Tabellen zu `div`-Blöcken (Zellen untereinander, so wie die Mail auf dem
/// Handy gedacht ist). Gemessen: Keine Breitenangabe allein behebt es, nur der Verzicht auf Tabellen.
/// Rein dekorative Zeilen (nur leere, farbige Zellen) entfallen. Einfache Mails bleiben unberührt.
void _unwrapDeepTables(Element root) {
  var deepest = 0;
  for (final t in root.querySelectorAll('table')) {
    var depth = 0;
    for (Element? p = t.parent; p != null; p = p.parent) {
      if (p.localName == 'table') depth++;
    }
    if (depth > deepest) deepest = depth;
  }
  if (deepest < 3) return;

  List<Element> ownRows(Element t) {
    final rows = <Element>[];
    for (final c in t.children) {
      if (c.localName == 'tr') {
        rows.add(c);
      } else if (c.localName == 'tbody' || c.localName == 'thead' || c.localName == 'tfoot') {
        rows.addAll(c.children.where((r) => r.localName == 'tr'));
      }
    }
    return rows;
  }

  // Feste Höhen aus Tabellen würden überlaufen, sobald die Zellen untereinander stehen: nur noch Mindesthöhe.
  String minHeight(String style) =>
      style.replaceAllMapped(RegExp(r'(^|;)(\s*)height\s*:', caseSensitive: false), (m) => '${m[1]}${m[2]}min-height:');

  String addStyle(String style, String add) {
    if (style.trim().isEmpty) return add;
    return '${style.trimRight()}${style.trimRight().endsWith(';') ? '' : ';'}$add';
  }

  // Kompakte Raster (Wochentage mit Ringen, Zahlenreihen) bleiben Tabellen: untereinander gestapelt
  // würden Bild und Beschriftung auseinanderfallen.
  bool compactGrid(Element t, List<Element> rows) {
    // Verschachtelte Tabellen nur, wenn die Zellen Prozentspalten sind (Statusleisten wie „Bestellt – Versendet –
    // In Zustellung – Zugestellt“): Sonst stünden die Schritte untereinander statt nebeneinander.
    if (t.querySelector('table') != null) {
      final pct = rows.every((r) {
        final cs = r.children.where((c) => c.localName == 'td' || c.localName == 'th').toList();
        return cs.length >= 2 && cs.every((c) => RegExp(r'^\s*\d{1,3}\s*%\s*$').hasMatch(c.attributes['width'] ?? ''));
      });
      if (!pct) return false;
    }
    int? n;
    for (final r in rows) {
      final cells = r.children.where((c) => c.localName == 'td' || c.localName == 'th').toList();
      if (cells.length < 3 || cells.length > 8) return false;
      if (n != null && cells.length != n) return false;
      n = cells.length;
      if (cells.any((c) => c.text.replaceAll(RegExp(r'\s+'), ' ').trim().length > 30)) return false;
    }
    return rows.isNotEmpty;
  }

  // Innerste zuerst (Dokumentreihenfolge umgekehrt).
  for (final t in root.querySelectorAll('table').reversed.toList()) {
    final rows = ownRows(t);
    if (rows.isEmpty) continue;
    if (compactGrid(t, rows)) continue;
    final cellsPerRow = [for (final r in rows) r.children.where((c) => c.localName == 'td' || c.localName == 'th').toList()];

    final div = Element.tag('div');
    var tStyle = t.attributes['style'] ?? '';
    // Schmale Tabellen (Kreise, Ikonen, Knöpfe: `width="18"`) behalten ihre Breite; sonst zieht der Block auf
    // die ganze Zeile und aus dem Kreis wird ein Balken.
    final tw = _pxAttr(t, 'width');
    if (tw != null && !_hasCss(tStyle, 'width')) {
      tStyle = _addStyle(tStyle, 'width:${tw}px;max-width:100%');
      final al = t.attributes['align']?.toLowerCase();
      if (al == 'center') tStyle = _addStyle(tStyle, 'margin-left:auto;margin-right:auto');
    }
    if (tStyle.isNotEmpty) div.attributes['style'] = minHeight(tStyle);
    if (t.attributes['class'] != null) div.attributes['class'] = t.attributes['class']!;
    for (var i = 0; i < rows.length; i++) {
      final cells = cellsPerRow[i];
      if (cells.isEmpty) continue;
      final decorative = cells.length > 1 &&
          cells.every((c) => c.text.trim().isEmpty && c.querySelector('img, a, table') == null && (c.attributes['style'] ?? '').contains('background'));
      if (decorative) continue;
      final rowDiv = Element.tag('div');
      final rStyle = rows[i].attributes['style'];
      if (rStyle != null) rowDiv.attributes['style'] = minHeight(rStyle);
      for (final cell in cells) {
        final cellDiv = Element.tag('div');
        var style = minHeight(cell.attributes['style'] ?? '');
        final align = cell.attributes['align']?.toLowerCase();
        if (align == 'center' || align == 'right' || align == 'left') style = addStyle(style, 'text-align:$align');
        final bg = cell.attributes['bgcolor'];
        if (bg != null && !style.contains('background')) style = addStyle(style, 'background-color:$bg');
        final h = int.tryParse(cell.attributes['height'] ?? '');
        if (h != null && h > 0 && !style.contains('height')) style = addStyle(style, 'min-height:${h}px');
        final cw = _pxAttr(cell, 'width');
        if (cw != null && !_hasCss(style, 'width')) style = addStyle(style, 'width:${cw}px;max-width:100%');
        if (style.isNotEmpty) cellDiv.attributes['style'] = style;
        if (cell.attributes['class'] != null) cellDiv.attributes['class'] = cell.attributes['class']!;
        for (final n in cell.nodes.toList()) {
          n.remove();
          cellDiv.append(n);
        }
        rowDiv.append(cellDiv);
      }
      div.append(rowDiv);
    }
    t.replaceWith(div);
  }
}
