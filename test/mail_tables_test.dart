import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/mail/mail_html.dart';

void main() {
  test('äußere Tabellen ohne Breite werden 100 % breit', () {
    final c = sanitizeMailHtml('<table><tr><td><table style="max-width:600px"><tr><td>Hallo</td></tr></table></td></tr></table>');
    expect(RegExp('width:100%').allMatches(c.html).length, 2);
    expect(c.html, contains('max-width:600px;width:100%'));
  });

  test('vorhandene Breite bleibt, tiefe Tabellen bleiben schmal', () {
    final c = sanitizeMailHtml(
      '<table width="500"><tr><td><table style="width:50%"><tr><td>'
      '<table><tr><td>Knopf</td></tr></table></td></tr></table></td></tr></table>',
    );
    expect(c.html, isNot(contains('width:100%')));
    expect(c.html, contains('width="500"'));
    expect(c.html, contains('width:50%'));
  });

  test('tiefe Tabellen mit Text werden breit, Knöpfe bleiben schmal', () {
    final c = sanitizeMailHtml(
      '<table><tr><td><table><tr><td><table><tr><td>Beiträge der Woche</td></tr></table>'
      '<table><tr><td>Knopf</td></tr></table></td></tr></table></td></tr></table>',
    );
    expect(RegExp('width:100%').allMatches(c.html).length, 3);
  });
}
