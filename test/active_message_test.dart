import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/launcher/message_alert.dart';

void main() {
  test('Meldung aus der Plattform-Karte; leere und kaputte werden verworfen', () {
    final m = ActiveMessage.tryParse({'package': 'com.whatsapp', 'title': ' Anna ', 'text': 'Hi', 'time': 1000, 'key': 'k1'});
    expect(m?.title, 'Anna');
    expect(m?.time, DateTime.fromMillisecondsSinceEpoch(1000));
    expect(ActiveMessage.tryParse({'package': 'x', 'title': '', 'text': ' '}), isNull);
    expect(ActiveMessage.tryParse({'title': 'a'}), isNull);
    expect(ActiveMessage.tryParse('kaputt'), isNull);
  });

  test('Neueste zuerst, doppelte Schlüssel nur einmal', () {
    ActiveMessage mk(String key, int t) => ActiveMessage(key: key, package: 'p', title: 't', text: 'x', time: DateTime.fromMillisecondsSinceEpoch(t));
    final l = ActiveMessage.sortedUnique([mk('a', 1), mk('b', 3), mk('a', 2), mk('c', 2)]);
    expect(l.map((e) => e.key).toList(), ['b', 'c', 'a']);
  });
}
