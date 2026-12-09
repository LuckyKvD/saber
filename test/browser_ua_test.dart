import 'package:flutter_test/flutter_test.dart';
import 'package:saber/pages/browser/feder_browser.dart';

void main() {
  test('Kennung: eingebettete Marker „wv“ und „Version/4.0“ fallen weg, der Rest bleibt', () {
    const raw = 'Mozilla/5.0 (Linux; Android 16; SM-X930 Build/BP2A; wv) AppleWebKit/537.36 (KHTML, like Gecko) Version/4.0 Chrome/131.0.6778.39 Safari/537.36';
    final c = federCleanUa(raw);
    expect(c, isNot(contains('wv')));
    expect(c, isNot(contains('Version/')));
    expect(c, contains('Chrome/131.0.6778.39'));
    expect(c, contains('SM-X930 Build/BP2A)'));
  });
}
