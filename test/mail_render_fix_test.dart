import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_widget_from_html_core/flutter_widget_from_html_core.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/mail/mail_html.dart';

/// Nachgebaute Aufbauten aus Versand- und Newsletter-Mails (erfundene Texte): dunkle Mail mit `bgcolor`,
/// Statusleiste mit Prozentspalten und schmalen Kreis-Tabellen, Logo mit nur einer Höhe.
const _png = 'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==';

String _step(String label, {bool done = true}) {
  final bg = done ? '#003D32' : '#E9E7E7';
  return '<td width="25%" valign="top"><table width="100%" border="0" cellpadding="0" cellspacing="0"><tr><td style="height:18px">'
      '<table width="100%" border="0" cellpadding="0" cellspacing="0"><tr>'
      '<td width="50%" height="18"><table width="100%"><tr><td height="7"></td></tr><tr><td height="4" style="background:$bg"></td></tr></table></td>'
      '<td height="18"><table width="18" border="0" cellpadding="0" cellspacing="0"><tr><td width="18" height="18" align="center">'
      '<div style="border-radius:18px;background:$bg"><img src="$_png" width="19" height="19" style="width:18px;height:18px;display:block" alt="ok"></div></td></tr></table></td>'
      '<td width="50%" height="18"><table width="100%"><tr><td height="7"></td></tr><tr><td height="4" style="background:$bg"></td></tr></table></td>'
      '</tr></table></td></tr><tr><td height="5"></td></tr><tr><td><div style="text-align:center">$label</div></td></tr></table></td>';
}

final _tracker = '<table width="100%"><tr><td><table width="100%"><tr><td>'
    '<table role="list" width="100%" border="0" cellpadding="0" cellspacing="0"><tr>'
    '${_step('Bestellt')}${_step('Versendet')}${_step('In Zustellung', done: false)}${_step('Zugestellt', done: false)}'
    '</tr></table></td></tr></table></td></tr></table>';

void main() {
  group('Hintergrundfarben', () {
    test('body bgcolor wandert auf einen Umschlag', () {
      final c = sanitizeMailHtml('<html><body bgcolor="#252525"><p>Hallo</p></body></html>');
      expect(c.html, startsWith('<div style="background-color:#252525">'));
      expect(c.html, contains('Hallo'));
    });

    test('body style background-color und Hexwert ohne Raute', () {
      expect(sanitizeMailHtml('<body style="margin:0;background-color:#fed300"><p>x</p></body>').html, contains('background-color:#fed300'));
      expect(sanitizeMailHtml('<body bgcolor="505050"><p>x</p></body>').html, contains('background-color:#505050'));
    });

    test('ohne Hintergrund kein Umschlag; Unfug wird nicht übernommen', () {
      expect(sanitizeMailHtml('<body><p>x</p></body>').html, isNot(contains('background')));
      final c = sanitizeMailHtml('<body bgcolor="red;x:y\\"><p>x</p></body>');
      expect(c.html, isNot(contains('x:y')));
    });

    test('bgcolor an Tabellen, Zeilen und Zellen wird zu CSS, auch nach dem Entschachteln', () {
      const deep = '<table bgcolor="#000000"><tr><td><table bgcolor="#505050"><tr><td><table bgcolor="#fed300"><tr><td bgcolor="#E6E6E6">'
          '<table><tr><td>Beiträge der Woche</td></tr></table></td></tr></table></td></tr></table></td></tr></table>';
      final h = sanitizeMailHtml(deep).html;
      expect(h, isNot(contains('<table')));
      for (final c in ['#000000', '#505050', '#fed300', '#E6E6E6']) {
        expect(h, contains('background-color:$c'), reason: c);
      }
    });
  });

  group('Größen', () {
    test('schmale Tabellen behalten beim Entschachteln ihre Breite (Kreise, Ikonen)', () {
      final h = sanitizeMailHtml(_tracker).html;
      expect(h, contains('width:18px'));
    });

    test('Bild mit nur einer Höhe verliert die Höhe, Bild mit Breite bleibt', () {
      final h = sanitizeMailHtml('<img src="$_png" height="36" style="height:36px;max-height:36px;display:block"><img src="$_png" width="24" height="30">').html;
      final imgs = RegExp('<img[^>]*>').allMatches(h).map((m) => m[0]!).toList();
      expect(imgs[0], isNot(contains('height')));
      expect(imgs[0], contains('max-width:100%'));
      expect(imgs[1], contains('width="24"'));
      expect(imgs[1], contains('height="30"'));
    });
  });

  testWidgets('Statusleiste bleibt vierspaltig nebeneinander', (t) async {
    t.view.physicalSize = const Size(600, 1200);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final clean = sanitizeMailHtml(_tracker).html;
    await t.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(child: HtmlWidget(clean, buildAsync: false)))));
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await t.pump(const Duration(milliseconds: 300));
    expect(t.takeException(), isNull);
    final pos = <String, Offset>{};
    for (final label in ['Bestellt', 'Versendet', 'In Zustellung', 'Zugestellt']) {
      for (final e in find.byType(RichText).evaluate()) {
        final rt = e.widget as RichText;
        if (rt.text.toPlainText(includeSemanticsLabels: false).trim() == label) {
          pos[label] = t.getCenter(find.byWidget(rt));
        }
      }
      expect(pos.containsKey(label), isTrue, reason: '$label fehlt');
    }
    final ys = pos.values.map((o) => o.dy).toList();
    expect(ys.reduce((a, b) => a > b ? a : b) - ys.reduce((a, b) => a < b ? a : b), lessThan(4), reason: 'Schritte stehen nicht in einer Zeile: $pos');
    final xs = pos.values.map((o) => o.dx).toList();
    for (var i = 1; i < xs.length; i++) {
      expect(xs[i], greaterThan(xs[i - 1] + 40), reason: 'Reihenfolge/Abstand: $pos');
    }
  });

  testWidgets('dunkle Mail: Umschlag mit Hintergrund, weißer Text bleibt sichtbar eingepackt', (t) async {
    final clean = sanitizeMailHtml('<body bgcolor="#252525"><table><tr><td style="color:#ffffff">Weiß auf Dunkel</td></tr></table></body>').html;
    await t.pumpWidget(MaterialApp(home: Scaffold(body: HtmlWidget(clean, buildAsync: false))));
    await t.pump(const Duration(milliseconds: 200));
    expect(t.takeException(), isNull);
    expect(find.textContaining('Weiß auf Dunkel', findRichText: true), findsOneWidget);
    final boxes = t.widgetList<DecoratedBox>(find.byType(DecoratedBox)).where((b) {
      final d = b.decoration;
      return d is BoxDecoration && d.color == const Color(0xFF252525);
    });
    expect(boxes, isNotEmpty, reason: 'Hintergrund #252525 wird nicht gezeichnet');
  });
}
