import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/import/saber_legacy_crypto.dart';

Uint8List _hex(String s) => Uint8List.fromList([
  for (var i = 0; i < s.length; i += 2) int.parse(s.substring(i, i + 2), radix: 16),
]);

String _toHex(List<int> b) => b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();

Uint8List _random(int n) {
  final r = Random.secure();
  return Uint8List.fromList(List<int>.generate(n, (_) => r.nextInt(256)));
}

/// Baut eine config.sbc exakt wie das alte Saber-Verfahren.
Map<String, dynamic> _fakeSaberConfig(String password, Uint8List iv) {
  final key = SaberLegacyCrypto.keyFor(password);
  final fileKey = base64.encode(_random(32));
  return {
    'key': base64.encode(SaberLegacyCrypto.encryptPadded(key, iv, utf8.encode(fileKey))),
    'iv': base64.encode(iv),
  };
}

void main() {
  final iv = _random(16);

  test('Prüfwerte: AES-SIC/CTR mit PKCS7 wie das frühere encrypt-Paket', () {
    // Unabhängig mit einer anderen AES-Bibliothek (Python cryptography, AES-CTR,
    // 128-Bit-Zähler, PKCS7) berechnet. Bricht, falls Modus oder Auffüllung abweichen.
    final key = Uint8List.fromList(List<int>.generate(32, (i) => i));
    final ivK = Uint8List.fromList(List<int>.generate(16, (i) => 100 + i));
    expect(
      _toHex(SaberLegacyCrypto.encryptPadded(key, ivK, utf8.encode('/Schule/Mathe.sbn2'))),
      'bc8b7248c34cde6233eccbc38391e3bedbdb850b0edd1bd67c789a549482ef9c',
    );
    final plain = List<int>.generate(40, (i) => i);
    final c = _hex(
      '93d91323b225bd4a7684b5a0eab29ed3a5f8991614c603cf6a6f8e418691ff8de0e0b872f28c8b7faa56b087628e8d07',
    );
    expect(SaberLegacyCrypto.unpad(SaberLegacyCrypto.ctr(key, ivK, c)), plain);
  });

  test('richtiges Saber-Passwort wird akzeptiert, falsches abgelehnt', () {
    final config = _fakeSaberConfig('mein altes Passwort', iv);
    expect(() => SaberLegacyCrypto.fromConfig(config, 'mein altes Passwort'), returnsNormally);
    expect(
      () => SaberLegacyCrypto.fromConfig(config, 'falsch'),
      throwsA(isA<SaberLegacyWrongPassword>()),
    );
  });

  test('Pfad (Hex) wird wie in Saber entschlüsselt', () {
    final config = _fakeSaberConfig('pw', iv);
    final crypto = SaberLegacyCrypto.fromConfig(config, 'pw');
    final hex = _toHex(
      SaberLegacyCrypto.encryptPadded(SaberLegacyCrypto.keyFor('pw'), iv, utf8.encode('/Schule/Mathe.sbn2')),
    );
    expect(crypto.decryptPath(hex), '/Schule/Mathe.sbn2');
    expect(crypto.decryptPath('zzzz'), isNull);
  });

  test('Binärdatei und alte JSON-Datei werden entschlüsselt', () async {
    final config = _fakeSaberConfig('pw', iv);
    final crypto = SaberLegacyCrypto.fromConfig(config, 'pw');
    final key = SaberLegacyCrypto.keyFor('pw');
    final bytes = List<int>.generate(1000, (i) => i % 256);
    final encBytes = SaberLegacyCrypto.encryptPadded(key, iv, bytes);
    expect(await crypto.decryptFile(encBytes, isOldJson: false), bytes);

    const jsonText = '{"a": "äöü"}';
    final encJson = utf8.encode(base64.encode(SaberLegacyCrypto.encryptPadded(key, iv, utf8.encode(jsonText))));
    final dec = await crypto.decryptFile(Uint8List.fromList(encJson), isOldJson: true);
    expect(utf8.decode(dec), jsonText);

    // Rohentschlüsselung lässt die Auffüllung stehen.
    final raw = await crypto.decryptRaw(encBytes);
    expect(raw.sublist(0, 1000), bytes);
    expect(raw.length, 1008);
  });
}
