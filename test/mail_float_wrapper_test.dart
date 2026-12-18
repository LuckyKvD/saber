import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_widget_from_html_core/flutter_widget_from_html_core.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/mail/mail_html.dart';

/// Eine Mail, die komplett in `float:left;width:0` steckt (Aufbau einer echten Benachrichtigungs-Mail, Namen und
/// Links ersetzt), darf nicht auf Buchstabenbreite zusammenfallen.
Future<Size?> _find(WidgetTester t, String html, String needle) async {
  await t.binding.setSurfaceSize(const Size(900, 3000));
  await t.pumpWidget(
    MaterialApp(home: Scaffold(body: SingleChildScrollView(child: HtmlWidget(html, buildAsync: false)))),
  );
  for (var i = 0; i < 5; i++) {
    await t.pump(const Duration(milliseconds: 200));
  }
  for (final e in find.byType(RichText).evaluate()) {
    final rt = e.widget as RichText;
    if (rt.text.toPlainText(includeSemanticsLabels: false).contains(needle)) return t.getSize(find.byWidget(rt));
  }
  return null;
}

void main() {
  final raw = File('test/fixtures/newsletter_float_wrapper.html').readAsStringSync();

  test('float und width:0 werden entfernt, andere Angaben bleiben', () {
    final c = sanitizeMailHtml('<div style="float:left;width:0"><p style="width:50%;float: right; color:red">Text</p></div>').html;
    expect(c, isNot(contains('float')));
    expect(c, isNot(contains('width:0')));
    expect(c, contains('width:50%'));
    expect(c, contains('color:red'));
  });

  test('Breite 0 ohne float bleibt unberührt', () {
    expect(sanitizeMailHtml('<div style="width:0;color:red">x</div>').html, contains('width:0'));
  });

  testWidgets('Überschrift und Zeilen stehen in voller Breite', (t) async {
    addTearDown(() => t.binding.setSurfaceSize(null));
    final clean = sanitizeMailHtml(raw).html;
    for (final needle in ['hat deinen Beitrag gelikt', 'War diese E-Mail']) {
      final s = await _find(t, clean, needle);
      expect(s, isNotNull, reason: '$needle fehlt');
      // Der Test-Zeichensatz ist ein Blockschrift mit Zeichenbreite = Schriftgröße; Buchstabe-je-Zeile wäre höchstens
      // eine Zeichenbreite (24) schmal. Die Höhe sagt hier wegen der breiten Zeichen nichts.
      expect(s!.width, greaterThan(100), reason: '$needle zu schmal: ${s.width} x ${s.height}');
    }
  });
}
