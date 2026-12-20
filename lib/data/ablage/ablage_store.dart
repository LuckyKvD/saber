import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:saber/data/ablage/ablage_backend.dart';
import 'package:saber/data/ablage/ablage_crypto.dart';

/// Quelle für den Import: liefert Bytes in Bereichen.
abstract class AblageSource {
  int get size;
  Future<Uint8List> read(int offset, int length);
}

/// Ein Dokument der Ablage (Inhalt der verschlüsselten Meta-Datei).
class AblageDoc {
  const AblageDoc({
    required this.id,
    required this.rev,
    required this.name,
    required this.folder,
    required this.size,
    required this.modified,
    required this.sha256,
    required this.created,
  });

  /// 32 Hex-Zeichen, zugleich Name der Inhaltsdatei (`<id>.fab`).
  final String id;
  final int rev;
  final String name;

  /// Ordnerpfad mit `/`, leer = oberste Ebene.
  final String folder;
  final int size;
  final int modified;
  final String sha256;
  final int created;

  String get path => folder.isEmpty ? name : '$folder/$name';

  Map<String, Object?> toJson() => {'v': 1, 'id': id, 'rev': rev, 'name': name, 'folder': folder, 'size': size, 'mod': modified, 'sha256': sha256, 'created': created};

  static AblageDoc fromJson(Map<String, dynamic> j) => AblageDoc(
    id: j['id'] as String,
    rev: (j['rev'] as num).toInt(),
    name: j['name'] as String,
    folder: (j['folder'] as String?) ?? '',
    size: (j['size'] as num).toInt(),
    modified: (j['mod'] as num?)?.toInt() ?? 0,
    sha256: j['sha256'] as String,
    created: (j['created'] as num?)?.toInt() ?? 0,
  );
}

/// Befund eines Durchlaufs durch den Ablage-Ordner.
class AblageScan {
  const AblageScan({required this.docs, required this.orphans, required this.broken, required this.unknown});

  /// Vollständige Dokumente (neueste Meta-Fassung je ID).
  final List<AblageDoc> docs;

  /// Inhaltsdateien ohne Meta (abgebrochener Import).
  final List<String> orphans;

  /// Meta ohne Inhaltsdatei oder Meta, die sich nicht lesen lässt (falscher Schlüssel, beschädigt).
  final List<String> broken;

  /// Dateien, die nicht zur Ablage gehören.
  final List<String> unknown;
}

String hex(Uint8List b) => b.map((e) => e.toRadixString(16).padLeft(2, '0')).join();

Uint8List unhex(String s) => Uint8List.fromList([for (var i = 0; i < s.length; i += 2) int.parse(s.substring(i, i + 2), radix: 16)]);

String _sha(List<int> bytes) => sha256.convert(bytes).toString();

class AblageException implements Exception {
  const AblageException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Die verschlüsselte Ablage in einem Ordner. Unveränderliche Dateien: Inhalt `<id>.fab`, Meta `<id>.<rev>.fam`.
/// Die Meta-Datei wird zuletzt geschrieben; erst damit gilt ein Dokument als angelegt.
class AblageStore {
  AblageStore(this.backend, this.key, {Random? random, this.useIsolate = true}) : _rnd = random ?? Random.secure();

  final AblageBackend backend;
  final Uint8List key;
  final bool useIsolate;
  final Random _rnd;

  static final _content = RegExp(r'^([0-9a-f]{32})\.fab$');
  static final _meta = RegExp(r'^([0-9a-f]{32})\.(\d+)\.fam$');

  Uint8List randomBytes(int n) => Uint8List.fromList([for (var i = 0; i < n; i++) _rnd.nextInt(256)]);

  Future<Uint8List> _seal(Uint8List h, int i, bool last, Uint8List plain) =>
      useIsolate ? AblageCrypto.sealBlock(key, h, i, last, plain) : AblageCrypto.sealBlockWithKey(key, h, i, last, plain);

  Future<Uint8List> _open(Uint8List h, int i, bool last, Uint8List sealed) =>
      useIsolate ? AblageCrypto.openBlock(key, h, i, last, sealed) : AblageCrypto.openBlockWithKey(key, h, i, last, sealed);

  // ---- Lesen ---------------------------------------------------------------------------------

  Future<AblageScan> scan() async {
    final files = await backend.list();
    final contents = <String>{};
    final metas = <String, List<int>>{};
    final unknown = <String>[];
    for (final f in files) {
      final c = _content.firstMatch(f.name);
      final m = _meta.firstMatch(f.name);
      if (c != null) {
        contents.add(c.group(1)!);
      } else if (m != null) {
        (metas[m.group(1)!] ??= []).add(int.parse(m.group(2)!));
      } else {
        unknown.add(f.name);
      }
    }
    final docs = <AblageDoc>[];
    final broken = <String>[];
    for (final e in metas.entries) {
      final revs = e.value..sort();
      if (!contents.contains(e.key)) {
        broken.add('${e.key}.fab fehlt');
        continue;
      }
      try {
        docs.add(await readMeta(e.key, revs.last));
      } on Object catch (x) {
        broken.add('${e.key}.${revs.last}.fam: $x');
      }
    }
    final orphans = [for (final c in contents) if (!metas.containsKey(c)) '$c.fab'];
    docs.sort((a, b) => a.path.toLowerCase().compareTo(b.path.toLowerCase()));
    return AblageScan(docs: docs, orphans: orphans, broken: broken, unknown: unknown);
  }

  Future<AblageDoc> readMeta(String id, int rev) async {
    final name = '$id.$rev.fam';
    final size = await backend.size(name);
    final blob = await backend.read(name, 0, size);
    final plain = await AblageCrypto.openAll(key, blob, expectKind: AblageCrypto.kindMeta, expectId: unhex(id));
    final doc = AblageDoc.fromJson(jsonDecode(utf8.decode(plain)) as Map<String, dynamic>);
    if (doc.id != id || doc.rev != rev) throw const FormatException('Meta passt nicht zum Dateinamen.');
    return doc;
  }

  /// Liest den ganzen Inhalt (Block für Block geprüft) und gibt ihn als Strom von Stücken weiter.
  Stream<Uint8List> readContent(AblageDoc doc) async* {
    final name = '${doc.id}.fab';
    final total = await backend.size(name);
    final h = await backend.read(name, 0, AblageCrypto.headerLength);
    final p = AblageCrypto.parseHeader(h);
    if (p.kind != AblageCrypto.kindContent || hex(p.blobId) != doc.id) throw const FormatException('Inhaltsdatei gehört nicht zu diesem Dokument.');
    final n = AblageCrypto.blockCount(total, block: p.block);
    final per = p.block + AblageCrypto.macLength;
    for (var i = 0; i < n; i++) {
      final from = AblageCrypto.headerLength + i * per;
      final len = i == n - 1 ? total - from : per;
      final sealed = await backend.read(name, from, len);
      if (sealed.length != len) throw const FormatException('Inhaltsdatei abgeschnitten.');
      yield await _open(h, i, i == n - 1, sealed);
    }
  }

  /// Entschlüsselt alles und liefert Größe und SHA-256 (ohne den Inhalt im Speicher zu halten).
  Future<({int size, String sha256})> measure(AblageDoc doc) async {
    final out = AccumulatorSink<Digest>();
    final sink = sha256.startChunkedConversion(out);
    var n = 0;
    await for (final b in readContent(doc)) {
      sink.add(b);
      n += b.length;
    }
    sink.close();
    return (size: n, sha256: out.events.single.toString());
  }

  /// Ganzer Inhalt im Speicher (für kleine Dateien und Tests).
  Future<Uint8List> readAll(AblageDoc doc) async {
    final b = BytesBuilder(copy: false);
    await for (final c in readContent(doc)) {
      b.add(c);
    }
    return b.toBytes();
  }

  // ---- Schreiben -----------------------------------------------------------------------------

  /// Legt ein Dokument an: Inhalt verschlüsselt schreiben, zurücklesen und prüfen, erst dann die Meta-Datei.
  /// Scheitert etwas, wird die halbfertige Inhaltsdatei wieder gelöscht und [AblageException] geworfen.
  Future<AblageDoc> add({
    required String name,
    required String folder,
    required AblageSource source,
    required int modified,
    void Function(int done, int total)? onProgress,
    bool Function()? cancelled,
  }) async {
    final id = hex(randomBytes(16));
    final file = '$id.fab';
    final h = AblageCrypto.header(kind: AblageCrypto.kindContent, blobId: unhex(id), noncePrefix: randomBytes(16));
    final total = source.size;
    final n = total == 0 ? 1 : (total + AblageCrypto.blockSize - 1) ~/ AblageCrypto.blockSize;
    final out = AccumulatorSink<Digest>();
    final hash = sha256.startChunkedConversion(out);
    var created = false;
    try {
      for (var i = 0; i < n; i++) {
        if (cancelled?.call() ?? false) throw const AblageException('Abgebrochen.');
        final want = (total - i * AblageCrypto.blockSize).clamp(0, AblageCrypto.blockSize);
        final plain = want == 0 ? Uint8List(0) : await source.read(i * AblageCrypto.blockSize, want);
        if (plain.length != want) throw const AblageException('Die Quelldatei hat sich beim Lesen verändert (kürzer als erwartet).');
        hash.add(plain);
        final sealed = await _seal(h, i, i == n - 1, plain);
        if (i == 0) {
          await backend.create(file, Uint8List.fromList([...h, ...sealed]));
          created = true;
        } else {
          await backend.append(file, sealed);
        }
        onProgress?.call(i * AblageCrypto.blockSize + want, total);
      }
      hash.close();
      final digest = out.events.single.toString();
      final written = await backend.size(file);
      if (written != AblageCrypto.sealedLength(total)) {
        throw AblageException('Größe der verschlüsselten Datei stimmt nicht ($written statt ${AblageCrypto.sealedLength(total)} Byte).');
      }
      final now = DateTime.now().millisecondsSinceEpoch;
      var doc = AblageDoc(id: id, rev: 1, name: name, folder: folder, size: total, modified: modified, sha256: digest, created: now);
      // Zurücklesen und prüfen, bevor das Dokument gilt.
      final back = await measure(doc);
      if (back.size != total || back.sha256 != digest) throw const AblageException('Prüfung nach dem Schreiben fehlgeschlagen (Inhalt weicht ab).');
      await _writeMeta(doc);
      doc = await readMeta(id, 1);
      return doc;
    } on AblageException {
      if (created) await _tryDelete(file);
      rethrow;
    } on Object catch (e) {
      if (created) await _tryDelete(file);
      throw AblageException('$e');
    }
  }

  Future<void> _writeMeta(AblageDoc doc) async {
    final plain = Uint8List.fromList(utf8.encode(jsonEncode(doc.toJson())));
    final blob = await AblageCrypto.sealAll(key, kind: AblageCrypto.kindMeta, blobId: unhex(doc.id), noncePrefix: randomBytes(16), plain: plain);
    await backend.create('${doc.id}.${doc.rev}.fam', blob);
  }

  Future<void> _tryDelete(String name) async {
    try {
      await backend.delete(name);
    } on Object {
      // Rest bleibt als „verwaist“ sichtbar und lässt sich in der Ablage aufräumen
    }
  }

  /// Löscht verwaiste Inhaltsdateien (Reste abgebrochener Importe). Gibt die Anzahl zurück.
  Future<int> removeOrphans(AblageScan scan) async {
    var n = 0;
    for (final o in scan.orphans) {
      await backend.delete(o);
      n++;
    }
    return n;
  }
}

/// Sammelt die Ergebnisse eines Hash-Laufs.
class AccumulatorSink<T> implements Sink<T> {
  final List<T> events = [];
  @override
  void add(T data) => events.add(data);
  @override
  void close() {}
}
