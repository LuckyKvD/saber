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

/// Bereinigt HTML aus einer Mail mit einer Positivliste:
/// - Skripte, Formulare, eingebettete Fremdinhalte, Ereignis-Attribute fliegen raus.
/// - Links nur http(s), mailto, tel, Anker.
/// - Externe Bilder und CSS-`url()` nur mit [allowRemote]; `cid:`-Bilder werden aus
///   [cidImages] (Content-ID → data:-URI) ersetzt.
CleanHtml sanitizeMailHtml(String input, {bool allowRemote = false, Map<String, String> cidImages = const {}}) {
  final doc = html_parser.parse(input);
  var blocked = false;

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
          child.attributes[entry.key] = v;
        }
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
  _widenTables(body);
  return CleanHtml(_flattenDeepTables(body, body.innerHtml), blockedRemote: blocked);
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

/// Newsletter bauen ihr Layout aus vielen ineinander geschachtelten Tabellen mit `width="100%"`/`width="844"`.
/// Die Anzeige löst solche Prozentbreiten in Tabellen ohne feste Elternbreite auf die Mindestbreite auf
/// (eine Überschrift wird Buchstabe für Buchstabe umbrochen). Ab vier Tabellenebenen entfallen deshalb alle
/// `width`-Attribute der Tabellen; die Inhalte nehmen dann ihre natürliche Breite. Einfache Mails bleiben unberührt.
/// Gemessen an einem echten Newsletter: Überschrift vorher 84 px breit, 4+ Zeilen; danach eine Zeile.
String _flattenDeepTables(Element root, String html) {
  var deepest = 0;
  for (final t in root.querySelectorAll('table')) {
    var depth = 0;
    for (Element? p = t.parent; p != null; p = p.parent) {
      if (p.localName == 'table') depth++;
    }
    if (depth > deepest) deepest = depth;
  }
  if (deepest < 3) return html;
  // Auf dem fertigen Text statt am Baum: Das ist die gemessene Variante (Überschrift 342 x 20 statt 84 x 192).
  return html.replaceAll(RegExp(r'(<table[^>]*?) width="[^"]*"'), r'$1');
}
