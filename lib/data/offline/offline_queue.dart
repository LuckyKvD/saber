import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';
import 'package:saber/data/crypto/local_crypto.dart';
import 'package:saber/data/net_errors.dart';

/// Eine wartende Änderung (Aufgabe, später Kontakt und Mail), die bei Netz nachgeholt wird.
class OfflineOp {
  OfflineOp({required this.id, required this.kind, required this.data, required this.created, this.tries = 0, this.rejected = false, this.error});

  final int id;

  /// Art, z. B. `task.update`, `task.save`, `task.create`, `task.delete`.
  final String kind;
  final Map<String, dynamic> data;
  final int created;
  int tries;

  /// Der Server hat die Änderung abgelehnt (z. B. Aufgabe dort gelöscht): bleibt sichtbar, bis du sie verwirfst.
  bool rejected;
  String? error;

  Map<String, dynamic> toJson() => {'i': id, 'k': kind, 'd': data, 'c': created, if (tries > 0) 't': tries, if (rejected) 'r': 1, if (error != null) 'e': error};

  static OfflineOp? fromJson(Object? j) {
    if (j is! Map) return null;
    final i = j['i'], k = j['k'], d = j['d'], c = j['c'];
    if (i is! int || k is! String || d is! Map || c is! int) return null;
    return OfflineOp(
      id: i,
      kind: k,
      data: Map<String, dynamic>.from(d),
      created: c,
      tries: (j['t'] as int?) ?? 0,
      rejected: j['r'] == 1,
      error: j['e'] as String?,
    );
  }
}

/// Der gespeicherte Stand: wartende Änderungen und ein kleiner Zwischenspeicher (z. B. Listen, damit man offline Aufgaben anlegen kann).
class OfflineState {
  OfflineState({List<OfflineOp>? ops, Map<String, dynamic>? cache, this.nextId = 1}) : ops = ops ?? [], cache = cache ?? {};

  final List<OfflineOp> ops;
  final Map<String, dynamic> cache;
  int nextId;

  Map<String, dynamic> toJson() => {'v': 1, 'ops': [for (final o in ops) o.toJson()], 'cache': cache, 'n': nextId};

  static OfflineState fromJson(Map<String, dynamic> j) => OfflineState(
    ops: [for (final x in (j['ops'] as List? ?? const [])) ?OfflineOp.fromJson(x)],
    cache: Map<String, dynamic>.from((j['cache'] as Map?) ?? const {}),
    nextId: (j['n'] as int?) ?? 1,
  );
}

abstract class OfflineStore {
  Future<OfflineState> load();
  Future<void> save(OfflineState s);
}

class MemoryOfflineStore implements OfflineStore {
  String? data;

  @override
  Future<OfflineState> load() async => data == null ? OfflineState() : OfflineState.fromJson(jsonDecode(data!) as Map<String, dynamic>);

  @override
  Future<void> save(OfflineState s) async => data = jsonEncode(s.toJson());
}

/// Liegt im App-Ordner (nicht in Nextcloud) und ist verschlüsselt, sobald die Feder-Verschlüsselung aktiv ist.
class FileOfflineStore implements OfflineStore {
  FileOfflineStore({this.directory, this.fileName = 'offline_queue.fdl'});

  final Directory? directory;
  final String fileName;

  Future<File> _file() async {
    final dir = directory ?? await getApplicationSupportDirectory();
    return File('${dir.path}/$fileName');
  }

  @override
  Future<OfflineState> load() async {
    final f = await _file();
    if (!await f.exists()) return OfflineState();
    var bytes = await f.readAsBytes();
    if (LocalCrypto.isEncrypted(bytes)) {
      await LocalCrypto.ensureReady();
      // Gesperrt: lieber nichts anzeigen und nichts überschreiben als wartende Änderungen zu verlieren.
      if (!LocalCrypto.isActive) throw const _Locked();
      bytes = await LocalCrypto.decrypt(bytes);
    }
    return OfflineState.fromJson(jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>);
  }

  @override
  Future<void> save(OfflineState s) async {
    final f = await _file();
    await f.parent.create(recursive: true);
    Uint8List bytes = Uint8List.fromList(utf8.encode(jsonEncode(s.toJson())));
    await LocalCrypto.ensureReady();
    if (LocalCrypto.isActive) bytes = await LocalCrypto.encrypt(bytes);
    final tmp = File('${f.path}.tmp');
    await tmp.writeAsBytes(bytes, flush: true);
    await tmp.rename(f.path);
  }
}

class _Locked implements Exception {
  const _Locked();
  @override
  String toString() => 'Feder ist gesperrt.';
}

/// Führt eine wartende Änderung auf dem Server aus. Wirft bei Netzproblemen einen Netzfehler (bleibt dann in der Warteschlange),
/// bei einer Ablehnung durch den Server jeden anderen Fehler (die Änderung wird als abgelehnt markiert).
typedef OfflineHandler = Future<void> Function(OfflineOp op);

/// Gemeinsame Warteschlange: Änderungen werden lokal vorgemerkt, sofort angezeigt (Overlay) und bei Netz der Reihe nach übertragen.
class OfflineQueue {
  OfflineQueue(this.store);

  /// Die App-weite Warteschlange. Tests setzen einen eigenen Speicher.
  static OfflineQueue instance = OfflineQueue(FileOfflineStore());

  final OfflineStore store;
  final Map<String, OfflineHandler> handlers = {};
  final ValueNotifierLike changed = ValueNotifierLike();
  Future<void> _chain = Future.value();
  bool _flushing = false;

  /// Liest jedes Mal frisch aus dem Speicher: Der Hintergrund-Prozess (Benachrichtigung „Erledigt“) schreibt in dieselbe Datei.
  Future<OfflineState> _load() => store.load();

  /// Reiht Zugriffe hintereinander, damit sich Schreibvorgänge nicht überholen.
  Future<T> _serial<T>(Future<T> Function() f) {
    final c = Completer<T>();
    _chain = _chain.then((_) async {
      try {
        c.complete(await f());
      } on Object catch (e, st) {
        c.completeError(e, st);
      }
    });
    return c.future;
  }

  Future<List<OfflineOp>> ops({String? prefix}) async {
    final s = await _load();
    return [for (final o in s.ops) if (prefix == null || o.kind.startsWith(prefix)) o];
  }

  Future<int> waiting({String? prefix}) async => (await ops(prefix: prefix)).where((o) => !o.rejected).length;

  Future<OfflineOp> enqueue(String kind, Map<String, dynamic> data) => _serial(() async {
    final s = await _load();
    final op = OfflineOp(id: s.nextId++, kind: kind, data: data, created: DateTime.now().millisecondsSinceEpoch);
    s.ops.add(op);
    await store.save(s);
    changed.bump();
    return op;
  });

  /// Entfernt Änderungen, die `test` trifft (z. B. „Erledigt“ wird sofort wieder rückgängig gemacht).
  Future<void> removeWhere(bool Function(OfflineOp) test) => _serial(() async {
    final s = await _load();
    final before = s.ops.length;
    s.ops.removeWhere(test);
    if (s.ops.length != before) {
      await store.save(s);
      changed.bump();
    }
  });

  Future<void> discard(int id) => removeWhere((o) => o.id == id);

  /// Gibt eine abgelehnte Änderung für einen neuen Versuch frei.
  Future<void> retry(int id) => _serial(() async {
    final s = await _load();
    for (final o in s.ops) {
      if (o.id == id) {
        o.rejected = false;
        o.error = null;
      }
    }
    await store.save(s);
    changed.bump();
  });

  Future<T?> cacheGet<T>(String key) async => (await _load()).cache[key] as T?;

  /// Schlüssel des Zwischenspeichers, die mit [prefix] beginnen.
  Future<List<String>> cacheKeys(String prefix) async => [for (final k in (await _load()).cache.keys) if (k.startsWith(prefix)) k];

  Future<void> cachePut(String key, Object? value) => _serial(() async {
    final s = await _load();
    s.cache[key] = value;
    await store.save(s);
  });

  /// Überträgt wartende Änderungen der Reihe nach. Bei Netzproblem wird abgebrochen (die Rest bleibt wartend),
  /// bei einer Ablehnung wird die Änderung als abgelehnt markiert und die nächste versucht.
  /// Liefert die Zahl der übertragenen Änderungen.
  Future<int> flush({String? prefix}) async {
    if (_flushing) return 0;
    _flushing = true;
    var done = 0;
    try {
      final s = await _load();
      for (final op in [for (final o in s.ops) if (!o.rejected && (prefix == null || o.kind.startsWith(prefix))) o]) {
        final h = handlers[op.kind.split('.').first];
        if (h == null) continue;
        try {
          await h(op);
          NetErrors.markOnline();
          await removeWhere((o) => o.id == op.id);
          done++;
        } on Object catch (e) {
          if (NetErrors.isOffline(e)) break;
          await _serial(() async {
            final fresh = await _load();
            for (final o in fresh.ops) {
              if (o.id == op.id) {
                o.tries++;
                o.rejected = true;
                o.error = '$e';
              }
            }
            await store.save(fresh);
            changed.bump();
          });
        }
      }
    } on Object {
      // Gesperrt oder Speicherfehler: nichts tun, später wieder.
    } finally {
      _flushing = false;
    }
    return done;
  }
}

/// Kleiner Beobachter ohne Flutter-Abhängigkeit (die Oberfläche hört mit `addListener`).
class ValueNotifierLike {
  final List<void Function()> _l = [];
  void addListener(void Function() f) => _l.add(f);
  void removeListener(void Function() f) => _l.remove(f);
  void bump() {
    for (final f in List.of(_l)) {
      f();
    }
  }
}
