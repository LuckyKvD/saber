import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_widget_from_html_core/flutter_widget_from_html_core.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/mail/mail_html.dart';

/// Verschachtelte Newsletter-Tabellen (Galaxus-Aufbau, Links und Namen entfernt) dürfen nicht auf
/// Buchstabenbreite zusammenfallen: Die Überschrift muss in einer Zeile stehen.
Future<({double w, double h})> _measure(WidgetTester t, String html, double width, String needle) async {
  await t.binding.setSurfaceSize(Size(width + 40, 4000));
  await t.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: Padding(padding: const EdgeInsets.all(20), child: HtmlWidget(html, buildAsync: false)),
        ),
      ),
    ),
  );
  for (var i = 0; i < 5; i++) {
    await t.pump(const Duration(milliseconds: 200));
  }
  final total = t.getSize(find.byType(HtmlWidget));
  final hits = <String>[];
  for (final e in find.byType(RichText).evaluate()) {
    final rt = e.widget as RichText;
    final txt = rt.text.toPlainText(includeSemanticsLabels: false).replaceAll('\n', ' ');
    if (txt.contains(needle)) {
      final s = t.getSize(find.byWidget(rt));
      hits.add('${s.width.round()}x${s.height.round()}');
    }
  }
  if (hits.isEmpty) return (w: -1.0, h: total.height);
  final parts = hits.first.split('x');
  return (w: double.parse(parts[0]), h: double.parse(parts[1]));
}

void main() {
  final raw = File('test/fixtures/newsletter_nested_tables.html').readAsStringSync();

  testWidgets('Überschrift bleibt in einer Zeile (Telefonbreite)', (t) async {
    final clean = sanitizeMailHtml(raw).html;
    final variants = <String, String>{
      'V0 so wie Feder es heute aufbereitet': clean,
      'V1 ohne !important': clean.replaceAll('!important', ''),
      'V2 ohne max-width': clean.replaceAll(RegExp(r'max-width\s*:\s*[^;"]+;?'), ''),
      'V3 ohne align=center': clean.replaceAll('align="center"', ''),
      'V4 ohne feste Breite 844': clean.replaceAll('width="844"', 'width="100%"'),
      'V5 ohne Breite-Attribute an Tabellen': clean.replaceAll(RegExp(r'(<table[^>]*?) width="[^"]*"'), r'$1'),
      'V6 ohne Bedingungskommentare': clean.replaceAll(RegExp(r'<!\[(if [^\]]*|endif)\]>'), ''),
      'V7 ohne style-Breiten': clean.replaceAll(RegExp(r'(?<![-a-z])width\s*:\s*[^;"]+;?'), ''),
    };
    final lines = <String>[];
    var ok0 = true;
    for (final e in variants.entries) {
      final m = await _measure(t, e.value, 420, 'Beiträge');
      final n = await _measure(t, e.value, 1000, 'Beiträge');
      lines.add('${e.key}: 420dp -> ${m.w.round()} x ${m.h.round()}; 1000dp -> ${n.w.round()} x ${n.h.round()}');
      if (e.key.startsWith('V0') && (m.h < 0 || m.h > 70)) ok0 = false;
    }
    fail('Messwerte (Diagnose, absichtlich rot):\n${lines.join('\n')}\nok0=$ok0');
  });
}
