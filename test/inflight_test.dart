import 'package:flutter_test/flutter_test.dart';

void main() {
  test('whenComplete mit Block entfernt den Eintrag und hängt nicht', () async {
    final inflight = <String, Future<int>>{};
    Future<int> start() => inflight['k'] ??= Future<int>.delayed(const Duration(milliseconds: 5), () => 7).whenComplete(() {
      inflight.remove('k');
    });
    expect(await start().timeout(const Duration(seconds: 2)), 7);
    expect(inflight, isEmpty);
  });
}
