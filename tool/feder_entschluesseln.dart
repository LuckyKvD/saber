// Entschlüsselt eine Feder-Gesamtsicherung (Format 1) ohne die App.
//
// Aufruf im Projektordner:
//   flutter pub run tool/feder_entschluesseln.dart <sicherung.zip> <zielordner> [--schluessel XXXXX-XXXXX-…] [--passwort …] [--ueberschreiben]
//
// Ohne --schluessel/--passwort wird das Passwort abgefragt. Das Werkzeug benutzt nur Dart-Pakete
// (cryptography, archive, crypto), keine Flutter-Teile. Das Format steht in docs/gesamtsicherung-format.md.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive_io.dart';
import 'package:crypto/crypto.dart' as hash;
import 'package:cryptography/cryptography.dart';

final _aead = Xchacha20.poly1305Aead();
const _magic = [0x46, 0x44, 0x52, 0x31]; // "FDR1"

class EntschluesselnFehler implements Exception {
  const EntschluesselnFehler(this.meldung);
  final String meldung;
  @override
  String toString() => meldung;
}

Future<SecretKey> _hkdf(SecretKey key, String info) =>
    Hkdf(hmac: Hmac.sha256(), outputLength: 32).deriveKey(secretKey: key, nonce: const <int>[], info: utf8.encode(info));

Uint8List _base32(String input) {
  const alphabet = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ234567';
  final out = <int>[];
  var buffer = 0, bits = 0;
  for (final ch in input.replaceAll(RegExp(r'[\s-]'), '').toUpperCase().split('')) {
    final v = alphabet.indexOf(ch);
    if (v < 0) throw const EntschluesselnFehler('Ungültiges Zeichen im Wiederherstellungsschlüssel.');
    buffer = (buffer << 5) | v;
    bits += 5;
    if (bits >= 8) {
      out.add((buffer >> (bits - 8)) & 255);
      bits -= 8;
      buffer &= (1 << bits) - 1;
    }
  }
  if (out.length != 32) throw const EntschluesselnFehler('Wiederherstellungsschlüssel hat die falsche Länge.');
  return Uint8List.fromList(out);
}

Future<SecretKey> _unwrap(SecretKey kek, Map<String, dynamic> wrapped, String aad) async {
  try {
    final box = SecretBox.fromConcatenation(base64.decode(wrapped['data'] as String), nonceLength: 24, macLength: 16);
    return SecretKey(await _aead.decrypt(box, secretKey: kek, aad: utf8.encode(aad)));
  } on SecretBoxAuthenticationError {
    throw const EntschluesselnFehler('Falsches Passwort bzw. falscher Wiederherstellungsschlüssel.');
  }
}

/// Hauptschlüssel aus der Tresor-Kopie, mit Passwort oder Wiederherstellungsschlüssel.
Future<SecretKey> hauptschluessel(Map<String, dynamic> vault, {String? passwort, String? schluessel}) async {
  if (schluessel != null && schluessel.trim().isNotEmpty) {
    final kek = await _hkdf(SecretKey(_base32(schluessel)), 'feder-recovery-v1');
    return _unwrap(kek, vault['rec'] as Map<String, dynamic>, 'feder-vault-v1-recovery');
  }
  final kdf = vault['kdf'] as Map<String, dynamic>;
  final kek = await Argon2id(
    parallelism: kdf['p'] as int,
    memory: kdf['m'] as int,
    iterations: kdf['t'] as int,
    hashLength: 32,
  ).deriveKey(secretKey: SecretKey(utf8.encode(passwort ?? '')), nonce: base64.decode(kdf['salt'] as String));
  return _unwrap(kek, vault['pw'] as Map<String, dynamic>, 'feder-vault-v1-password');
}

Future<Uint8List> _decryptFile(SecretKey master, List<int> data, String path) async {
  if (data.length < 4 + 24 + 16 || !List.generate(4, (i) => data[i] == _magic[i]).every((b) => b)) {
    throw EntschluesselnFehler('Kein Feder-Format: $path');
  }
  try {
    final box = SecretBox.fromConcatenation(data.sublist(4), nonceLength: 24, macLength: 16);
    return Uint8List.fromList(
      await _aead.decrypt(box, secretKey: await _hkdf(master, 'feder-file-v1'), aad: [..._magic, ...utf8.encode(path)]),
    );
  } on SecretBoxAuthenticationError {
    throw EntschluesselnFehler('Manipuliert oder falscher Schlüssel: $path');
  }
}

bool _sicherPfad(String p) {
  if (!p.startsWith('/') || p.contains('\\')) return false;
  return p.substring(1).split('/').every((t) => t.isNotEmpty && t != '.' && t != '..');
}

/// Entschlüsselt alle Dateien nach [ziel]. Gibt die Zahl der geschriebenen Dateien zurück.
Future<int> entschluesseleSicherung(File zip, Directory ziel, {String? passwort, String? schluessel, bool ueberschreiben = false}) async {
  final input = InputFileStream(zip.path);
  try {
    final archive = ZipDecoder().decodeStream(input);
    final kopf = archive.findFile('kopf.json');
    if (kopf == null) throw const EntschluesselnFehler('Keine Feder-Gesamtsicherung (kopf.json fehlt).');
    final head = jsonDecode(utf8.decode(kopf.content as List<int>)) as Map<String, dynamic>;
    if (head['format'] != 'feder-gesamtsicherung' || (head['version'] as int) > 1) {
      throw const EntschluesselnFehler('Unbekanntes Format oder neuere Version.');
    }
    final master = await hauptschluessel(head['vault'] as Map<String, dynamic>, passwort: passwort, schluessel: schluessel);
    final m = archive.findFile('manifest.fde');
    if (m == null) throw const EntschluesselnFehler('Manifest fehlt.');
    final manifest = jsonDecode(utf8.decode(await _decryptFile(master, m.content as List<int>, '/_manifest'))) as Map<String, dynamic>;
    var n = 0;
    for (final f in manifest['files'] as List<dynamic>) {
      final d = f as Map<String, dynamic>;
      final path = d['p'] as String;
      if (!_sicherPfad(path)) throw EntschluesselnFehler('Unsicherer Pfad im Manifest: $path');
      final e = archive.findFile(d['e'] as String);
      if (e == null) throw EntschluesselnFehler('Eintrag fehlt: $path');
      final plain = await _decryptFile(master, e.content as List<int>, path);
      if (plain.length != d['s'] || hash.sha256.convert(plain).toString() != d['h']) {
        throw EntschluesselnFehler('Prüfsumme stimmt nicht: $path');
      }
      final out = File('${ziel.path}$path');
      if (out.existsSync() && !ueberschreiben) throw EntschluesselnFehler('Existiert schon (mit --ueberschreiben erlauben): ${out.path}');
      out.parent.createSync(recursive: true);
      out.writeAsBytesSync(plain);
      out.setLastModifiedSync(DateTime.fromMillisecondsSinceEpoch(d['m'] as int));
      n++;
    }
    return n;
  } finally {
    await input.close();
  }
}

Future<void> main(List<String> args) async {
  String? passwort, schluessel;
  var ueberschreiben = false;
  final pos = <String>[];
  for (var i = 0; i < args.length; i++) {
    switch (args[i]) {
      case '--passwort':
        passwort = args[++i];
      case '--schluessel':
        schluessel = args[++i];
      case '--ueberschreiben':
        ueberschreiben = true;
      default:
        pos.add(args[i]);
    }
  }
  if (pos.length != 2) {
    stderr.writeln('Aufruf: feder_entschluesseln.dart <sicherung.zip> <zielordner> [--schluessel …|--passwort …] [--ueberschreiben]');
    exit(2);
  }
  if (passwort == null && schluessel == null) {
    stdout.write('Passwort: ');
    stdin.echoMode = false;
    passwort = stdin.readLineSync() ?? '';
    stdin.echoMode = true;
    stdout.writeln();
  }
  try {
    final n = await entschluesseleSicherung(File(pos[0]), Directory(pos[1])..createSync(recursive: true), passwort: passwort, schluessel: schluessel, ueberschreiben: ueberschreiben);
    stdout.writeln('$n Dateien entschlüsselt nach ${pos[1]}');
  } on EntschluesselnFehler catch (e) {
    stderr.writeln('Fehler: $e');
    exit(1);
  }
}
