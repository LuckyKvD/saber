import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/crypto/fast_xchacha.dart';

void main() {
  test('Teilschlüssel und kurze Nonce ergeben genau XChaCha20-Poly1305', () async {
    for (var seed = 1; seed < 6; seed++) {
      final key = Uint8List.fromList(List.generate(32, (i) => (i + 1) * seed * 31 & 255));
      final nonce = Uint8List.fromList(List.generate(24, (i) => (i + 3) * seed * 17 & 255));
      final plain = Uint8List.fromList(List.generate(seed * 77, (i) => i & 255));
      final aad = [seed, 2, 3];
      final long = await Xchacha20.poly1305Aead().encrypt(plain, secretKey: SecretKey(key), nonce: nonce, aad: aad);
      final short = await Chacha20.poly1305Aead().encrypt(
        plain,
        secretKey: SecretKey(FastXChaCha.subKey(key, nonce.sublist(0, 16))),
        nonce: FastXChaCha.shortNonce(nonce),
        aad: aad,
      );
      expect(short.cipherText, long.cipherText);
      expect(short.mac.bytes, long.mac.bytes);
    }
  });

  test('Ohne Android wird in Dart gerechnet', () async {
    expect(await FastXChaCha.seal(List.filled(32, 0), List.filled(24, 0), const [], Uint8List(4)), isNull);
  });
}
