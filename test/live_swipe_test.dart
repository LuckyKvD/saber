import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/kino/live_tv.dart';

void main() {
  const l = [LiveChannel('A', 'https://a.example/x.m3u8'), LiveChannel('B', 'https://b.example/x.m3u8'), LiveChannel('C', 'https://c.example/x.m3u8')];

  test('Nächster Sender im Kreis', () {
    expect(LiveTv.neighbor('A', 1, l)?.name, 'B');
    expect(LiveTv.neighbor('C', 1, l)?.name, 'A');
  });

  test('Vorheriger Sender im Kreis', () {
    expect(LiveTv.neighbor('B', -1, l)?.name, 'A');
    expect(LiveTv.neighbor('A', -1, l)?.name, 'C');
  });

  test('Unbekannter Sender oder nur einer: kein Wechsel', () {
    expect(LiveTv.neighbor('X', 1, l), isNull);
    expect(LiveTv.neighbor('A', 1, [l.first]), isNull);
  });
}
