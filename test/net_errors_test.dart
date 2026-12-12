import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:saber/data/net_errors.dart';

void main() {
  test('Netzfehler werden erkannt, echte Fehler nicht', () {
    expect(NetErrors.isOffline(TimeoutException('x')), isTrue);
    expect(NetErrors.isOffline(const SocketException('Failed host lookup')), isTrue);
    expect(NetErrors.isOffline(http.ClientException('weg')), isTrue);
    expect(NetErrors.isOffline(Exception('DynamiteException: SocketException: Connection refused')), isTrue);
    expect(NetErrors.isOffline(StateError('Feder ist nicht entsperrt')), isFalse);
    expect(NetErrors.isOffline(const FormatException('kaputtes JSON')), isFalse);
    expect(NetErrors.isOffline(Exception('401 Unauthorized')), isFalse);
  });

  test('Hinweistext: mit und ohne Stand, ohne Fehlerdetails', () {
    expect(NetErrors.note(DateTime(2026, 12, 13, 9, 5)), contains('09:05'));
    expect(NetErrors.note(null, what: 'dem Mailserver'), contains('dem Mailserver'));
    expect(NetErrors.note(null), isNot(contains('Exception')));
  });
}
