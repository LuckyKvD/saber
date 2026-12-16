import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/data_saver.dart';
import 'package:saber/data/flavor_config.dart';
import 'package:saber/data/nextcloud/nc_http_overrides.dart';

void main() {
  setUpAll(FlavorConfig.setupFromEnvironment);

  test('Datensparmodus: nur bei eingeschaltetem Modus und Mobilfunk oder Roaming', () {
    expect(DataSaver.decide(on: true, kind: 'cell'), isTrue);
    expect(DataSaver.decide(on: true, kind: 'roaming'), isTrue);
    expect(DataSaver.decide(on: true, kind: 'wifi'), isFalse);
    expect(DataSaver.decide(on: true, kind: 'other'), isFalse);
    expect(DataSaver.decide(on: true, kind: 'none'), isFalse);
    expect(DataSaver.decide(on: true, kind: 'unknown'), isFalse);
    expect(DataSaver.decide(on: false, kind: 'cell'), isFalse);
  });

  test('Datensparmodus: Aussetzen für eine Stunde läuft ab', () {
    var now = DateTime(2026, 12, 16, 12);
    DataSaver.clock = () => now;
    DataSaver.reset();
    expect(DataSaver.tempAllowed, isFalse);
    DataSaver.allowFor(const Duration(hours: 1));
    expect(DataSaver.tempAllowed, isTrue);
    now = now.add(const Duration(minutes: 59));
    expect(DataSaver.tempAllowed, isTrue);
    now = now.add(const Duration(minutes: 2));
    expect(DataSaver.tempAllowed, isFalse);
    DataSaver.clock = DateTime.now;
    DataSaver.reset();
  });

  test('Datensparmodus: ohne Mobilfunk kein Hinweistext', () {
    // In Tests ist die Verbindungsart „unknown“, also wird nichts zurückgehalten.
    expect(DataSaver.blockMessage('Der Film'), isNull);
  });

  test('Netz: jeder Client bekommt eine Zeitgrenze für den Verbindungsaufbau', () {
    final c = NcHttpOverrides().createHttpClient(null);
    expect(c.connectionTimeout, NcHttpOverrides.connectionTimeout);
    c.close();
  });

  test('Netz: Verbindung zu einem Server, der nie antwortet, bleibt nicht ewig offen', () async {
    // Ein Server, der annimmt, aber nie antwortet: die Anfrage muss an der Zeitgrenze des Aufrufers enden.
    final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((_) {});
    final c = HttpClient();
    final sw = Stopwatch()..start();
    await expectLater(
      c.getUrl(Uri.parse('http://127.0.0.1:${server.port}/')).then((r) => r.close()).timeout(const Duration(milliseconds: 300)),
      throwsA(isA<Exception>()),
    );
    expect(sw.elapsed, lessThan(const Duration(seconds: 3)));
    c.close(force: true);
    await server.close();
  });
}
