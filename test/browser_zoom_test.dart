import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/browser/browser_zoom.dart';

void main() {
  test('Zoom: Host-Schlüssel ohne www, Grenzen, Standard 120 % löscht den Eintrag', () {
    expect(BrowserZoom.hostKey('https://www.Beispiel.de/a?b=1'), 'beispiel.de');
    expect(BrowserZoom.hostKey('about:blank'), '');
    expect(BrowserZoom.clamp(10), 50);
    expect(BrowserZoom.clamp(999), 250);
    var m = BrowserZoom.set({}, 'a.de', 130);
    expect(BrowserZoom.of(m, 'https://a.de/x'), 130);
    expect(BrowserZoom.of(m, 'https://b.de'), 120);
    m = BrowserZoom.set(m, 'a.de', 120);
    expect(m, isEmpty);
    expect(BrowserZoom.set({'a.de': 120}, '', 150), {'a.de': 120});
  });

  test('Zoom: Speichern und Lesen; kaputte Daten sind leer; JS-Zeile', () {
    final m = {'a.de': 150, 'b.de': 80};
    expect(BrowserZoom.decode(BrowserZoom.encode(m)), m);
    expect(BrowserZoom.decode('{kaputt'), isEmpty);
    expect(BrowserZoom.decode('[1]'), isEmpty);
    expect(BrowserZoom.decode('{"a.de":100,"b.de":"x"}'), {'a.de': 100});
    expect(BrowserZoom.of({'a.de': 100}, 'https://a.de'), 100);
    expect(BrowserZoom.js(150), contains('zoom=1.50'));
  });
}
