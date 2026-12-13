import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/browser/chrome_hosts.dart';

void main() {
  test('Treffer für Host, www und Subdomain, nicht für Fremde', () {
    const l = ['beispiel.de'];
    expect(ChromeHosts.contains(l, 'https://www.beispiel.de/a'), isTrue);
    expect(ChromeHosts.contains(l, 'https://m.beispiel.de/'), isTrue);
    expect(ChromeHosts.contains(l, 'https://nichtbeispiel.de/'), isFalse);
    expect(ChromeHosts.contains(l, 'about:blank'), isFalse);
  });

  test('Ein- und Ausschalten', () {
    final an = ChromeHosts.toggle([], 'https://www.beispiel.de/x');
    expect(an, ['beispiel.de']);
    expect(ChromeHosts.toggle(an, 'https://beispiel.de/'), isEmpty);
    expect(ChromeHosts.toggle(an, 'about:blank'), an);
  });

  test('Speichern und Lesen, kaputte Eingabe ergibt leere Liste', () {
    expect(ChromeHosts.decode(ChromeHosts.encode(['a.de', 'b.de'])), ['a.de', 'b.de']);
    expect(ChromeHosts.decode('{kaputt'), isEmpty);
    expect(ChromeHosts.decode(''), isEmpty);
  });
}
