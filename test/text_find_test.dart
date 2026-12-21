import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/text_find.dart';

void main() {
  test('Treffer: Groß-/Kleinschreibung, Umlaute, ß, Stellen im Original', () {
    const t = 'Die Grüße von Müller und Mueller. STRASSE oder Straße?';
    final h = TextFind.find(t, 'gruesse');
    expect(h.length, 1);
    expect(t.substring(h.first.start, h.first.end), 'Grüße');
    final m = TextFind.find(t, 'mueller');
    expect(m.map((x) => t.substring(x.start, x.end)), ['Müller', 'Mueller']);
    final s = TextFind.find(t, 'strasse');
    expect(s.map((x) => t.substring(x.start, x.end)), ['STRASSE', 'Straße']);
    expect(TextFind.find(t, '').isEmpty, isTrue);
  });

  test('Genaue Suche mit Groß-/Kleinschreibung', () {
    const t = 'Haus haus HAUS';
    expect(TextFind.find(t, 'haus', matchCase: true).length, 1);
    expect(TextFind.find(t, 'haus').length, 3);
  });

  test('Ersetzen und ganze Zelle', () {
    expect(TextFind.replaceAll('Müller, mueller', 'mueller', 'Meier'), 'Meier, Meier');
    expect(TextFind.replaceAll('abc', 'x', 'y'), 'abc');
    expect(TextFind.same('Größe', 'GROESSE'), isTrue);
    expect(TextFind.same('Größe', 'Grosse', matchCase: true), isFalse);
  });
}
