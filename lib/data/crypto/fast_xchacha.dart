import 'dart:io';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:flutter/services.dart';

/// XChaCha20-Poly1305 über die Verschlüsselung von Android: derselbe Aufbau und
/// byte-gleiche Ergebnisse wie in Dart, nur um ein Vielfaches schneller.
///
/// XChaCha20 ist ChaCha20-Poly1305 mit einem Teilschlüssel (HChaCha20 aus den
/// ersten 16 Byte der Nonce) und den restlichen 8 Byte als Nonce.
///
/// Vor der ersten Benutzung wird gegen die Dart-Fassung verglichen. Passt etwas
/// nicht (oder gibt es den Weg nicht), liefern alle Funktionen null und der
/// Aufrufer rechnet wie bisher in Dart.
abstract class FastXChaCha {
  static const _channel = MethodChannel('de.luckykvd.feder/fastcrypto');

  /// Teilschlüssel nach HChaCha20 (RFC-Entwurf draft-irtf-cfrg-xchacha).
  static Uint8List subKey(List<int> key, List<int> nonce16) {
    final k = ByteData.sublistView(Uint8List.fromList(key));
    final n = ByteData.sublistView(Uint8List.fromList(nonce16));
    final s = Uint32List(16)
      ..[0] = 0x61707865
      ..[1] = 0x3320646e
      ..[2] = 0x79622d32
      ..[3] = 0x6b206574;
    for (var i = 0; i < 8; i++) {
      s[4 + i] = k.getUint32(i * 4, Endian.little);
    }
    for (var i = 0; i < 4; i++) {
      s[12 + i] = n.getUint32(i * 4, Endian.little);
    }
    int rot(int v, int by) => ((v << by) | (v >> (32 - by))) & 0xffffffff;
    void quarter(int a, int b, int c, int d) {
      s[a] += s[b];
      s[d] = rot(s[d] ^ s[a], 16);
      s[c] += s[d];
      s[b] = rot(s[b] ^ s[c], 12);
      s[a] += s[b];
      s[d] = rot(s[d] ^ s[a], 8);
      s[c] += s[d];
      s[b] = rot(s[b] ^ s[c], 7);
    }

    for (var round = 0; round < 10; round++) {
      quarter(0, 4, 8, 12);
      quarter(1, 5, 9, 13);
      quarter(2, 6, 10, 14);
      quarter(3, 7, 11, 15);
      quarter(0, 5, 10, 15);
      quarter(1, 6, 11, 12);
      quarter(2, 7, 8, 13);
      quarter(3, 4, 9, 14);
    }
    final out = ByteData(32);
    for (var i = 0; i < 4; i++) {
      out.setUint32(i * 4, s[i], Endian.little);
      out.setUint32(16 + i * 4, s[12 + i], Endian.little);
    }
    return out.buffer.asUint8List();
  }

  /// Die 12-Byte-Nonce für ChaCha20-Poly1305: vier Nullbytes und die letzten 8 Byte.
  static Uint8List shortNonce(List<int> nonce24) => Uint8List(12)..setRange(4, 12, nonce24, 16);

  static Future<bool>? _usable;

  static Future<bool> get usable => Platform.isAndroid ? (_usable ??= _selfTest()) : Future.value(false);

  static Future<bool> _selfTest() async {
    try {
      final key = Uint8List.fromList(List.generate(32, (i) => i * 7 & 255));
      final nonce = Uint8List.fromList(List.generate(24, (i) => i * 11 & 255));
      final aad = Uint8List.fromList(const [1, 2, 3, 4]);
      final plain = Uint8List.fromList(List.generate(200, (i) => i * 13 & 255));
      final dart = await Xchacha20.poly1305Aead().encrypt(plain, secretKey: SecretKey(key), nonce: nonce, aad: aad);
      final mine = await _run(true, key, nonce, aad, plain);
      if (mine == null || !_same(mine, [...dart.cipherText, ...dart.mac.bytes])) return false;
      final back = await _run(false, key, nonce, aad, mine);
      return back != null && _same(back, plain);
    } on Object {
      return false;
    }
  }

  static bool _same(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  static Future<Uint8List?> _run(bool encrypt, List<int> key, List<int> nonce24, Uint8List aad, Uint8List data) =>
      _channel.invokeMethod<Uint8List>(encrypt ? 'seal' : 'open', {
        'key': subKey(key, Uint8List.fromList(nonce24.sublist(0, 16))),
        'nonce': shortNonce(nonce24),
        'aad': aad,
        'data': data,
      });

  /// Chiffretext mit angehängtem MAC, oder null (dann in Dart rechnen).
  static Future<Uint8List?> seal(List<int> key, List<int> nonce24, List<int> aad, Uint8List plain) => _try(true, key, nonce24, aad, plain);

  /// Klartext, oder null: nicht verfügbar **oder** Prüfung fehlgeschlagen. Der Aufrufer
  /// rechnet dann in Dart, wo auch die Fehlermeldung entsteht.
  static Future<Uint8List?> open(List<int> key, List<int> nonce24, List<int> aad, Uint8List sealed) => _try(false, key, nonce24, aad, sealed);

  static Future<Uint8List?> _try(bool encrypt, List<int> key, List<int> nonce24, List<int> aad, Uint8List data) async {
    if (!await usable) return null;
    try {
      return await _run(encrypt, key, nonce24, Uint8List.fromList(aad), data);
    } on Object {
      return null;
    }
  }
}
