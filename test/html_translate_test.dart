import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/translate/html_translate.dart';

void main() {
  test('nur Textstellen werden übersetzt, Gerüst und Leerraum bleiben', () async {
    const html = '<style>p{color:red}</style><table><tr><td> Hello world </td><td><a href="https://x.invalid/a">Click</a></td></tr></table><p>12345</p>';
    final seen = <String>[];
    final out = await translateHtmlTexts(html, (t) async {
      seen.addAll(t);
      return [for (final x in t) x.toUpperCase()];
    });
    expect(seen, ['Hello world', 'Click']);
    expect(out, contains('> HELLO WORLD <'));
    expect(out, contains('href="https://x.invalid/a">CLICK</a>'));
    expect(out, contains('p{color:red}'));
    expect(out, contains('<p>12345</p>'));
  });

  test('lange Mail: alle Textstellen kommen zurück, nichts fehlt am Ende', () async {
    final html = '<div>${[for (var i = 0; i < 300; i++) '<p>Absatz $i text</p>'].join()}</div>';
    final out = await translateHtmlTexts(html, (t) async => [for (final x in t) 'X $x']);
    expect(out, contains('X Absatz 0 text'));
    expect(out, contains('X Absatz 299 text'));
  });

  test('ohne Text bleibt das HTML erhalten', () async {
    final out = await translateHtmlTexts('<div><img src="data:image/png;base64,AAAA"></div>', (t) async => fail('nicht aufrufen'));
    expect(out, contains('base64,AAAA'));
  });
}
