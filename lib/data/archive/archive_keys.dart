import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:saber/data/crypto/feder_crypto.dart';

/// Regeln und Schlüsselhüllen des Archivs. Der Archiv-Schlüssel ist eine
/// Zufallszahl (256 Bit). Er hängt weder am Feder-Schlüssel noch am Passwort.
///
/// Er liegt nie im Klartext auf dem Gerät, sondern in zwei Hüllen:
/// * PIN-Hülle (Argon2id), die zusätzlich vom Android-Schlüsselspeicher
///   verschlossen wird (nur nach Fingerabdruck zu öffnen).
/// * Wiederherstellungs-Hülle (Wiederherstellungsschlüssel).
abstract class ArchiveKeys {
  static const pinLength = 6;

  static final _aead = Xchacha20.poly1305Aead();

  static Uint8List randomBytes(int n, [Random? random]) {
    final r = random ?? Random.secure();
    return Uint8List.fromList([for (var i = 0; i < n; i++) r.nextInt(256)]);
  }

  /// `null`, wenn die PIN brauchbar ist, sonst der Grund für die Ablehnung.
  static String? pinProblem(String pin) {
    if (!RegExp(r'^\d{6}$').hasMatch(pin)) return 'Die PIN braucht genau $pinLength Ziffern.';
    final d = [for (final c in pin.codeUnits) c - 48];
    if (d.toSet().length == 1) return 'Sechs gleiche Ziffern errät jeder.';
    bool step(int s) => [for (var i = 1; i < 6; i++) (d[i] - d[i - 1] + 10) % 10].every((x) => x == s);
    if (step(1) || step(9)) return 'Auf- oder absteigende Reihen errät jeder.';
    if (pin.substring(0, 3) == pin.substring(3) || pin.substring(0, 2) * 3 == pin) return 'Wiederholte Muster errät jeder.';
    if (looksLikeDate(pin)) return 'Die PIN sieht wie ein Datum aus. Nimm etwas, das man nicht über dich nachschlagen kann.';
    return null;
  }

  /// TTMMJJ, MMTTJJ oder JJMMTT.
  static bool looksLikeDate(String pin) {
    final a = int.parse(pin.substring(0, 2)), b = int.parse(pin.substring(2, 4)), c = int.parse(pin.substring(4));
    bool day(int x) => x >= 1 && x <= 31;
    bool month(int x) => x >= 1 && x <= 12;
    return (day(a) && month(b)) || (month(a) && day(b)) || (month(b) && day(c));
  }

  static Future<Uint8List> _pinKek(String pin, Uint8List salt, KdfParams kdf) =>
      FederCrypto.argon2(pin, salt, kdf);

  static Future<Uint8List> _recoveryKek(Uint8List recovery) async {
    final k = await Hkdf(hmac: Hmac.sha256(), outputLength: 32).deriveKey(
      secretKey: SecretKey(recovery),
      nonce: const <int>[],
      info: utf8.encode('feder-archive-recovery-v1'),
    );
    return Uint8List.fromList(await k.extractBytes());
  }

  /// Schlüssel der verschlüsselten Katalog-Datenbank.
  static Future<Uint8List> catalogKey(Uint8List archiveKey) async {
    final k = await Hkdf(hmac: Hmac.sha256(), outputLength: 32).deriveKey(
      secretKey: SecretKey(archiveKey),
      nonce: const <int>[],
      info: utf8.encode('feder-archive-catalog-v1'),
    );
    return Uint8List.fromList(await k.extractBytes());
  }

  static Future<Uint8List> _wrap(Uint8List kek, Uint8List key, String aad) async {
    final box = await _aead.encrypt(key, secretKey: SecretKey(kek), aad: utf8.encode(aad));
    return Uint8List.fromList([...box.nonce, ...box.cipherText, ...box.mac.bytes]);
  }

  static Future<Uint8List?> _unwrap(Uint8List kek, Uint8List wrapped, String aad) async {
    if (wrapped.length < 24 + 32 + 16) return null;
    try {
      final clear = await _aead.decrypt(
        SecretBox(
          wrapped.sublist(24, wrapped.length - 16),
          nonce: wrapped.sublist(0, 24),
          mac: Mac(wrapped.sublist(wrapped.length - 16)),
        ),
        secretKey: SecretKey(kek),
        aad: utf8.encode(aad),
      );
      return Uint8List.fromList(clear);
    } on SecretBoxAuthenticationError {
      return null;
    }
  }

  static const _aadPin = 'feder-archive-pin-v1';
  static const _aadRecovery = 'feder-archive-rec-v1';

  static Future<Uint8List> wrapWithPin(Uint8List archiveKey, String pin, Uint8List salt, KdfParams kdf) async =>
      _wrap(await _pinKek(pin, salt, kdf), archiveKey, _aadPin);

  /// `null` bei falscher PIN.
  static Future<Uint8List?> unwrapWithPin(Uint8List wrapped, String pin, Uint8List salt, KdfParams kdf) async =>
      _unwrap(await _pinKek(pin, salt, kdf), wrapped, _aadPin);

  static Future<Uint8List> wrapWithRecovery(Uint8List archiveKey, Uint8List recovery) async =>
      _wrap(await _recoveryKek(recovery), archiveKey, _aadRecovery);

  /// `null`, wenn der Wiederherstellungsschlüssel nicht passt.
  static Future<Uint8List?> unwrapWithRecovery(Uint8List wrapped, String recoveryKey) async {
    final Uint8List bytes;
    try {
      bytes = FederCrypto.decodeRecoveryKey(recoveryKey);
    } on Object {
      return null;
    }
    return _unwrap(await _recoveryKek(bytes), wrapped, _aadRecovery);
  }
}

/// Zähler für falsche PIN-Eingaben. Ab dem 5. Fehlversuch wächst die Wartezeit,
/// nach dem 10. geht es nur noch mit dem Wiederherstellungsschlüssel.
/// Dokumente werden deswegen nie gelöscht.
class PinThrottle {
  const PinThrottle({this.failures = 0, this.lockedUntil = 0});
  final int failures;

  /// Zeitpunkt in Millisekunden, bis zu dem keine Eingabe möglich ist.
  final int lockedUntil;

  static const maxFailures = 10;
  static const _waits = [30, 60, 300, 900, 1800];

  bool get exhausted => failures >= maxFailures;

  int waitSeconds(int now) => lockedUntil <= now ? 0 : ((lockedUntil - now) / 1000).ceil();

  PinThrottle failed(int now) {
    final f = failures + 1;
    final wait = f < 5 ? 0 : _waits[min(f - 5, _waits.length - 1)];
    return PinThrottle(failures: f, lockedUntil: wait == 0 ? 0 : now + wait * 1000);
  }
}
