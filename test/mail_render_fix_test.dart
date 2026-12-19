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
      final c = sanitizeMailHtml('<html><body bgcolor="#252525"><p>Hallo</p></body></html>', pageBackground: true);
      expect(c.html, startsWith('<div style="background-color:#252525">'));
      expect(c.html, contains('Hallo'));
    });

    test('body style background-color und Hexwert ohne Raute', () {
      expect(sanitizeMailHtml('<body style="margin:0;background-color:#fed300"><p>x</p></body>', pageBackground: true).html, contains('background-color:#fed300'));
      expect(sanitizeMailHtml('<body bgcolor="505050"><p>x</p></body>', pageBackground: true).html, contains('background-color:#505050'));
    });

    test('ohne Schalter (Antwort-Zitat) kein Umschlag', () {
      expect(sanitizeMailHtml('<body bgcolor="#252525"><p>x</p></body>').html, isNot(contains('background')));
    });

    test('ohne Hintergrund kein Umschlag; Unfug wird nicht übernommen', () {
      expect(sanitizeMailHtml('<body><p>x</p></body>', pageBackground: true).html, isNot(contains('background')));
      final c = sanitizeMailHtml('<body bgcolor="red;x:y\\"><p>x</p></body>', pageBackground: true);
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
    expect(ys.reduce((a, b) => a > b ? a : b) - ys.reduce((a, b) => a < b ? a : b), lessThan(25), reason: 'Schritte stehen nicht in einer Zeile: $pos');
    final xs = pos.values.map((o) => o.dx).toList();
    for (var i = 1; i < xs.length; i++) {
      expect(xs[i], greaterThan(xs[i - 1] + 40), reason: 'Reihenfolge/Abstand: $pos');
    }
  });

  testWidgets('dunkle Mail: Umschlag mit Hintergrund, weißer Text bleibt sichtbar eingepackt', (t) async {
    final clean = sanitizeMailHtml('<body bgcolor="#252525"><table><tr><td style="color:#ffffff">Weiß auf Dunkel</td></tr></table></body>', pageBackground: true).html;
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

  group('Allgemeine Angleichung', () {
    test('Regeln aus <style> landen als style an den Elementen, eigener style gewinnt, important überstimmt', () {
      final h = sanitizeMailHtml('<style>p{color:#111;font-size:14px} .a{color:#222} #x{color:#333} .b{color:#444!important} @media (max-width:480px){p{color:#999}}</style>'
          '<p>1</p><p class="a">2</p><p class="a" id="x">3</p><p class="b" style="color:#555">4</p><p class="a" style="color:#666">5</p>').html;
      expect(h, contains('color:#111;font-size:14px;'));
      expect(h, contains('color:#222'));
      expect(h, contains('color:#333'));
      expect(h, contains('color:#444'));
      expect(h, isNot(contains('#555')));
      expect(h, contains('color:#666'));
      expect(h, isNot(contains('#999')));
      expect(h, isNot(contains('<style')));
    });

    test('Pseudoklassen, Attributwähler, var() und Herstellerzeug werden nicht übernommen', () {
      final h = sanitizeMailHtml('<style>a:hover{color:red} [data-x] p{color:blue} p{color:var(--c);mso-line-height-rule:exactly;margin:0}</style><p>t</p>').html;
      expect(h, isNot(contains('red')));
      expect(h, isNot(contains('blue')));
      expect(h, isNot(contains('var(')));
      expect(h, isNot(contains('mso-')));
      expect(h, contains('margin:0'));
    });

    test('url() in Regeln wird ohne Freigabe blockiert', () {
      final c = sanitizeMailHtml('<style>div{background:url(https://example.org/x.png)}</style><div>t</div>');
      expect(c.html, isNot(contains('https://')));
      expect(c.blockedRemote, isTrue);
    });

    test('text-transform wird auf die Texte angewendet', () {
      final h = sanitizeMailHtml('<div style="text-transform:uppercase">Spiele <b>mehr</b></div><span style="text-transform:capitalize">hallo welt</span>').html;
      expect(h, contains('SPIELE'));
      expect(h, contains('MEHR'));
      expect(h, contains('Hallo Welt'));
    });

    test('versteckte Vorschautexte bekommen display:none', () {
      final h = sanitizeMailHtml('<div style="max-height:0;overflow:hidden;color:#fff">Vorschau</div><div style="visibility:hidden">x</div><div style="height:0">Ok</div>').html;
      expect(RegExp('display:none').allMatches(h).length, 2);
    });

    test('Office-Namensräume: VML raus, o:p aufgelöst', () {
      final h = sanitizeMailHtml('<p>A<o:p>B</o:p></p><v:roundrect><v:textbox>VML</v:textbox></v:roundrect>').html;
      expect(h, contains('AB'));
      expect(h, isNot(contains('VML')));
      expect(h, isNot(contains('o:p')));
    });

    test('Bildattribute: 100 % ins CSS, px zur Zahl, auto entfällt', () {
      final h = sanitizeMailHtml('<img src="$_png" width="100%" height="auto"><img src="$_png" width="120px" height="60px">').html;
      final imgs = RegExp('<img[^>]*>').allMatches(h).map((m) => m[0]!).toList();
      expect(imgs[0], contains('width:100%'));
      expect(imgs[0], isNot(contains('width="')));
      expect(imgs[0], isNot(contains('height')));
      expect(imgs[1], contains('width="120"'));
      expect(imgs[1], contains('height="60"'));
    });

    test('cellpadding und Zeilen-align überleben das Entschachteln', () {
      final h = sanitizeMailHtml('<table cellpadding="7"><tr><td><table><tr><td><table><tr align="center"><td><table cellpadding="9"><tr align="right"><td>Beiträge der Woche</td></tr></table></td></tr></table></td></tr></table></td></tr></table>').html;
      expect(h, contains('padding:9px'));
      expect(h, contains('text-align:right'));
    });

    test('Zellen mit display:block bleiben Zellen, display:none bleibt', () {
      final h = sanitizeMailHtml(
        '<table><tr><td width="32" style="display:block;width:32px;color:#111">A</td><td style="display:block">B</td><td style="display:none">C</td></tr></table>',
      ).html;
      expect(RegExp(r'<td[^>]*display:\s*block').hasMatch(h), isFalse);
      expect(h, contains('width:32px'));
      expect(h, contains('color:#111'));
      expect(h, contains('display:none'));
    });

    test('Kopfleiste mit Symbolen nebeneinander bleibt in tief verschachtelten Mails eine Zeile', () {
      const sp = '<td width="15" style="display:block;width:15px;">&nbsp;&nbsp;&nbsp;</td><td style="width:4px;"></td>';
      final head = '<table width="100%"><tr><td height="15" colspan="3">&nbsp;</td></tr>'
          '<tr><td width="32"><a href="https://example.com/a"><img width="32" height="32" src="$_png"></a></td>$sp'
          '<td width="32"><a href="https://example.com/b"><img width="37" height="37" src="$_png"></a></td>$sp'
          '<td width="32"><a href="https://example.com/c"><img width="37" height="37" src="$_png"></a></td></tr>'
          '<tr><td colspan="100">&nbsp;</td></tr></table>';
      final h = sanitizeMailHtml('<table><tr><td><table><tr><td><table><tr><td><table><tr><td>$head<p>Karte</p></td></tr></table></td></tr></table></td></tr></table></td></tr></table>').html;
      expect(RegExp(r'<tr[^>]*>(?:(?!</tr>)[\s\S])*<img(?:(?!</tr>)[\s\S])*<img(?:(?!</tr>)[\s\S])*<img').hasMatch(h), isTrue, reason: h);
      expect(h, contains('Karte'));
    });
  });

}
