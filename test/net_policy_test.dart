import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/net_policy.dart';

void main() {
  test('Netz-Sperre: WLAN immer erlaubt, Mobilfunk und Roaming nach Einstellung', () {
    String? d(String kind, {bool mobile = true, bool roaming = false}) => NetPolicy.decide(kind: kind, mobile: mobile, roaming: roaming);
    expect(d('wifi', mobile: false), isNull);
    expect(d('other', mobile: false), isNull);
    expect(d('none', mobile: false), isNull);
    expect(d('unknown', mobile: false), isNull);
    expect(d('cell'), isNull);
    expect(d('cell', mobile: false), isNotNull);
    expect(d('roaming'), isNotNull);
    expect(d('roaming', roaming: true), isNull);
    expect(d('roaming', mobile: false, roaming: true), isNotNull);
  });

  test('Netz-Sperre: eigenes Netz ist nie gesperrt', () {
    expect(NetPolicy.isLocalHost('localhost'), isTrue);
    expect(NetPolicy.isLocalHost('127.0.0.1'), isTrue);
    expect(NetPolicy.isLocalHost('192.168.1.20'), isTrue);
    expect(NetPolicy.isLocalHost('10.0.0.5'), isTrue);
    expect(NetPolicy.isLocalHost('172.16.4.4'), isTrue);
    expect(NetPolicy.isLocalHost('172.32.4.4'), isFalse);
    expect(NetPolicy.isLocalHost('8.8.8.8'), isFalse);
    expect(NetPolicy.isLocalHost('example.com'), isFalse);
  });

  test('Netz-Sperre: Hinweis höchstens einmal pro Minute, erlauben blendet ihn aus', () {
    var now = DateTime(2026, 12, 16, 10);
    NetPolicy.clock = () => now;
    NetPolicy.reset();
    NetPolicy.announce('Roaming ist für Feder gesperrt.');
    expect(NetPolicy.banner.value, isNotNull);
    NetPolicy.dismiss();
    NetPolicy.announce('Roaming ist für Feder gesperrt.');
    expect(NetPolicy.banner.value, isNull, reason: 'innerhalb einer Minute nicht noch einmal');
    now = now.add(const Duration(seconds: 61));
    NetPolicy.announce('Roaming ist für Feder gesperrt.');
    expect(NetPolicy.banner.value, isNotNull);
    NetPolicy.allowFor(const Duration(hours: 1));
    expect(NetPolicy.banner.value, isNull);
    expect(NetPolicy.tempAllowed, isTrue);
    now = now.add(const Duration(hours: 1, seconds: 1));
    expect(NetPolicy.tempAllowed, isFalse);
    NetPolicy.clock = DateTime.now;
    NetPolicy.reset();
  });
}
