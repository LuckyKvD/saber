import 'dart:isolate';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:saber/data/crypto/fast_xchacha.dart';

/// Verschlüsselung der Ablage: XChaCha20-Poly1305 in Blöcken zu 1 MiB.
///
/// Dateiaufbau (alles Binär):
/// - Kopf, 44 Byte: "FAB1" | Version (1) | Art ('c' Inhalt, 'm' Meta) | 2 x 0 | Blockgröße (4, Big-Endian) |
///   Blob-ID (16) | Nonce-Präfix (16)
/// - danach je Block: Chiffretext (Blockgröße, nur der letzte ist kürzer oder gleich) + MAC (16)
///
/// Nonce eines Blocks: Präfix (16) + Blockzähler (8, Big-Endian). AAD eines Blocks: Kopf (44) + Zähler (8) +
/// Letzter-Block-Kennzeichen (1). Dadurch fallen Vertauschen, Auslassen, Abschneiden und Verwechseln mit
/// einem anderen Blob beim Entschlüsseln auf. Ein leerer Inhalt besteht aus einem leeren letzten Block.
abstract class AblageCrypto {
  const AblageCrypto._();

  static const blockSize = 1024 * 1024;
  static const headerLength = 44;
  static const macLength = 16;
  static const _magic = [0x46, 0x41, 0x42, 0x31]; // "FAB1"

  static const kindContent = 0x63; // 'c'
  static const kindMeta = 0x6d; // 'm'

  /// Abgeleiteter Schlüssel für die Ablage (aus dem Hauptschlüssel, getrennt von allen anderen).
  static const hkdfInfo = 'feder-ablage-v1';

  static Future<Uint8List> deriveKey(SecretKey master) async {
    final k = await Hkdf(hmac: Hmac.sha256(), outputLength: 32).deriveKey(
      secretKey: master,
      nonce: const <int>[],
      info: hkdfInfo.codeUnits,
    );
    return Uint8List.fromList(await k.extractBytes());
  }

  /// Baut den Kopf. [noncePrefix] nur in Tests vorgeben.
  static Uint8List header({
    required int kind,
    required Uint8List blobId,
    required Uint8List noncePrefix,
    int block = blockSize,
  }) {
    if (blobId.length != 16 || noncePrefix.length != 16) throw ArgumentError('ID und Präfix müssen 16 Byte lang sein.');
    final h = Uint8List(headerLength);
    h.setRange(0, 4, _magic);
    h[4] = 1;
    h[5] = kind;
    ByteData.sublistView(h).setUint32(8, block);
    h.setRange(12, 28, blobId);
    h.setRange(28, 44, noncePrefix);
    return h;
  }

  /// Prüft den Kopf; wirft [FormatException].
  static ({int kind, int block, Uint8List blobId, Uint8List noncePrefix}) parseHeader(Uint8List h) {
    if (h.length < headerLength) throw const FormatException('Ablage-Datei zu kurz.');
    for (var i = 0; i < 4; i++) {
      if (h[i] != _magic[i]) throw const FormatException('Keine Ablage-Datei.');
    }
    if (h[4] != 1) throw FormatException('Unbekannte Ablage-Version ${h[4]}.');
    final block = ByteData.sublistView(h).getUint32(8);
    if (block < 1024 || block > 16 * 1024 * 1024) throw const FormatException('Ungültige Blockgröße.');
    return (kind: h[5], block: block, blobId: Uint8List.fromList(h.sublist(12, 28)), noncePrefix: Uint8List.fromList(h.sublist(28, 44)));
  }

  /// Größe der verschlüsselten Datei zu [plainLength] Byte Klartext.
  static int sealedLength(int plainLength, {int block = blockSize}) {
    final n = plainLength == 0 ? 1 : (plainLength + block - 1) ~/ block;
    return headerLength + plainLength + n * macLength;
  }

  /// Anzahl der Blöcke einer verschlüsselten Datei der Länge [fileLength]; wirft bei unmöglicher Länge.
  static int blockCount(int fileLength, {int block = blockSize}) {
    final body = fileLength - headerLength;
    if (body < macLength) throw const FormatException('Ablage-Datei abgeschnitten.');
    final per = block + macLength;
    final n = (body + per - 1) ~/ per;
    final lastCipher = body - (n - 1) * per;
    if (lastCipher < macLength) throw const FormatException('Ablage-Datei abgeschnitten.');
    return n;
  }

  static Uint8List _nonce(Uint8List prefix, int counter) {
    final n = Uint8List(24);
    n.setRange(0, 16, prefix);
    ByteData.sublistView(n).setUint64(16, counter);
    return n;
  }

  static Uint8List _aad(Uint8List header, int counter, bool last) {
    final a = Uint8List(headerLength + 9);
    a.setRange(0, headerLength, header);
    ByteData.sublistView(a).setUint64(headerLength, counter);
    a[headerLength + 8] = last ? 1 : 0;
    return a;
  }

  /// Verschlüsselt einen Block (Klartext + MAC zurück). Läuft im selben Isolate.
  static Future<Uint8List> sealBlockWithKey(Uint8List key, Uint8List header, int index, bool last, Uint8List plain) async {
    final p = parseHeader(header);
    final box = await Xchacha20.poly1305Aead().encrypt(
      plain,
      secretKey: SecretKey(key),
      nonce: _nonce(p.noncePrefix, index),
      aad: _aad(header, index, last),
    );
    return Uint8List.fromList([...box.cipherText, ...box.mac.bytes]);
  }

  /// Entschlüsselt einen Block; wirft [FormatException] bei Manipulation oder falschem Schlüssel.
  static Future<Uint8List> openBlockWithKey(Uint8List key, Uint8List header, int index, bool last, Uint8List sealed) async {
    if (sealed.length < macLength) throw const FormatException('Block zu kurz.');
    final p = parseHeader(header);
    final cut = sealed.length - macLength;
    try {
      final clear = await Xchacha20.poly1305Aead().decrypt(
        SecretBox(Uint8List.sublistView(sealed, 0, cut), nonce: _nonce(p.noncePrefix, index), mac: Mac(Uint8List.sublistView(sealed, cut))),
        secretKey: SecretKey(key),
        aad: _aad(header, index, last),
      );
      return Uint8List.fromList(clear);
    } on SecretBoxAuthenticationError {
      throw const FormatException('Ablage-Datei verändert, beschädigt oder falscher Schlüssel.');
    }
  }

  /// Wie [sealBlockWithKey], aber in einem eigenen Isolate (große Blöcke ruckeln sonst die Oberfläche).
  static Future<Uint8List> sealBlock(Uint8List key, Uint8List header, int index, bool last, Uint8List plain) async {
    final p = parseHeader(header);
    return await FastXChaCha.seal(key, _nonce(p.noncePrefix, index), _aad(header, index, last), plain) ??
        await Isolate.run(() => sealBlockWithKey(key, header, index, last, plain));
  }

  static Future<Uint8List> openBlock(Uint8List key, Uint8List header, int index, bool last, Uint8List sealed) async {
    final p = parseHeader(header);
    return await FastXChaCha.open(key, _nonce(p.noncePrefix, index), _aad(header, index, last), sealed) ??
        await Isolate.run(() => openBlockWithKey(key, header, index, last, sealed));
  }

  // ---- Ganze kleine Blobs im Speicher (Meta) -----------------------------------------------------

  static Future<Uint8List> sealAll(
    Uint8List key, {
    required int kind,
    required Uint8List blobId,
    required Uint8List noncePrefix,
    required Uint8List plain,
    int block = blockSize,
  }) async {
    final h = header(kind: kind, blobId: blobId, noncePrefix: noncePrefix, block: block);
    final out = BytesBuilder(copy: false)..add(h);
    final n = plain.isEmpty ? 1 : (plain.length + block - 1) ~/ block;
    for (var i = 0; i < n; i++) {
      final from = i * block;
      final to = (from + block) > plain.length ? plain.length : from + block;
      out.add(await sealBlockWithKey(key, h, i, i == n - 1, Uint8List.sublistView(plain, from, to)));
    }
    return out.toBytes();
  }

  static Future<Uint8List> openAll(Uint8List key, Uint8List blob, {int? expectKind, Uint8List? expectId}) async {
    if (blob.length < headerLength) throw const FormatException('Ablage-Datei zu kurz.');
    final h = Uint8List.sublistView(blob, 0, headerLength);
    final p = parseHeader(h);
    if (expectKind != null && p.kind != expectKind) throw const FormatException('Falsche Art von Ablage-Datei.');
    if (expectId != null && !_same(p.blobId, expectId)) throw const FormatException('Ablage-Datei gehört zu einer anderen ID.');
    final per = p.block + macLength;
    final n = blockCount(blob.length, block: p.block);
    final out = BytesBuilder(copy: false);
    for (var i = 0; i < n; i++) {
      final from = headerLength + i * per;
      final to = i == n - 1 ? blob.length : from + per;
      out.add(await openBlockWithKey(key, h, i, i == n - 1, Uint8List.sublistView(blob, from, to)));
    }
    return out.toBytes();
  }

  static bool _same(Uint8List a, Uint8List b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}
