import 'package:html/dom.dart';
import 'package:html/parser.dart' as html_parser;

/// Schützt eingebettete Bilddaten (data:-Adressen) vor der Übersetzung:
/// sie wären riesig und müssen unverändert bleiben.
class MaskedHtml {
  MaskedHtml(this.html, this.parts);
  final String html;
  final List<String> parts;

  static final _data = RegExp(r'data:[^"\x27\s)]+', caseSensitive: false);

  static MaskedHtml mask(String input) {
    final parts = <String>[];
    final out = input.replaceAllMapped(_data, (m) {
      parts.add(m.group(0)!);
      return 'data:feder-mask-${parts.length - 1}';
    });
    return MaskedHtml(out, parts);
  }

  /// Setzt die Originaldaten wieder ein.
  String restore(String translated) => translated.replaceAllMapped(
    RegExp(r'data:feder-mask-(\d+)'),
    (m) {
      final i = int.parse(m.group(1)!);
      return i < parts.length ? parts[i] : m.group(0)!;
    },
  );
}

/// Übersetzt nur die Textstellen eines HTML-Dokuments und lässt das Gerüst unangetastet.
/// Grund: Eine KI, die das ganze HTML als einen Block zurückgeben soll, bricht bei langen Mails ab
/// (Ausgabegrenze), und alles nach der Abbruchstelle fehlt. Einzelne kurze Texte laufen in Paketen
/// und fallen höchstens einzeln auf das Original zurück.
Future<String> translateHtmlTexts(
  String html,
  Future<List<String>> Function(List<String> texts) translate,
) async {
  final doc = html_parser.parse(html);
  final body = doc.body ?? doc.documentElement!;
  final nodes = <Text>[];
  final letters = RegExp(r'\p{L}', unicode: true);
  void walk(Node n) {
    for (final c in n.nodes) {
      if (c is Text) {
        if (letters.hasMatch(c.data)) nodes.add(c);
      } else if (c is Element) {
        final t = c.localName;
        if (t == 'style' || t == 'script' || t == 'head') continue;
        walk(c);
      }
    }
  }

  walk(body);
  if (nodes.isEmpty) return body.innerHtml;
  final lead = <String>[], trail = <String>[], texts = <String>[];
  for (final n in nodes) {
    final d = n.data;
    final core = d.trim();
    final start = d.indexOf(core);
    lead.add(d.substring(0, start));
    trail.add(d.substring(start + core.length));
    texts.add(core);
  }
  final out = await translate(texts);
  for (var i = 0; i < nodes.length && i < out.length; i++) {
    nodes[i].data = '${lead[i]}${out[i]}${trail[i]}';
  }
  return body.innerHtml;
}
