import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:saber/data/archive/archive_files.dart';
import 'package:saber/data/archive/archive_keys.dart';
import 'package:saber/data/crypto/feder_crypto.dart';

/// Verschlusskasten des Geräts (Android-Schlüsselspeicher + Fingerabdruck).
abstract class ArchiveKeystore {
  /// Verschließt [plain]; fragt den Fingerabdruck ab.
  Future<Uint8List> seal(Uint8List plain);

  /// Öffnet; fragt den Fingerabdruck ab. Wirft [KeystoreInvalidated], wenn der
  /// Schlüssel nicht mehr gilt (z. B. neuer Fingerabdruck im Gerät).
  Future<Uint8List> open(Uint8List sealed);
}

class KeystoreInvalidated implements Exception {
  const KeystoreInvalidated();
}

/// Abbruch der Fingerabdruck-Abfrage durch den Nutzer oder Android.
class KeystoreCancelled implements Exception {
  const KeystoreCancelled([this.message = 'Abgebrochen.']);
  final String message;
  @override
  String toString() => message;
}

/// Einstellungen des Archivs. Liegt nur im internen App-Speicher, nicht bei den
/// übrigen Einstellungen, damit weder Abgleich noch Sicherungen sie sehen.
class ArchiveConfig {
  const ArchiveConfig({
    required this.tree,
    required this.treeName,
    required this.sealed,
    required this.salt,
    required this.recovery,
    this.kdf = const KdfParams(),
    this.throttle = const PinThrottle(),
    this.lockAfter = 300,
    this.namesInSearch = true,
  });

  final String tree;
  final String treeName;

  /// PIN-Hülle, vom Schlüsselspeicher verschlossen.
  final Uint8List sealed;
  final Uint8List salt;

  /// Wiederherstellungs-Hülle.
  final Uint8List recovery;
  final KdfParams kdf;
  final PinThrottle throttle;

  /// Sekunden ohne Bedienung bis zum Sperren; 0 = bei jedem Öffnen neu.
  final int lockAfter;

  /// Dateinamen in der Gesamtsuche zeigen, auch wenn gesperrt.
  final bool namesInSearch;

  ArchiveConfig copyWith({Uint8List? sealed, Uint8List? salt, Uint8List? recovery, PinThrottle? throttle, int? lockAfter, bool? namesInSearch}) => ArchiveConfig(
    tree: tree,
    treeName: treeName,
    sealed: sealed ?? this.sealed,
    salt: salt ?? this.salt,
    recovery: recovery ?? this.recovery,
    kdf: kdf,
    throttle: throttle ?? this.throttle,
    lockAfter: lockAfter ?? this.lockAfter,
    namesInSearch: namesInSearch ?? this.namesInSearch,
  );

  Map<String, Object?> toJson() => {
    'v': 1,
    'tree': tree,
    'treeName': treeName,
    'sealed': base64.encode(sealed),
    'salt': base64.encode(salt),
    'rec': base64.encode(recovery),
    'm': kdf.memoryKiB,
    't': kdf.iterations,
    'p': kdf.parallelism,
    'fail': throttle.failures,
    'until': throttle.lockedUntil,
    'lockAfter': lockAfter,
    'names': namesInSearch,
  };

  static ArchiveConfig fromJson(Map<String, dynamic> j) => ArchiveConfig(
    tree: j['tree'] as String,
    treeName: (j['treeName'] as String?) ?? '',
    sealed: base64.decode(j['sealed'] as String),
    salt: base64.decode(j['salt'] as String),
    recovery: base64.decode(j['rec'] as String),
    kdf: KdfParams(memoryKiB: j['m'] as int, iterations: j['t'] as int, parallelism: j['p'] as int),
    throttle: PinThrottle(failures: j['fail'] as int, lockedUntil: j['until'] as int),
    lockAfter: j['lockAfter'] as int,
    namesInSearch: (j['names'] as bool?) ?? true,
  );
}

class ArchiveLocked implements Exception {
  const ArchiveLocked(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Einrichten, Öffnen und Retten des Archiv-Schlüssels.
class ArchiveVault {
  ArchiveVault(this.dir, this.keystore, {DateTime Function()? clock}) : _clock = clock ?? DateTime.now;

  /// Interner Ordner des Archivs (Einstellungen und Katalog).
  final Directory dir;
  final ArchiveKeystore keystore;
  final DateTime Function() _clock;

  File get _file => File('${dir.path}/config.json');
  String get catalogPath => '${dir.path}/catalog.db';

  ArchiveConfig? get config {
    if (!_file.existsSync()) return null;
    return ArchiveConfig.fromJson(jsonDecode(_file.readAsStringSync()) as Map<String, dynamic>);
  }

  void save(ArchiveConfig c) {
    dir.createSync(recursive: true);
    final tmp = File('${_file.path}.tmp')..writeAsStringSync(jsonEncode(c.toJson()), flush: true);
    tmp.renameSync(_file.path);
  }

  int get _now => _clock().millisecondsSinceEpoch;

  /// Neues Archiv. Erst aufrufen, wenn der Wiederherstellungsschlüssel
  /// ([recoveryBytes]) vom Nutzer bestätigt ist. Gibt den Archiv-Schlüssel zurück.
  Future<Uint8List> create({
    required String tree,
    required String treeName,
    required String pin,
    required Uint8List recoveryBytes,
    required ArchiveFiles files,
    KdfParams kdf = const KdfParams(),
    Uint8List? existingKey,
  }) async {
    if (config != null) throw StateError('Es gibt schon ein Archiv.');
    final problem = ArchiveKeys.pinProblem(pin);
    if (problem != null) throw ArchiveLocked(problem);
    final key = existingKey ?? ArchiveKeys.randomBytes(32);
    final salt = ArchiveKeys.randomBytes(16);
    final sealed = await keystore.seal(await ArchiveKeys.wrapWithPin(key, pin, salt, kdf));
    final recovery = await ArchiveKeys.wrapWithRecovery(key, recoveryBytes);
    await files.writeKeyFile(recovery);
    // Ein liegen gebliebener Katalog gehört zu einem anderen Schlüssel.
    for (final suffix in const ['', '-wal', '-shm']) {
      final f = File('$catalogPath$suffix');
      if (f.existsSync()) f.renameSync('${f.path}.alt-$_now');
    }
    save(ArchiveConfig(tree: tree, treeName: treeName, sealed: sealed, salt: salt, recovery: recovery, kdf: kdf));
    return key;
  }

  ArchiveConfig get _cfg => config ?? (throw StateError('Kein Archiv eingerichtet.'));

  /// Schritt 1: Fingerabdruck. Liefert die PIN-Hülle (ohne PIN wertlos).
  Future<Uint8List> openWithFingerprint() async {
    final c = _cfg;
    if (c.throttle.exhausted) throw const ArchiveLocked('Zu viele falsche PINs. Jetzt hilft nur der Wiederherstellungsschlüssel.');
    return keystore.open(c.sealed);
  }

  /// Schritt 2: PIN. Gibt den Archiv-Schlüssel zurück.
  Future<Uint8List> openWithPin(Uint8List pinWrapped, String pin) async {
    var c = _cfg;
    if (c.throttle.exhausted) throw const ArchiveLocked('Zu viele falsche PINs. Jetzt hilft nur der Wiederherstellungsschlüssel.');
    final wait = c.throttle.waitSeconds(_now);
    if (wait > 0) throw ArchiveLocked('Bitte noch ${_waitText(wait)} warten.');
    final key = await ArchiveKeys.unwrapWithPin(pinWrapped, pin, c.salt, c.kdf);
    if (key != null) {
      if (c.throttle.failures != 0) save(c.copyWith(throttle: const PinThrottle()));
      return key;
    }
    final t = c.throttle.failed(_now);
    save(c.copyWith(throttle: t));
    if (t.exhausted) throw const ArchiveLocked('Zu viele falsche PINs. Jetzt hilft nur der Wiederherstellungsschlüssel.');
    final w = t.waitSeconds(_now);
    final left = PinThrottle.maxFailures - t.failures;
    throw ArchiveLocked('Falsche PIN. Noch $left ${left == 1 ? 'Versuch' : 'Versuche'}${w > 0 ? ', nächster in ${_waitText(w)}' : ''}.');
  }

  static String _waitText(int s) => s >= 60 ? '${(s / 60).ceil()} Minuten' : '$s Sekunden';

  /// Vergessene PIN, neuer Fingerabdruck: Wiederherstellungsschlüssel + neue PIN.
  Future<Uint8List> recover(String recoveryKey, String newPin) async {
    final c = _cfg;
    final key = await ArchiveKeys.unwrapWithRecovery(c.recovery, recoveryKey);
    if (key == null) throw const ArchiveLocked('Der Wiederherstellungsschlüssel passt nicht.');
    await changePin(key, newPin);
    return key;
  }

  /// Neue PIN; die Dokumente werden nicht neu verschlüsselt.
  Future<void> changePin(Uint8List key, String newPin) async {
    final problem = ArchiveKeys.pinProblem(newPin);
    if (problem != null) throw ArchiveLocked(problem);
    final c = _cfg;
    final salt = ArchiveKeys.randomBytes(16);
    final sealed = await keystore.seal(await ArchiveKeys.wrapWithPin(key, newPin, salt, c.kdf));
    save(c.copyWith(sealed: sealed, salt: salt, throttle: const PinThrottle()));
  }

  Future<void> renewRecovery(Uint8List key, Uint8List recoveryBytes, ArchiveFiles files) async {
    final recovery = await ArchiveKeys.wrapWithRecovery(key, recoveryBytes);
    await files.writeKeyFile(recovery);
    save(_cfg.copyWith(recovery: recovery));
  }
}
