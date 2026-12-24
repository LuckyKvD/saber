import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:saber/data/ablage/ablage_search.dart';
import 'package:saber/data/archive/archive_keys.dart';
import 'package:saber/data/archive/archive_query.dart';

class ArchiveName {
  const ArchiveName(this.id, this.name, this.folder);
  final String id, name, folder;
}

/// Die kleine Namensliste für die Gesamtsuche bei gesperrtem Archiv: nur Name,
/// Ordner und Kennung, verschlüsselt mit einem vom Feder-Hauptschlüssel
/// abgeleiteten Schlüssel. Inhalte, Größen oder Daten stehen nicht darin.
class ArchiveNames {
  ArchiveNames(this.file, this.master);
  final File file;

  /// Der Feder-Hauptschlüssel; `null`, solange Feder selbst gesperrt ist.
  final Future<List<int>?> Function() master;

  static final _aead = Xchacha20.poly1305Aead();
  static const _aad = 'feder-archive-names-v1';

  Future<SecretKey?> _key() async {
    final m = await master();
    if (m == null) return null;
    return Hkdf(hmac: Hmac.sha256(), outputLength: 32).deriveKey(secretKey: SecretKey(m), nonce: const <int>[], info: utf8.encode(_aad));
  }

  Future<void> write(List<ArchiveName> names) async {
    final key = await _key();
    if (key == null) return;
    final clear = utf8.encode(jsonEncode([for (final n in names) [n.id, n.name, n.folder]]));
    final box = await _aead.encrypt(clear, secretKey: key, nonce: ArchiveKeys.randomBytes(24), aad: utf8.encode(_aad));
    file.parent.createSync(recursive: true);
    final tmp = File('${file.path}.tmp')..writeAsBytesSync([...box.nonce, ...box.cipherText, ...box.mac.bytes], flush: true);
    tmp.renameSync(file.path);
  }

  Future<List<ArchiveName>> read() async {
    final key = await _key();
    if (key == null || !file.existsSync()) return const [];
    final Uint8List data = file.readAsBytesSync();
    if (data.length < 40) return const [];
    try {
      final clear = await _aead.decrypt(
        SecretBox(data.sublist(24, data.length - 16), nonce: data.sublist(0, 24), mac: Mac(data.sublist(data.length - 16))),
        secretKey: key,
        aad: utf8.encode(_aad),
      );
      return [
        for (final e in jsonDecode(utf8.decode(clear)) as List) ArchiveName((e as List)[0] as String, e[1] as String, e[2] as String),
      ];
    } on SecretBoxAuthenticationError {
      return const [];
    }
  }

  void delete() {
    if (file.existsSync()) file.deleteSync();
  }

  /// Treffer allein über Name und Ordner; Namenstreffer vor Ordnertreffern.
  static List<ArchiveName> match(List<ArchiveName> names, String input) {
    final groups = ArchiveQuery.parseAll(input);
    if (groups.isEmpty) return const [];
    final inName = <ArchiveName>[], inFolder = <ArchiveName>[];
    for (final n in names) {
      final name = ArchiveQuery.tokens(AblageSearchIndex.fold(n.name)).join(' ');
      final both = '$name ${ArchiveQuery.tokens(AblageSearchIndex.fold(n.folder)).join(' ')}';
      var found = false, byName = false;
      for (final q in groups) {
        final wanted = [...q.words, for (final p in q.phrases) p.join(' ')];
        if (!wanted.every(both.contains)) continue;
        if (q.without.any((w) => both.contains(w.join(' ')))) continue;
        found = true;
        byName = byName || wanted.every(name.contains);
      }
      if (found) (byName ? inName : inFolder).add(n);
    }
    return [...inName, ...inFolder];
  }
}
