import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:path_provider/path_provider.dart';
import 'package:saber/data/ablage/ablage_backend.dart';
import 'package:saber/data/archive/archive_catalog.dart';
import 'package:saber/data/archive/archive_files.dart';
import 'package:saber/data/archive/archive_keys.dart';
import 'package:saber/data/archive/archive_platform.dart';
import 'package:saber/data/archive/archive_vault.dart';

/// Der Zustand „offen oder gesperrt“ des Archivs. Beim Sperren werden Schlüssel
/// und Katalog geschlossen und offene Dokumente vergessen. Nur ein laufender
/// Import darf seinen Schlüssel bis zum Ende behalten.
class ArchiveSession extends ChangeNotifier with WidgetsBindingObserver {
  ArchiveSession(this.vault, {ArchiveFiles Function(ArchiveConfig config)? filesFor}) : _filesFor = filesFor ?? ((c) => safFiles(c.tree));

  static ArchiveSession? _instance;

  static Future<ArchiveSession> instance() async {
    final i = _instance;
    if (i != null) return i;
    final dir = Directory('${(await getApplicationSupportDirectory()).path}/archive');
    final s = ArchiveSession(ArchiveVault(dir, const AndroidArchiveKeystore()));
    WidgetsBinding.instance.addObserver(s);
    return _instance ??= s;
  }

  static ArchiveFiles safFiles(String tree) => ArchiveFiles((sub) => safFolder(tree, sub));

  static AblageBackend safFolder(String tree, String sub) =>
      SafBackend(tree, sub: sub.isEmpty ? ArchiveFiles.rootName : '${ArchiveFiles.rootName}/$sub');

  final ArchiveVault vault;
  final ArchiveFiles Function(ArchiveConfig) _filesFor;

  Uint8List? _key;
  ArchiveCatalog? _catalog;
  ArchiveFiles? _files;
  var _open = false;
  var _jobs = 0;
  var _suspended = 0;
  Timer? _idle;
  var _lastUse = DateTime.now();
  final _readers = <ArchiveReader>{};

  bool get unlocked => _open;
  Uint8List get key => _open ? _key! : (throw const ArchiveLocked('Gesperrt.'));
  ArchiveCatalog get catalog => _catalog!;
  ArchiveFiles get files => _files!;
  bool get importing => _jobs > 0;

  /// Nach erfolgreicher PIN (oder Einrichtung, Wiederherstellung).
  Future<void> unlock(Uint8List key) async {
    final config = vault.config!;
    if (_catalog == null) {
      _key = key;
      _catalog = ArchiveCatalog.open(vault.catalogPath, await ArchiveKeys.catalogKey(key));
      _files = _filesFor(config);
    }
    _open = true;
    touch();
    notifyListeners();
  }

  void lock() {
    if (!_open) return;
    _open = false;
    _idle?.cancel();
    for (final r in _readers) {
      r.close();
    }
    _readers.clear();
    _release();
    notifyListeners();
  }

  void _release() {
    if (_open || _jobs > 0) return;
    _catalog?.close();
    _catalog = null;
    _files = null;
    _key?.fillRange(0, _key!.length, 0);
    _key = null;
  }

  Future<ArchiveReader> openReader(ArchiveDoc doc) async {
    final r = await files.open(Uint8List.fromList(key), doc.blob, doc.size);
    _readers.add(r);
    return r;
  }

  void closeReader(ArchiveReader r) {
    r.close();
    _readers.remove(r);
  }

  /// Arbeit, die auch nach dem Sperren zu Ende laufen darf (Import).
  Future<T> runJob<T>(Future<T> Function(ArchiveCatalog catalog, ArchiveFiles files, Uint8List key) job) async {
    final k = key;
    _jobs++;
    try {
      return await job(catalog, files, k);
    } finally {
      _jobs--;
      _release();
      notifyListeners();
    }
  }

  /// Ordner-/Dateiauswahl und Fingerabdruck-Abfrage zählen nicht als „Feder
  /// verlassen“.
  Future<T> external<T>(Future<T> Function() action) async {
    _suspended++;
    final start = DateTime.now();
    try {
      return await action();
    } finally {
      _suspended--;
      // Sehr lange weg (z. B. Bildschirm aus während der Auswahl): sperren.
      if (DateTime.now().difference(start) > const Duration(minutes: 10)) {
        lock();
      } else {
        touch();
      }
    }
  }

  /// Bedienung im Archiv: Zeit bis zum Sperren beginnt neu.
  void touch() {
    _lastUse = DateTime.now();
    if (!_open) return;
    _idle?.cancel();
    final s = vault.config?.lockAfter ?? 0;
    if (s > 0) _idle = Timer(Duration(seconds: s), lock);
  }

  /// Sekunden seit der letzten Bedienung.
  int get idleSeconds => DateTime.now().difference(_lastUse).inSeconds;

  AppLifecycleState? _last;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Nur beim Weggehen sperren (inaktiv → verborgen). Auf dem Rückweg meldet
    // Flutter dieselben Zwischenzustände noch einmal, auch nach einer Dateiauswahl.
    final leaving = state == AppLifecycleState.hidden && _last != AppLifecycleState.paused;
    _last = state;
    if (_suspended > 0) return;
    if (leaving) lock();
    final after = vault.config?.lockAfter ?? 0;
    if (state == AppLifecycleState.resumed && after > 0 && idleSeconds > after) lock();
  }
}
