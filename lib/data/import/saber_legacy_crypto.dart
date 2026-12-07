import 'dart:convert';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:pointycastle/export.dart';

/// NUR LESEN: Entschlüsselung des alten Saber-Verfahrens, ausschließlich für
/// den Import eigener Notizen als Kopie. Feder verschlüsselt nie mehr so.
///
/// Das alte Verfahren (aus dem Saber-Quelltext): Schlüssel = SHA-256(Passwort +
/// festes Salz), AES im SIC-/CTR-Modus mit PKCS7-Auffüllung (Standard des
/// früher genutzten `encrypt`-Pakets), ohne Authentifizierung, ein IV pro Konto
/// aus `config.sbc`. Umgesetzt direkt mit pointycastle, damit Feder kein
/// `encrypt`-Paket mehr braucht (dessen pointycastle-3-Bindung verträgt sich
/// nicht mit dem Mail-Paket).
class SaberLegacyCrypto {
  SaberLegacyCrypto._(this._keyBytes, this._iv);

  static const reproducibleSalt = r'8MnPs64@R&mF8XjWeLrD';

  final Uint8List _keyBytes;
  final Uint8List _iv;

  /// AES-CTR (entspricht SIC) ver- oder entschlüsseln, ohne Auffüllung.
  static Uint8List ctr(Uint8List key, Uint8List iv, Uint8List data) {
    final cipher = CTRStreamCipher(AESEngine())
      ..init(false, ParametersWithIV(KeyParameter(key), iv));
    return cipher.process(data);
  }

  /// PKCS7-Auffüllung entfernen; wirft bei ungültiger Auffüllung.
  static Uint8List unpad(Uint8List data) {
    if (data.isEmpty || data.length % 16 != 0) {
      throw const FormatException('Länge');
    }
    final n = data.last;
    if (n < 1 || n > 16) throw const FormatException('Auffüllung');
    for (var i = data.length - n; i < data.length; i++) {
      if (data[i] != n) throw const FormatException('Auffüllung');
    }
    return Uint8List.sublistView(data, 0, data.length - n);
  }

  /// Gegenstück zum Entschlüsseln (nur für Tests und Prüfwerte).
  static Uint8List encryptPadded(Uint8List key, Uint8List iv, List<int> plain) {
    final n = 16 - plain.length % 16;
    final padded = Uint8List(plain.length + n)
      ..setAll(0, plain)
      ..fillRange(plain.length, plain.length + n, n);
    return ctr(key, iv, padded);
  }

  static Uint8List _decrypt(Uint8List key, Uint8List iv, Uint8List data) =>
      unpad(ctr(key, iv, data));

  static Uint8List keyFor(String password) => Uint8List.fromList(
    sha256.convert(utf8.encode(password + reproducibleSalt)).bytes,
  );

  /// Erstellt den Entschlüsseler aus dem Inhalt der Saber-`config.sbc`.
  /// Wirft [SaberLegacyWrongPassword], wenn das Passwort nicht passt.
  static SaberLegacyCrypto fromConfig(
    Map<String, dynamic> config,
    String password,
  ) {
    final ivB64 = config['iv'] as String?;
    final encKey = config['key'] as String?;
    if (ivB64 == null || encKey == null) {
      throw const SaberLegacyWrongPassword('config.sbc unvollständig.');
    }
    final keyBytes = keyFor(password);
    final Uint8List iv;
    try {
      iv = base64.decode(ivB64);
    } catch (_) {
      throw const SaberLegacyWrongPassword('config.sbc unvollständig.');
    }

    // Prüfung: Der gespeicherte Dateischlüssel muss sich zu 32 gültigen Bytes
    // entschlüsseln lassen (es gibt keine echte Authentifizierung).
    try {
      final key = utf8.decode(_decrypt(keyBytes, iv, base64.decode(encKey)));
      if (base64.decode(key).length != 32) {
        throw const FormatException('Länge');
      }
    } catch (_) {
      throw const SaberLegacyWrongPassword('Falsches Saber-Passwort.');
    }
    return SaberLegacyCrypto._(keyBytes, iv);
  }

  static Uint8List _hexDecode(String hex) {
    if (hex.length.isOdd) throw const FormatException('Hex');
    final out = Uint8List(hex.length ~/ 2);
    for (var i = 0; i < out.length; i++) {
      out[i] = int.parse(hex.substring(i * 2, i * 2 + 2), radix: 16);
    }
    return out;
  }

  /// Hex-Dateiname (ohne `.sbe`) -> ursprünglicher Pfad, z. B. `/Ordner/a.sbn2`.
  String? decryptPath(String hexName) {
    try {
      var decrypted = utf8.decode(_decrypt(_keyBytes, _iv, _hexDecode(hexName)));
      // Saber-Altlast: Dateien, die mit `null/` statt `/` beginnen.
      if (decrypted.startsWith('null/')) {
        decrypted = decrypted.substring('null/'.length - 1);
      }
      if (!decrypted.startsWith('/')) return null;
      return decrypted;
    } catch (_) {
      return null;
    }
  }

  /// Dateiinhalt entschlüsseln. [isOldJson]: alte `.sbn`-Dateien sind Base64-Text.
  Future<Uint8List> decryptFile(
    Uint8List encrypted, {
    required bool isOldJson,
  }) {
    final keyBytes = _keyBytes;
    final iv = _iv;
    return Isolate.run(() {
      if (isOldJson) {
        final text = utf8.decode(encrypted).trim();
        return _decrypt(keyBytes, iv, base64.decode(text));
      }
      return _decrypt(keyBytes, iv, encrypted);
    });
  }

  /// Entschlüsselt OHNE Padding-Prüfung (nur für Diagnose/Rettung defekter
  /// Server-Dateien). Liefert die rohen Bytes.
  Future<Uint8List> decryptRaw(Uint8List encrypted) {
    final keyBytes = _keyBytes;
    final iv = _iv;
    return Isolate.run(() => ctr(keyBytes, iv, encrypted));
  }
}

class SaberLegacyWrongPassword implements Exception {
  const SaberLegacyWrongPassword(this.message);
  final String message;
  @override
  String toString() => message;
}
