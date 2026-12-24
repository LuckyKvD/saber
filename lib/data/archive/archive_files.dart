import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:saber/data/archive/archive_catalog.dart';
import 'package:saber/data/ablage/ablage_backend.dart';
import 'package:saber/data/ablage/ablage_crypto.dart';
import 'package:saber/data/ablage/ablage_store.dart';
import 'package:saber/data/archive/archive_keys.dart';

class _Digest implements Sink<Digest> {
  late Digest value;
  @override
  void add(Digest data) => value = data;
  @override
  void close() {}
}

/// SHA-256 einer Quelle, blockweise gelesen.
Future<String> sourceSha256(AblageSource source) async {
  final out = _Digest();
  final input = sha256.startChunkedConversion(out);
  for (var at = 0; at < source.size;) {
    final b = await _readExact(source, at, at + AblageCrypto.blockSize > source.size ? source.size - at : AblageCrypto.blockSize);
    input.add(b);
    at += b.length;
  }
  input.close();
  return out.value.toString();
}

Future<Uint8List> _readExact(AblageSource s, int offset, int length) async {
  final b = await s.read(offset, length);
  if (b.length != length) throw const AblageException('Die Quelldatei ist kürzer als angegeben oder nicht mehr lesbar.');
  return b;
}

/// Die verschlüsselten Dateien des Archivs im gewählten Ordner. Namen sind
/// Zufallszahlen, je Dokumentfassung `<id>.fab` (Inhalt) und `<id>.fam`
/// (Angaben), verteilt auf 256 Unterordner. Nichts wird überschrieben.
class ArchiveFiles {
  ArchiveFiles(this.folder, {this.useIsolate = true});

  /// Liefert den Ordner zum Unterpfad ('' = Archiv-Ordner selbst).
  final AblageBackend Function(String sub) folder;
  final bool useIsolate;

  static const rootName = 'Feder-Archiv';
  static const keyFileName = 'archiv-schluessel';

  final _backends = <String, AblageBackend>{};
  AblageBackend _dir(String sub) => _backends[sub] ??= folder(sub);
  AblageBackend _of(String id) => _dir(id.substring(0, 2));

  /// Legt die Wiederherstellungs-Hülle neben die Dokumente und entfernt danach
  /// ältere, damit ein ersetzter Wiederherstellungsschlüssel nichts mehr öffnet.
  Future<void> writeKeyFile(Uint8List wrapped) async {
    final dir = _dir('');
    final name = '$keyFileName-${DateTime.now().microsecondsSinceEpoch}';
    await dir.create(name, wrapped);
    for (final f in await dir.list()) {
      if (f.name != name && f.name.startsWith(keyFileName)) await dir.delete(f.name);
    }
  }

  Future<Uint8List> _seal(Uint8List key, Uint8List h, int i, bool last, Uint8List plain) =>
      useIsolate ? AblageCrypto.sealBlock(key, h, i, last, plain) : AblageCrypto.sealBlockWithKey(key, h, i, last, plain);
  Future<Uint8List> _open(Uint8List key, Uint8List h, int i, bool last, Uint8List sealed) =>
      useIsolate ? AblageCrypto.openBlock(key, h, i, last, sealed) : AblageCrypto.openBlockWithKey(key, h, i, last, sealed);

  /// Verschlüsselt [source] unter [id] und liest danach zur Probe alles wieder.
  /// Wirft, wenn die Prüfsumme nicht [sha] entspricht; dann bleibt nichts liegen.
  Future<void> writeContent(Uint8List key, String id, AblageSource source, String sha) async {
    final h = AblageCrypto.header(kind: AblageCrypto.kindContent, blobId: unhex(id), noncePrefix: ArchiveKeys.randomBytes(16));
    final dir = _of(id);
    final name = '$id.fab';
    final size = source.size;
    final blocks = size == 0 ? 1 : (size + AblageCrypto.blockSize - 1) ~/ AblageCrypto.blockSize;
    var created = false;
    try {
      for (var i = 0; i < blocks; i++) {
        final from = i * AblageCrypto.blockSize;
        final len = size - from > AblageCrypto.blockSize ? AblageCrypto.blockSize : size - from;
        final sealed = await _seal(key, h, i, i == blocks - 1, await _readExact(source, from, len));
        if (!created) {
          await dir.create(name, Uint8List.fromList([...h, ...sealed]));
          created = true;
        } else {
          await dir.append(name, sealed);
        }
      }
      final out = _Digest();
      final input = sha256.startChunkedConversion(out);
      final reader = await open(key, id, size);
      for (var i = 0; i < blocks; i++) {
        input.add(await reader.block(i));
      }
      input.close();
      if (out.value.toString() != sha) throw const AblageException('Die Kontrolle nach dem Schreiben passt nicht zur Quelle.');
    } on Object {
      if (created) await delete(id);
      rethrow;
    }
  }

  /// Die Angaben zu einem Dokument, wie sie verschlüsselt neben dem Inhalt liegen.
  static Map<String, Object?> metaOf(ArchiveDoc d) => {
    'v': 1,
    'doc': d.id,
    'name': d.name,
    'folder': d.folder,
    'size': d.size,
    'sha256': d.sha256,
    'mod': d.modified,
    'added': d.added,
    'version': d.version,
  };

  Future<void> writeMeta(Uint8List key, String id, Map<String, Object?> meta) async {
    final blob = await AblageCrypto.sealAll(
      key,
      kind: AblageCrypto.kindMeta,
      blobId: unhex(id),
      noncePrefix: ArchiveKeys.randomBytes(16),
      plain: Uint8List.fromList(utf8.encode(jsonEncode(meta))),
    );
    await _of(id).create('$id.fam', blob);
  }

  Future<Map<String, dynamic>> readMeta(Uint8List key, String id) async {
    final dir = _of(id);
    final blob = await dir.read('$id.fam', 0, await dir.size('$id.fam'));
    final plain = await AblageCrypto.openAll(key, blob, expectKind: AblageCrypto.kindMeta, expectId: unhex(id));
    return jsonDecode(utf8.decode(plain)) as Map<String, dynamic>;
  }

  Future<ArchiveReader> open(Uint8List key, String id, int size) async {
    final h = await _of(id).read('$id.fab', 0, AblageCrypto.headerLength);
    AblageCrypto.parseHeader(h);
    return ArchiveReader._(this, key, id, size, h);
  }

  /// Ist der Speicher da und der Archiv-Ordner der richtige?
  Future<bool> reachable() async => (await _dir('').list()).any((f) => f.name.startsWith(keyFileName));

  /// Löscht alle Dokumentdateien, ordnerweise (viel schneller als einzeln).
  /// Die Schlüsseldatei bleibt. Kann nach einem Abbruch wiederholt werden.
  Future<void> deleteAll(void Function(int done, int total) onProgress) async {
    for (var i = 0; i < 256; i++) {
      onProgress(i, 256);
      final sub = i.toRadixString(16).padLeft(2, '0');
      final dir = _dir(sub);
      if (dir is SafBackend) {
        await dir.deleteFolder();
      } else {
        for (final f in await dir.list()) {
          await dir.delete(f.name);
        }
      }
      _backends.remove(sub);
    }
    onProgress(256, 256);
  }

  /// Nur für abgebrochene Importe: entfernt die Dateien einer Fassung.
  Future<void> delete(String id) async {
    for (final n in ['$id.fam', '$id.fab']) {
      try {
        await _of(id).delete(n);
      } on Object {
        // Rest ohne Katalogeintrag schadet nicht.
      }
    }
  }
}

/// Liest beliebige Bereiche eines verschlüsselten Dokuments, ohne es je als
/// Klartext abzulegen. Nur wenige Blöcke bleiben im Arbeitsspeicher.
class ArchiveReader implements AblageSource {
  ArchiveReader._(this._files, this._key, this.id, this.size, this._header);
  final ArchiveFiles _files;
  Uint8List _key;
  final String id;
  @override
  final int size;
  final Uint8List _header;
  final _cache = <int, Uint8List>{};
  static const _keep = 8;

  int get _blocks => size == 0 ? 1 : (size + AblageCrypto.blockSize - 1) ~/ AblageCrypto.blockSize;

  Future<Uint8List> block(int i) async {
    final hit = _cache.remove(i);
    if (hit != null) return _cache[i] = hit;
    if (_key.isEmpty) throw const AblageException('Gesperrt.');
    final from = i * AblageCrypto.blockSize;
    final plainLen = size - from > AblageCrypto.blockSize ? AblageCrypto.blockSize : size - from;
    final sealed = await _files._of(id).read('$id.fab', AblageCrypto.headerLength + i * (AblageCrypto.blockSize + AblageCrypto.macLength), plainLen + AblageCrypto.macLength);
    final plain = await _files._open(_key, _header, i, i == _blocks - 1, sealed);
    _cache[i] = plain;
    if (_cache.length > _keep) _cache.remove(_cache.keys.first);
    return plain;
  }

  @override
  Future<Uint8List> read(int offset, int length) async {
    final end = offset + length > size ? size : offset + length;
    if (end <= offset) return Uint8List(0);
    final out = Uint8List(end - offset);
    for (var at = offset; at < end;) {
      final i = at ~/ AblageCrypto.blockSize;
      final b = await block(i);
      final inside = at - i * AblageCrypto.blockSize;
      final n = b.length - inside < end - at ? b.length - inside : end - at;
      out.setRange(at - offset, at - offset + n, b, inside);
      at += n;
    }
    return out;
  }

  /// Vergisst Schlüssel und gelesene Blöcke.
  void close() {
    _cache.clear();
    _key = Uint8List(0);
  }
}
