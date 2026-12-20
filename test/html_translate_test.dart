import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/translate/html_translate.dart';
import 'package:saber/data/translate/ml_translate.dart';
import 'package:saber/data/translate/translator.dart';

void main() {
  test('nur Textstellen werden übersetzt, Gerüst und Leerraum bleiben', () async {
    const html = '<table><tr><td> Hello world </td><td><a href="https://x.invalid/a">Click</a></td></tr></table><p>12345</p>';
    final seen = <String>[];
    final out = await translateHtmlTexts(html, (t) async {
      seen.addAll(t);
      return [for (final x in t) x.toUpperCase()];
    });
    expect(seen, ['Hello world', 'Click']);
    expect(out, contains('> HELLO WORLD <'));
    expect(out, contains('href="https://x.invalid/a">CLICK</a>'));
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

  test('DeepL-Kontingent erschöpft (456) liefert die eigene Ausnahme, damit die KI angeboten werden kann', () {
    expect(() => Translator.parseDeepl(456, '', 1), throwsA(isA<TranslateQuotaException>()));
    expect(() => Translator.parseDeepl(429, '', 1), throwsA(isA<TranslateException>().having((e) => e is TranslateQuotaException, 'Kontingent', false)));
    expect(Translator.parseDeepl(200, '{"translations":[{"text":"Hallo"}]}', 1), ['Hallo']);
  });

  test('ML Kit: Sprachcode, Zeilen teilen und wieder zusammensetzen', () {
    expect(MlTranslate.code('EN-GB'), 'en');
    expect(MlTranslate.code('DE'), 'de');
    expect(MlTranslate.code('PT-PT'), 'pt');
    final (lines, counts) = MlTranslate.split(['a\nb', '', 'c']);
    expect(lines, ['a', 'b', '', 'c']);
    expect(counts, [2, 1, 1]);
    expect(MlTranslate.join(['A', 'B', '', 'C'], counts), ['A\nB', '', 'C']);
  });
}
