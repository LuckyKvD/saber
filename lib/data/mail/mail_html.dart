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
    // `width="100%"` oder `height="auto"` als Attribut versteht die Anzeige nicht (sie hängt „px“ an): Prozentwerte
    // wandern ins CSS, `NNpx` wird zur Zahl, `auto` entfällt.
    for (final a in ['width', 'height']) {
      final v = img.attributes[a]?.trim();
      if (v == null || RegExp(r'^\d+(\.\d+)?$').hasMatch(v)) continue;
      img.attributes.remove(a);
      final px = RegExp(r'^(\d+(\.\d+)?)\s*px$', caseSensitive: false).firstMatch(v);
      if (px != null) {
        img.attributes[a] = px[1]!;
      } else if (RegExp(r'^\d{1,3}%$').hasMatch(v) && !_hasCss(img.attributes['style'] ?? '', a)) {
        img.attributes['style'] = _addStyle(img.attributes['style'] ?? '', '$a:$v');
      }
    }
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

// ---------------------------------------------------------------------------------------------------------------
// Allgemeine Angleichung an das, was die Anzeige kann (Quelle: Funktionsliste der Anzeige-Bibliothek). Ziel: nicht
// jede Mail einzeln reparieren, sondern die Muster, die Mail-Werkzeuge immer wieder erzeugen, einmal umsetzen.
// ---------------------------------------------------------------------------------------------------------------

/// CSS-Eigenschaften, die aus `<style>`-Regeln übernommen werden (alles, was die Anzeige versteht, plus ein paar
/// harmlose). Herstellerzeug wie `mso-…` bleibt draußen.
const _inlineProps = {
  'color', 'background', 'background-color',
  'font', 'font-family', 'font-size', 'font-style', 'font-weight', 'line-height', 'text-align', 'text-decoration',
  'text-transform', 'text-overflow', 'white-space', 'vertical-align', 'direction', 'display', 'visibility', 'overflow',
  'width', 'height', 'min-width', 'min-height', 'max-width', 'max-height',
  'margin', 'margin-top', 'margin-right', 'margin-bottom', 'margin-left',
  'padding', 'padding-top', 'padding-right', 'padding-bottom', 'padding-left',
  'border', 'border-top', 'border-right', 'border-bottom', 'border-left', 'border-color', 'border-style', 'border-width',
  'border-radius', 'border-collapse', 'border-spacing', 'box-shadow', 'text-shadow',
};

class _CssRule {
  _CssRule(this.selector, this.spec, this.order, this.decls);
  final String selector;
  final int spec;
  final int order;
  final List<(String, String, bool)> decls;
}

int _specificity(String sel) {
  final ids = '#'.allMatches(sel).length;
  final classes = '.'.allMatches(sel).length;
  final tags = RegExp(r'(^|[\s>+~])[a-zA-Z][\w-]*').allMatches(sel).length;
  return ids * 10000 + classes * 100 + tags;
}

List<(String, String, bool)> _parseDecls(String body) {
  final out = <(String, String, bool)>[];
  var depth = 0;
  var start = 0;
  void take(String part) {
    final i = part.indexOf(':');
    if (i <= 0) return;
    final prop = part.substring(0, i).trim().toLowerCase();
    var value = part.substring(i + 1).trim();
    final important = RegExp(r'!\s*important\s*$', caseSensitive: false).hasMatch(value);
    value = value.replaceAll(RegExp(r'!\s*important\s*$', caseSensitive: false), '').trim();
    if (value.isNotEmpty) out.add((prop, value, important));
  }

  for (var i = 0; i < body.length; i++) {
    final ch = body[i];
    if (ch == '(') depth++;
    if (ch == ')' && depth > 0) depth--;
    if (ch == ';' && depth == 0) {
      take(body.substring(start, i));
      start = i + 1;
    }
  }
  take(body.substring(start));
  return out;
}

/// Liest die einfachen Regeln aus den `<style>`-Blöcken (ohne `@media` & Co., ohne Pseudoklassen und
/// Attributwähler) und schreibt sie als `style` an die passenden Elemente. Eigene `style`-Angaben der Elemente
/// gewinnen, außer die Regel ist `!important`. Wer nur auf Klassen und Tags baut (Mailchimp, Substack, Newsletter-
/// Baukästen), sieht sonst Standardschrift, fehlende Abstände und Farben.
void _inlineStyleSheets(Document doc) {
  final styles = doc.querySelectorAll('style');
  if (styles.isEmpty) return;
  final rules = <_CssRule>[];
  var order = 0;
  for (final st in styles) {
    var css = st.text.replaceAll(RegExp(r'/\*.*?\*/', dotAll: true), '');
    css = css.replaceAll(RegExp(r'<!--|-->'), '').replaceAll(RegExp(r'@(import|charset)[^;]*;', caseSensitive: false), '');
    var i = 0;
    while (i < css.length) {
      final open = css.indexOf('{', i);
      if (open < 0) break;
      final head = css.substring(i, open).trim();
      var depth = 1;
      var j = open + 1;
      while (j < css.length && depth > 0) {
        if (css[j] == '{') depth++;
        if (css[j] == '}') depth--;
        j++;
      }
      final body = css.substring(open + 1, j > open + 1 ? j - 1 : open + 1);
      i = j;
      if (head.isEmpty || head.startsWith('@')) continue;
      final decls = [for (final d in _parseDecls(body)) if (_inlineProps.contains(d.$1) && !d.$2.contains('var(')) d];
      if (decls.isEmpty) continue;
      for (final raw in head.split(',')) {
        final sel = raw.trim();
        if (sel.isEmpty || sel.contains(':') || sel.contains('[') || sel.contains('@') || sel.contains('\\')) continue;
        rules.add(_CssRule(sel, _specificity(sel), order++, decls));
      }
    }
  }
  if (rules.isEmpty) return;
  rules.sort((a, b) => a.spec != b.spec ? a.spec.compareTo(b.spec) : a.order.compareTo(b.order));

  final collected = <Element, Map<String, (String, bool)>>{};
  for (final r in rules) {
    List<Element> hits;
    try {
      hits = doc.querySelectorAll(r.selector);
    } catch (_) {
      continue;
    }
    for (final el in hits) {
      final m = collected.putIfAbsent(el, () => {});
      for (final d in r.decls) {
        final old = m[d.$1];
        if (old != null && old.$2 && !d.$3) continue;
        m[d.$1] = (d.$2, d.$3);
      }
    }
  }
  collected.forEach((el, m) {
    var inline = el.attributes['style'] ?? '';
    final add = StringBuffer();
    m.forEach((prop, v) {
      if (_hasCss(inline, prop) && !v.$2) return;
      if (_hasCss(inline, prop)) inline = _stripCss(inline, [prop]);
      add.write('$prop:${v.$1};');
    });
    if (add.isEmpty) return;
    el.attributes['style'] = '$add${inline.trim()}';
  });
}

/// VML/Office-Reste (`<v:roundrect>`, `<o:p>`): VML fliegt raus, Office-Hüllen werden aufgelöst. Die Anzeige
/// würde sonst deren Inhalt als Text oder gar nichts ausgeben.
void _dropNamespaced(Element root) {
  for (final e in root.querySelectorAll('*').reversed.toList()) {
    final n = e.localName ?? '';
    if (!n.contains(':')) continue;
    if (n.startsWith('v:') || n.startsWith('w:') || n.startsWith('m:')) {
      e.remove();
    } else {
      final parent = e.parentNode;
      if (parent == null) continue;
      for (final c in e.nodes.toList()) {
        c.remove();
        parent.insertBefore(c, e);
      }
      e.remove();
    }
  }
}

/// Versteckte Vorschautexte (`max-height:0;overflow:hidden`, `visibility:hidden`) ohne
/// `display:none` kämen sichtbar durch, weil die Anzeige `overflow` nicht beschneidet.
void _hideInvisible(Element root) {
  for (final e in root.querySelectorAll('[style]')) {
    final st = e.attributes['style']!;
    if (_hasCss(st, 'display') && RegExp(r'(^|;)\s*display\s*:\s*none', caseSensitive: false).hasMatch(st)) continue;
    final zero = RegExp(r'(^|;)\s*(max-)?height\s*:\s*0(px|pt|em|%)?\s*(;|$)', caseSensitive: false).hasMatch(st);
    final clipped = RegExp(r'(^|;)\s*overflow\s*:\s*hidden', caseSensitive: false).hasMatch(st);
    final inv = RegExp(r'(^|;)\s*visibility\s*:\s*hidden', caseSensitive: false).hasMatch(st);
    if ((zero && clipped) || inv) e.attributes['style'] = _addStyle(st, 'display:none');
  }
}

/// Tabellenzellen mit `display:block` (Facebook, andere Benachrichtigungen): Im Browser bleiben sie Zellen einer Zeile,
/// die Anzeige machte daraus untereinander stehende Blöcke. `display` wird an Zellen deshalb ignoriert (außer `none`).
void _cellDisplay(Element root) {
  for (final e in root.querySelectorAll('td[style], th[style]')) {
    final st = e.attributes['style']!;
    if (!_hasCss(st, 'display')) continue;
    if (RegExp(r'(^|;)\s*display\s*:\s*none', caseSensitive: false).hasMatch(st)) continue;
    e.attributes['style'] = _stripCss(st, ['display']);
  }
}

/// `text-transform` kennt die Anzeige nicht (Beschriftungen wie „SPIELE“): die Texte werden gleich umgesetzt.
void _textTransform(Element root) {
  String conv(String t, String how) {
    switch (how) {
      case 'uppercase':
        return t.toUpperCase();
      case 'lowercase':
        return t.toLowerCase();
      default:
        return t.replaceAllMapped(RegExp(r'(^|\s)(\S)'), (m) => '${m[1]}${m[2]!.toUpperCase()}');
    }
  }

  void walk(Node n, String how) {
    for (final c in n.nodes.toList()) {
      if (c is Text) {
        c.data = conv(c.data, how);
      } else if (c is Element) {
        walk(c, how);
      }
    }
  }

  for (final e in root.querySelectorAll('[style]')) {
    final m = RegExp(r'(^|;)\s*text-transform\s*:\s*(uppercase|lowercase|capitalize)', caseSensitive: false).firstMatch(e.attributes['style']!);
    if (m != null) walk(e, m[2]!.toLowerCase());
  }
}

/// Bereinigt HTML aus einer Mail mit einer Positivliste:
/// - Skripte, Formulare, eingebettete Fremdinhalte, Ereignis-Attribute fliegen raus.
/// - Links nur http(s), mailto, tel, Anker.
/// - Externe Bilder und CSS-`url()` nur mit [allowRemote]; `cid:`-Bilder werden aus
///   [cidImages] (Content-ID → data:-URI) ersetzt.
CleanHtml sanitizeMailHtml(String input, {bool allowRemote = false, Map<String, String> cidImages = const {}, bool pageBackground = false}) {
  final doc = html_parser.parse(input);
  var blocked = false;
  _inlineStyleSheets(doc);
  _dropNamespaced(doc.body ?? doc.documentElement!);
  // Hintergrund der Mail (`<body bgcolor>` oder `<body style="background…">`): Der Körper selbst wird nicht
  // ausgegeben, also wandert die Farbe auf einen Umschlag.
  String? pageBg;
  final bodyEl = doc.body;
  if (pageBackground && bodyEl != null) {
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

  // <style>-Blöcke wertet die Anzeige nicht aus: Ihre einfachen Regeln stehen schon als `style` an den Elementen
  // (_inlineStyleSheets), die Blöcke selbst fliegen mit raus (auch externe Verweise darin).
  final body = doc.body ?? doc.documentElement!;
  clean(body);
  _hideInvisible(body);
  _cellDisplay(body);
  _textTransform(body);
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
  // Zelle mit Inhalt (Bild, Link, Text), im Gegensatz zu reinen Abstandszellen (`&nbsp;`, leer).
  bool hasContent(Element c) => c.querySelector('img, svg') != null || c.text.replaceAll(RegExp(r'[\s\u00a0]+'), '').isNotEmpty;

  bool compactGrid(Element t, List<Element> rows) {
    // Kopfleisten mit Logo und Symbolen nebeneinander (Benachrichtigungs-Mails): keine Unter-Tabellen, kurze Zellen,
    // mindestens eine Zeile mit zwei Inhaltszellen. Die Abstandszellen dazwischen zählen nicht, die Zeilen dürfen
    // unterschiedlich viele Zellen haben (Abstandszeile mit `colspan`).
    if (t.querySelector('table') == null) {
      var wide = false;
      var short = true;
      for (final r in rows) {
        final cells = r.children.where((c) => c.localName == 'td' || c.localName == 'th').toList();
        if (cells.where(hasContent).length >= 2) wide = true;
        if (cells.any((c) => c.text.replaceAll(RegExp(r'\s+'), ' ').trim().length > 30)) short = false;
      }
      if (wide && short) return true;
    }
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
    final cellPad = _pxAttr(t, 'cellpadding');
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
        final align = (cell.attributes['align'] ?? rows[i].attributes['align'])?.toLowerCase();
        if (cellPad != null && !_hasCss(style, 'padding') && !_hasCss(style, 'padding-top')) style = addStyle(style, 'padding:${cellPad}px');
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
