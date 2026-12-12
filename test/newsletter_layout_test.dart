import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_widget_from_html_core/flutter_widget_from_html_core.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/mail/mail_html.dart';

/// Verschachtelte Newsletter-Tabellen (Aufbau eines echten Newsletters, Links und Namen entfernt) dürfen nicht
/// auf Buchstabenbreite zusammenfallen: Die Überschrift muss in einer Zeile stehen.
Future<({double w, double h})> _heading(WidgetTester t, String html, double width) async {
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
  for (final e in find.byType(RichText).evaluate()) {
    final rt = e.widget as RichText;
    if (rt.text.toPlainText(includeSemanticsLabels: false).contains('Beiträge')) {
      final s = t.getSize(find.byWidget(rt));
      return (w: s.width, h: s.height);
    }
  }
  return (w: -1.0, h: -1.0);
}

void main() {
  final raw = File('test/fixtures/newsletter_nested_tables.html').readAsStringSync();

  testWidgets('tief verschachtelter Newsletter: Überschrift einzeilig, Telefon- und Tabletbreite', (t) async {
    final clean = sanitizeMailHtml(raw).html;
    for (final width in [420.0, 1000.0]) {
      final m = await _heading(t, clean, width);
      expect(m.w, greaterThan(250), reason: 'Überschrift bei $width dp zu schmal: ${m.w} x ${m.h}');
      expect(m.h, lessThan(40), reason: 'Überschrift bei $width dp umbrochen: ${m.w} x ${m.h}');
    }
  });

  test('einfache Mails behalten ihre Tabellenbreiten', () {
    final c = sanitizeMailHtml('<table width="100%"><tr><td><table width="600"><tr><td>Hallo Welt, das ist ein Text</td></tr></table></td></tr></table>');
    expect(c.html, contains('width="100%"'));
    expect(c.html, contains('width="600"'));
  });

  test('ab vier Tabellenebenen werden einspaltige Layout-Tabellen zu Blöcken', () {
    final c = sanitizeMailHtml(
      '<table width="100%"><tr><td><table width="844"><tr><td><table width="100%"><tr><td><table width="100%"><tr><td>Beiträge</td></tr></table></td></tr></table></td></tr></table></td></tr></table>',
    );
    expect(c.html, isNot(contains('<table')));
    expect(c.html, contains('Beiträge'));
  });

  test('Mehrspaltige Tabellen bleiben Tabellen, auch in tiefen Newslettern', () {
    final c = sanitizeMailHtml(
      '<table><tr><td><table><tr><td><table><tr><td><table><tr><td>A</td><td>B</td></tr></table></td></tr></table></td></tr></table></td></tr></table>',
    );
    expect(c.html, contains('<table'));
    expect(c.html, contains('>A<'));
    expect(c.html, contains('>B<'));
  });

  test('keine Platzhalter-Reste im Ergebnis', () {
    expect(sanitizeMailHtml(raw).html, isNot(contains(r'$1')));
  });
}
