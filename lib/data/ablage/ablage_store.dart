import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:saber/data/save_timings.dart';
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
    this.tag = '',
    String? blob,
    this.deleted = 0,
    this.device = '',
    this.conflictCopy = false,
    this.added = 0,
    this.prev = const [],
  }) : blob = blob ?? id;

  /// 32 Hex-Zeichen: Kennung des Dokuments (bleibt bei Umbenennen, Verschieben, Löschen gleich).
  final String id;

  /// Fassung der Meta-Datei; jede Änderung schreibt eine neue, höhere Fassung.
  final int rev;

  /// 8 Hex-Zeichen, damit zwei Geräte nie dieselbe Meta-Datei mit verschiedenem Inhalt schreiben. Leer bei Fassungen aus Phase 2.
  final String tag;
  final String name;

  /// Ordnerpfad mit `/`, leer = oberste Ebene.
  final String folder;
  final int size;
  final int modified;
  final String sha256;

  /// Zeitpunkt, an dem diese Meta-Fassung geschrieben wurde.
  final int created;

  /// Kennung der Inhaltsdatei (`<blob>.fab`); bisher gleich [id].
  final String blob;

  /// Zeitpunkt des Löschens (Papierkorb); 0 = nicht gelöscht.
  final int deleted;

  /// Gerätename, das diese Fassung geschrieben hat.
  final String device;

  /// Zeitpunkt, an dem das Dokument in die Ablage kam (bleibt bei Umbenennen und Verschieben gleich); 0 = älteres Meta ohne Angabe.
  final int added;

  /// Kennungen früherer Inhaltsdateien dieses Dokuments (nach dem Bearbeiten); bleiben bis zum endgültigen Löschen erhalten.
  final List<String> prev;

  /// „Abgelegt am“: [added], sonst die Zeit der ersten bekannten Fassung.
  int get addedAt => added != 0 ? added : created;

  /// Nur Anzeige: Fassung, die bei gleichzeitiger Änderung auf zwei Geräten unterlegen war.
  final bool conflictCopy;

  String get path => folder.isEmpty ? name : '$folder/$name';

  String get metaFile => tag.isEmpty ? '$id.$rev.fam' : '$id.$rev.$tag.fam';

  AblageDoc copyWith({String? name, String? folder, int? deleted, bool? conflictCopy}) => AblageDoc(
    id: id,
    rev: rev,
    tag: tag,
    name: name ?? this.name,
    folder: folder ?? this.folder,
    size: size,
    modified: modified,
    sha256: sha256,
    created: created,
    blob: blob,
    deleted: deleted ?? this.deleted,
    device: device,
    conflictCopy: conflictCopy ?? this.conflictCopy,
    added: added,
    prev: prev,
  );

  Map<String, Object?> toJson() => {
    'v': 1,
    'id': id,
    'rev': rev,
    'name': name,
    'folder': folder,
    'size': size,
    'mod': modified,
    'sha256': sha256,
    'created': created,
    if (blob != id) 'blob': blob,
    if (deleted != 0) 'del': deleted,
    if (device.isNotEmpty) 'dev': device,
    if (added != 0) 'added': added,
    if (prev.isNotEmpty) 'prev': prev,
  };

  static AblageDoc fromJson(Map<String, dynamic> j, {String tag = ''}) => AblageDoc(
    id: j['id'] as String,
    rev: (j['rev'] as num).toInt(),
    tag: tag,
    name: j['name'] as String,
    folder: (j['folder'] as String?) ?? '',
    size: (j['size'] as num).toInt(),
    modified: (j['mod'] as num?)?.toInt() ?? 0,
    sha256: j['sha256'] as String,
    created: (j['created'] as num?)?.toInt() ?? 0,
    blob: j['blob'] as String?,
    deleted: (j['del'] as num?)?.toInt() ?? 0,
    device: (j['dev'] as String?) ?? '',
    added: (j['added'] as num?)?.toInt() ?? 0,
    prev: [for (final x in (j['prev'] as List<dynamic>?) ?? const []) x as String],
  );

  /// Gleicher sichtbarer Zustand (Name, Ort, Inhalt, gelöscht)?
  bool sameState(AblageDoc o) => name == o.name && folder == o.folder && blob == o.blob && (deleted != 0) == (o.deleted != 0);
}

/// Befund eines Durchlaufs durch den Ablage-Ordner.
class AblageScan {
  const AblageScan({required this.docs, required this.trashed, required this.orphans, required this.broken, required this.unknown, this.cloudOnly = 0, this.missingBlobs = const {}});

  /// Vollständige Dokumente (neueste Meta-Fassung je ID), dazu Konflikt-Kopien.
  final List<AblageDoc> docs;

  /// Gelöschte Dokumente (Papierkorb).
  final List<AblageDoc> trashed;

  /// Inhaltsdateien ohne Meta (abgebrochener Import).
  final List<String> orphans;

  /// Meta ohne Inhaltsdatei oder Meta, die sich nicht lesen lässt (falscher Schlüssel, beschädigt).
  final List<String> broken;

  /// Dateien, die nicht zur Ablage gehören.
  final List<String> unknown;

  /// Dokumente, deren Inhalt nur auf dem Server liegt („Nur bei Bedarf laden“).
  final int cloudOnly;

  /// Kennungen (`blob`) der Inhalte, die nur auf dem Server liegen.
  final Set<String> missingBlobs;

  /// Liegt der Inhalt von [d] auf diesem Gerät?
  bool isLocal(AblageDoc d) => !missingBlobs.contains(d.blob);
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

/// Die verschlüsselte Ablage in einem Ordner. Unveränderliche Dateien: Inhalt `<blob>.fab`, Meta `<id>.<rev>.<tag>.fam`.
/// Die Meta-Datei wird zuletzt geschrieben; erst damit gilt ein Dokument als angelegt.
/// Umbenennen, Verschieben, Löschen und Wiederherstellen sind neue Meta-Fassungen (höhere `rev`).
/// Schreiben zwei Geräte gleichzeitig dieselbe Fassung, bleiben beide Dateien erhalten (verschiedene `tag`);
/// die Anzeige zeigt dann die jüngere als Dokument und die andere als „Konflikt“-Kopie – ganz ohne Absprache.
class AblageStore {
  AblageStore(this.backend, this.key, {Random? random, this.useIsolate = true, this.device = 'Gerät', DateTime Function()? clock, this.indexFile})
    : _rnd = random ?? Random.secure(),
      _clock = clock ?? DateTime.now;

  final AblageBackend backend;
  final Uint8List key;
  final bool useIsolate;

  /// Verschlüsselter Merkzettel der schon gelesenen Meta-Dateien (nur lokal, nur mit dem Ablage-Schlüssel lesbar).
  /// Meta-Dateien ändern sich nie (neue Fassung = neue Datei), darum gilt ein Eintrag für immer.
  final File? indexFile;
  Map<String, AblageDoc>? _index;
  static final _indexId = Uint8List(16);

  /// Name dieses Geräts (erscheint in Konflikt-Kopien).
  final String device;
  final Random _rnd;
  final DateTime Function() _clock;

  static final _content = RegExp(r'^([0-9a-f]{32})\.fab$');
  static final _meta = RegExp(r'^([0-9a-f]{32})\.(\d+)(?:\.([0-9a-f]{8}))?\.fam$');

  static bool isContentName(String n) => _content.hasMatch(n);
  static bool isMetaName(String n) => _meta.hasMatch(n);
  static bool isAblageName(String n) => isContentName(n) || isMetaName(n);

  Uint8List randomBytes(int n) => Uint8List.fromList([for (var i = 0; i < n; i++) _rnd.nextInt(256)]);

  Future<Uint8List> _seal(Uint8List h, int i, bool last, Uint8List plain) =>
      useIsolate ? AblageCrypto.sealBlock(key, h, i, last, plain) : AblageCrypto.sealBlockWithKey(key, h, i, last, plain);

  Future<Uint8List> _open(Uint8List h, int i, bool last, Uint8List sealed) =>
      useIsolate ? AblageCrypto.openBlock(key, h, i, last, sealed) : AblageCrypto.openBlockWithKey(key, h, i, last, sealed);

  // ---- Lesen ---------------------------------------------------------------------------------

  /// Liest die Ablage. [cloudOnlyOk]: fehlende Inhaltsdateien sind erlaubt („Nur bei Bedarf laden“).
  Future<Map<String, AblageDoc>> _loadIndex() async {
    final cached = _index;
    if (cached != null) return cached;
    final out = <String, AblageDoc>{};
    final f = indexFile;
    if (f != null && f.existsSync()) {
      try {
        final plain = await AblageCrypto.openAll(key, await f.readAsBytes(), expectKind: AblageCrypto.kindMeta, expectId: _indexId);
        final j = jsonDecode(utf8.decode(plain)) as Map<String, dynamic>;
        for (final e in j.entries) {
          final m = _meta.firstMatch(e.key);
          if (m == null) continue;
          out[e.key] = AblageDoc.fromJson(e.value as Map<String, dynamic>, tag: m.group(3) ?? '');
        }
      } on Object {
        out.clear(); // beschädigt oder anderer Schlüssel: neu aufbauen, nichts geht verloren
      }
    }
    return _index = out;
  }

  Future<void> _saveIndex(Map<String, AblageDoc> idx) async {
    final f = indexFile;
    if (f == null) return;
    try {
      final plain = Uint8List.fromList(utf8.encode(jsonEncode({for (final e in idx.entries) e.key: e.value.toJson()})));
      final blob = await AblageCrypto.sealAll(key, kind: AblageCrypto.kindMeta, blobId: _indexId, noncePrefix: randomBytes(16), plain: plain);
      final tmp = File('${f.path}.tmp');
      await tmp.writeAsBytes(blob, flush: true);
      await tmp.rename(f.path);
    } on Object {
      // Merkzettel ist nur Beschleunigung
    }
  }

  Future<AblageScan> scan({bool cloudOnlyOk = false}) async {
    final files = await backend.list();
    final idx = await _loadIndex();
    final sizes = {for (final f in files) f.name: f.size};
    // Nur neue, noch nie gelesene Meta-Dateien der jüngsten Fassung werden gelesen; mehrere gleichzeitig.
    final topRev = <String, int>{};
    for (final f in files) {
      final m = _meta.firstMatch(f.name);
      if (m == null) continue;
      final r = int.parse(m.group(2)!);
      final id = m.group(1)!;
      if (r > (topRev[id] ?? -1)) topRev[id] = r;
    }
    final want = [
      for (final f in files)
        if (_meta.firstMatch(f.name) case final m? when int.parse(m.group(2)!) == topRev[m.group(1)!] && !idx.containsKey(f.name)) f.name,
    ];
    final failed = <String, String>{};
    var changed = false;
    for (var i = 0; i < want.length; i += 6) {
      await Future.wait([
        for (final n in want.skip(i).take(6))
          () async {
            try {
              idx[n] = await readMetaFile(n, size: sizes[n]);
              changed = true;
            } on Object catch (x) {
              failed[n] = '$x';
            }
          }(),
      ]);
    }
    final live = sizes.keys.toSet();
    final before = idx.length;
    idx.removeWhere((k, _) => !live.contains(k));
    if (changed || idx.length != before) await _saveIndex(idx);
    final contents = <String>{};
    final metas = <String, List<({int rev, String tag, String file})>>{};
    final unknown = <String>[];
    for (final f in files) {
      final c = _content.firstMatch(f.name);
      final m = _meta.firstMatch(f.name);
      if (c != null) {
        contents.add(c.group(1)!);
      } else if (m != null) {
        (metas[m.group(1)!] ??= []).add((rev: int.parse(m.group(2)!), tag: m.group(3) ?? '', file: f.name));
      } else if (!f.name.endsWith('.part')) {
        unknown.add(f.name);
      }
    }
    final docs = <AblageDoc>[];
    final trashed = <AblageDoc>[];
    final broken = <String>[];
    final referenced = <String>{};
    var cloudOnly = 0;
    final missing = <String>{};
    for (final e in metas.entries) {
      final top = e.value.map((x) => x.rev).reduce(max);
      final valid = <AblageDoc>[];
      for (final m in e.value.where((x) => x.rev == top)) {
        final hit = idx[m.file];
        if (hit != null) {
          valid.add(hit);
        } else {
          broken.add('${m.file}: ${failed[m.file] ?? 'nicht lesbar'}');
        }
      }
      if (valid.isEmpty) continue;
      // Jüngste Fassung gewinnt; bei Gleichstand der größere Tag (auf allen Geräten dieselbe Wahl).
      valid.sort((a, b) {
        final c = a.created.compareTo(b.created);
        return c != 0 ? c : a.tag.compareTo(b.tag);
      });
      final win = valid.last;
      referenced..add(win.blob)..addAll(win.prev);
      final present = contents.contains(win.blob);
      if (!present && win.deleted == 0) {
        if (cloudOnlyOk) {
          cloudOnly++;
          missing.add(win.blob);
        } else {
          broken.add('${win.blob}.fab fehlt (${win.name})');
          continue;
        }
      }
      (win.deleted != 0 ? trashed : docs).add(win);
      for (final lose in valid.take(valid.length - 1)) {
        if (lose.sameState(win) || lose.deleted != 0) continue;
        referenced..add(lose.blob)..addAll(lose.prev);
        docs.add(lose.copyWith(name: conflictName(lose), conflictCopy: true));
      }
    }
    final orphans = [for (final c in contents) if (!referenced.contains(c) && !metas.containsKey(c)) '$c.fab'];
    int byPath(AblageDoc a, AblageDoc b) => a.path.toLowerCase().compareTo(b.path.toLowerCase());
    docs.sort(byPath);
    trashed.sort((a, b) => b.deleted.compareTo(a.deleted));
    return AblageScan(docs: docs, trashed: trashed, orphans: orphans, broken: broken, unknown: unknown, cloudOnly: cloudOnly, missingBlobs: missing);
  }

  /// „name (Konflikt Gerät TT.MM.JJJJ).ext“
  static String conflictName(AblageDoc d) {
    final t = DateTime.fromMillisecondsSinceEpoch(d.created);
    String two(int v) => v.toString().padLeft(2, '0');
    final mark = ' (Konflikt ${d.device.isEmpty ? 'Gerät' : d.device} ${two(t.day)}.${two(t.month)}.${t.year})';
    final dot = d.name.lastIndexOf('.');
    return dot > 0 ? '${d.name.substring(0, dot)}$mark${d.name.substring(dot)}' : '${d.name}$mark';
  }

  Future<AblageDoc> readMetaFile(String file, {int? size}) async {
    final m = _meta.firstMatch(file);
    if (m == null) throw const FormatException('Keine Meta-Datei.');
    final id = m.group(1)!;
    final len = (size != null && size >= 0) ? size : await backend.size(file);
    final blob = await backend.read(file, 0, len);
    final plain = await AblageCrypto.openAll(key, blob, expectKind: AblageCrypto.kindMeta, expectId: unhex(id));
    final doc = AblageDoc.fromJson(jsonDecode(utf8.decode(plain)) as Map<String, dynamic>, tag: m.group(3) ?? '');
    if (doc.id != id || doc.rev != int.parse(m.group(2)!)) throw const FormatException('Meta passt nicht zum Dateinamen.');
    return doc;
  }

  /// Liest den ganzen Inhalt (Block für Block geprüft) und gibt ihn als Strom von Stücken weiter.
  Stream<Uint8List> readContent(AblageDoc doc) async* {
    final name = '${doc.blob}.fab';
    final total = await backend.size(name);
    final h = await backend.read(name, 0, AblageCrypto.headerLength);
    final p = AblageCrypto.parseHeader(h);
    if (p.kind != AblageCrypto.kindContent || hex(p.blobId) != doc.blob) throw const FormatException('Inhaltsdatei gehört nicht zu diesem Dokument.');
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

  /// Prüft eine Datei der Ablage vollständig (jeder Block, Kopf, Länge), ohne ein Meta zu brauchen.
  /// Gibt die Klartextlänge zurück; wirft [FormatException].
  Future<int> verifyBlob(String file, {int? expectPlainLength}) async {
    final c = _content.firstMatch(file);
    final m = _meta.firstMatch(file);
    if (c == null && m == null) throw const FormatException('Keine Ablage-Datei.');
    final id = (c ?? m!).group(1)!;
    final total = await backend.size(file);
    final h = await backend.read(file, 0, AblageCrypto.headerLength);
    final p = AblageCrypto.parseHeader(h);
    if (hex(p.blobId) != id) throw const FormatException('Datei gehört zu einer anderen ID.');
    if (p.kind != (c != null ? AblageCrypto.kindContent : AblageCrypto.kindMeta)) throw const FormatException('Falsche Art von Ablage-Datei.');
    final n = AblageCrypto.blockCount(total, block: p.block);
    final per = p.block + AblageCrypto.macLength;
    var plain = 0;
    for (var i = 0; i < n; i++) {
      final from = AblageCrypto.headerLength + i * per;
      final len = i == n - 1 ? total - from : per;
      final sealed = await backend.read(file, from, len);
      if (sealed.length != len) throw const FormatException('Datei abgeschnitten.');
      plain += (await _open(h, i, i == n - 1, sealed)).length;
    }
    if (expectPlainLength != null && plain != expectPlainLength) throw const FormatException('Länge stimmt nicht mit dem Meta überein.');
    return plain;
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
  }) => _writeContentAndMeta(
    source: source,
    onProgress: onProgress,
    cancelled: cancelled,
    build: (blobId, total, digest) => AblageDoc(
      id: blobId,
      rev: 1,
      tag: hex(randomBytes(4)),
      name: name,
      folder: folder,
      size: total,
      modified: modified,
      sha256: digest,
      created: _clock().millisecondsSinceEpoch,
      device: device,
      added: _clock().millisecondsSinceEpoch,
    ),
  );

  /// Ersetzt den Inhalt eines Dokuments (z. B. nach dem Bearbeiten): neue Inhaltsdatei mit neuer Kennung, geprüft,
  /// dann eine neue Meta-Fassung desselben Dokuments. Die bisherige Fassung bleibt als „frühere Fassung“ erhalten
  /// (Meta-Feld `prev`) und wird erst mit dem Dokument endgültig gelöscht.
  Future<AblageDoc> replaceContent(
    AblageDoc d,
    AblageSource source, {
    required int modified,
    void Function(int done, int total)? onProgress,
    bool Function()? cancelled,
  }) => _writeContentAndMeta(
    source: source,
    onProgress: onProgress,
    cancelled: cancelled,
    build: (blobId, total, digest) => AblageDoc(
      id: d.id,
      rev: d.rev + 1,
      tag: hex(randomBytes(4)),
      name: d.name,
      folder: d.folder,
      size: total,
      modified: modified,
      sha256: digest,
      created: _clock().millisecondsSinceEpoch,
      blob: blobId,
      deleted: d.deleted,
      device: device,
      added: d.addedAt,
      prev: [...d.prev, d.blob],
    ),
  );

  Future<AblageDoc> _writeContentAndMeta({
    required AblageSource source,
    required AblageDoc Function(String blobId, int total, String digest) build,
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
        final sealed = await SaveTimings.time('Verschlüsseln', () => _seal(h, i, i == n - 1, plain));
        if (i == 0) {
          await SaveTimings.time('Schreiben', () => backend.create(file, Uint8List.fromList([...h, ...sealed])));
          created = true;
        } else {
          await SaveTimings.time('Schreiben', () => backend.append(file, sealed));
        }
        onProgress?.call(i * AblageCrypto.blockSize + want, total);
      }
      hash.close();
      final digest = out.events.single.toString();
      final written = await backend.size(file);
      if (written != AblageCrypto.sealedLength(total)) {
        throw AblageException('Größe der verschlüsselten Datei stimmt nicht ($written statt ${AblageCrypto.sealedLength(total)} Byte).');
      }
      final doc = build(id, total, digest);
      // Zurücklesen und prüfen, bevor das Dokument gilt.
      final back = await SaveTimings.time('Zurücklesen und prüfen', () => measure(doc));
      if (back.size != total || back.sha256 != digest) throw const AblageException('Prüfung nach dem Schreiben fehlgeschlagen (Inhalt weicht ab).');
      await _writeMeta(doc);
      return await readMetaFile(doc.metaFile);
    } on AblageException {
      if (created) await _tryDelete(file);
      rethrow;
    } on Object catch (e) {
      if (created) await _tryDelete(file);
      throw AblageException('$e');
    }
  }

  /// Schreibt eine neue Meta-Fassung (höhere `rev`, frischer Tag) – Umbenennen, Verschieben, Löschen, Wiederherstellen.
  Future<AblageDoc> _newRev(AblageDoc d, {String? name, String? folder, int? deleted}) async {
    final next = AblageDoc(
      id: d.id,
      rev: d.rev + 1,
      tag: hex(randomBytes(4)),
      name: name ?? d.name,
      folder: folder ?? d.folder,
      size: d.size,
      modified: d.modified,
      sha256: d.sha256,
      created: _clock().millisecondsSinceEpoch,
      blob: d.blob,
      deleted: deleted ?? d.deleted,
      device: device,
      added: d.addedAt,
      prev: d.prev,
    );
    await _writeMeta(next);
    return readMetaFile(next.metaFile);
  }

  /// Löst einen Konflikt: [keep] wird die gültige Fassung, alle [others] (gleiche Kennung, andere Inhalte) wandern in die
  /// früheren Fassungen und gehen nicht verloren. Name und Ordner kommen von der regulären (nicht umbenannten) Fassung,
  /// die Konflikt-Kopie trägt nur einen Anzeigenamen.
  Future<AblageDoc> resolveConflict(AblageDoc keep, List<AblageDoc> others) async {
    final all = [keep, ...others];
    if (others.isEmpty || all.any((d) => d.id != keep.id)) {
      throw const AblageException('Das ist kein Konflikt dieses Dokuments.');
    }
    final base = all.firstWhere((d) => !d.conflictCopy, orElse: () => keep);
    final prev = <String>[...keep.prev];
    for (final o in others) {
      for (final b in [...o.prev, o.blob]) {
        if (b != keep.blob && !prev.contains(b)) prev.add(b);
      }
    }
    final next = AblageDoc(
      id: keep.id,
      rev: all.map((d) => d.rev).reduce((a, b) => a > b ? a : b) + 1,
      tag: hex(randomBytes(4)),
      name: base.name,
      folder: base.folder,
      size: keep.size,
      modified: keep.modified,
      sha256: keep.sha256,
      created: _clock().millisecondsSinceEpoch,
      blob: keep.blob,
      device: device,
      added: keep.addedAt,
      prev: prev,
    );
    await _writeMeta(next);
    return readMetaFile(next.metaFile);
  }

  Future<AblageDoc> rename(AblageDoc d, String name) => _newRev(d, name: name);

  Future<AblageDoc> move(AblageDoc d, String folder) => _newRev(d, folder: folder);

  /// In den Papierkorb (Meta-Fassung mit Löschzeit). Der Inhalt bleibt, bis der Papierkorb ihn endgültig löscht.
  Future<AblageDoc> trash(AblageDoc d) => _newRev(d, deleted: _clock().millisecondsSinceEpoch);

  Future<AblageDoc> restore(AblageDoc d) => _newRev(d, deleted: 0);

  Future<void> _writeMeta(AblageDoc doc) async {
    final plain = Uint8List.fromList(utf8.encode(jsonEncode(doc.toJson())));
    final blob = await AblageCrypto.sealAll(key, kind: AblageCrypto.kindMeta, blobId: unhex(doc.id), noncePrefix: randomBytes(16), plain: plain);
    await backend.create(doc.metaFile, blob);
  }

  Future<void> _tryDelete(String name) async {
    try {
      await backend.delete(name);
    } on Object {
      // Rest bleibt als „verwaist“ sichtbar und lässt sich in der Ablage aufräumen
    }
  }

  /// Alle Dateien (Metas aller Fassungen, Inhaltsdateien), die zu einem Dokument gehören.
  Future<List<String>> filesOf(String id) async {
    final names = <String>{};
    for (final f in await backend.list()) {
      final m = _meta.firstMatch(f.name);
      if (m != null && m.group(1) == id) {
        names.add(f.name);
        try {
          names.add('${(await readMetaFile(f.name)).blob}.fab');
        } on Object {
          // nicht lesbare Meta: nur sie selbst
        }
      }
    }
    names.add('$id.fab');
    return names.toList();
  }

  /// Löscht Papierkorb-Einträge endgültig, die länger als [days] Tage gelöscht sind. Gibt die gelöschten Dateinamen zurück.
  Future<List<String>> purgeExpired(AblageScan scan, {required int days}) async {
    final limit = _clock().subtract(Duration(days: days)).millisecondsSinceEpoch;
    final gone = <String>[];
    for (final d in scan.trashed) {
      if (d.deleted > limit) continue;
      gone.addAll(await purgeNow(d));
    }
    return gone;
  }

  /// Löscht ein Dokument endgültig (nur aus dem Papierkorb aufrufen).
  Future<List<String>> purgeNow(AblageDoc d) async {
    final files = await filesOf(d.id);
    // Metas zuerst: bricht es ab, bleibt höchstens ein Inhalt ohne Meta, nie ein Meta ohne Inhalt.
    files.sort((a, b) => (isMetaName(a) ? 0 : 1).compareTo(isMetaName(b) ? 0 : 1));
    for (final f in files) {
      await backend.delete(f);
    }
    return files;
  }

  /// Aufbewahrung alter Fassungen eines Dokuments, bevor Feder zum Aufräumen anbietet.
  static const oldVersionDays = 60;

  /// Alte Inhaltsdateien (frühere Fassungen), die seit mehr als [days] Tagen ersetzt sind. Nur Dokumente, die nicht im
  /// Papierkorb liegen. Nie dabei: Inhalte, die ein Dokument oder eine Konflikt-Kopie heute benutzt. Der Zeitpunkt des
  /// Ersetzens kommt aus den älteren Meta-Fassungen (frühestes `created`, in dessen `prev` die Datei steht); ist der nicht
  /// lesbar, bleibt die Datei erhalten.
  Future<List<AblageOldVersion>> oldVersions(AblageScan scan, {int days = oldVersionDays}) async {
    final limit = _clock().subtract(Duration(days: days)).millisecondsSinceEpoch;
    final files = await backend.list();
    final sizes = {for (final f in files) f.name: f.size};
    final inUse = <String>{for (final d in [...scan.docs, ...scan.trashed]) d.blob};
    final out = <AblageOldVersion>[];
    final seen = <String>{};
    for (final d in scan.docs) {
      if (d.conflictCopy || d.prev.isEmpty) continue;
      final cand = [for (final b in d.prev) if (!inUse.contains(b) && sizes.containsKey('$b.fab') && seen.add(b)) b];
      if (cand.isEmpty) continue;
      final since = <String, int>{};
      for (final f in files) {
        final m = _meta.firstMatch(f.name);
        if (m == null || m.group(1) != d.id) continue;
        try {
          final x = await readMetaFile(f.name, size: f.size);
          for (final b in x.prev) {
            if (cand.contains(b) && (since[b] == null || x.created < since[b]!)) since[b] = x.created;
          }
        } on Object {
          // nicht lesbar: Zeitpunkt bleibt unbekannt, Datei bleibt
        }
      }
      for (final b in cand) {
        final t = since[b];
        if (t == null || t > limit) continue;
        out.add(AblageOldVersion(docId: d.id, docName: d.path, file: '$b.fab', size: sizes['$b.fab']!, replacedAt: t));
      }
    }
    out.sort((a, b) => a.replacedAt.compareTo(b.replacedAt));
    return out;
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

/// Eine frühere Fassung eines Dokuments, die zum Aufräumen ansteht.
class AblageOldVersion {
  const AblageOldVersion({required this.docId, required this.docName, required this.file, required this.size, required this.replacedAt});
  final String docId;
  final String docName;

  /// Name der Inhaltsdatei (`<blob>.fab`).
  final String file;

  /// Größe der verschlüsselten Datei.
  final int size;

  /// Zeitpunkt, an dem eine neuere Fassung sie ersetzt hat.
  final int replacedAt;
}
