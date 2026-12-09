import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:saber/data/prefs.dart';

enum DownloadState { running, done, failed }

/// Ein Eintrag der Downloadliste des Browsers.
class DownloadItem {
  DownloadItem({required this.id, required this.name, required this.url, required this.time});

  final int id;
  final String name;
  final String url;
  final DateTime time;
  DownloadState state = DownloadState.running;
  int got = 0;
  int? total;

  /// Speicherort (Dateipfad oder Adresse, wie der Dateiauswahldialog ihn lieferte).
  String path = '';
  String error = '';

  bool get isPdf => name.toLowerCase().endsWith('.pdf');

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'url': url,
    'time': time.millisecondsSinceEpoch,
    'state': state.name,
    'size': total ?? got,
    'path': path,
    'error': error,
  };

  static DownloadItem? fromJson(Object? j) {
    if (j is! Map) return null;
    try {
      final i = DownloadItem(
        id: j['id'] as int,
        name: j['name'] as String,
        url: j['url'] as String,
        time: DateTime.fromMillisecondsSinceEpoch(j['time'] as int),
      );
      final s = DownloadState.values.asNameMap()[j['state']] ?? DownloadState.failed;
      i.state = s == DownloadState.running ? DownloadState.failed : s;
      if (s == DownloadState.running) i.error = 'Abgebrochen (App beendet).';
      i.got = (j['size'] as int?) ?? 0;
      i.path = (j['path'] as String?) ?? '';
      if (i.error.isEmpty) i.error = (j['error'] as String?) ?? '';
      return i;
    } catch (_) {
      return null;
    }
  }
}

/// Liste der laufenden und abgeschlossenen Browser-Downloads (bleibt über App-Starts erhalten).
class DownloadLog extends ChangeNotifier {
  DownloadLog._();
  DownloadLog.test();

  static final instance = DownloadLog._();
  static const maxItems = 50;

  final items = <DownloadItem>[];
  bool _loaded = false;
  int _lastNotify = 0;

  void ensureLoaded() {
    if (_loaded) return;
    _loaded = true;
    try {
      final raw = jsonDecode(stows.browserDownloadLog.value);
      if (raw is List) {
        for (final e in raw) {
          final i = DownloadItem.fromJson(e);
          if (i != null) items.add(i);
        }
      }
    } catch (_) {}
  }

  int get running => items.where((i) => i.state == DownloadState.running).length;

  DownloadItem start(String name, String url) {
    ensureLoaded();
    final i = DownloadItem(id: DateTime.now().microsecondsSinceEpoch, name: name, url: url, time: DateTime.now());
    items.insert(0, i);
    while (items.length > maxItems) {
      items.removeLast();
    }
    notifyListeners();
    return i;
  }

  /// Fortschritt melden; höchstens etwa fünfmal pro Sekunde neu zeichnen.
  void progress(DownloadItem i, int got, int? total) {
    i.got = got;
    i.total = total;
    final now = DateTime.now().millisecondsSinceEpoch;
    if (now - _lastNotify >= 200) {
      _lastNotify = now;
      notifyListeners();
    }
  }

  void finish(DownloadItem i, String path) {
    i.state = DownloadState.done;
    i.path = path;
    i.error = '';
    _save();
    notifyListeners();
  }

  void fail(DownloadItem i, String message) {
    i.state = DownloadState.failed;
    i.error = message;
    _save();
    notifyListeners();
  }

  void remove(DownloadItem i) {
    items.remove(i);
    _save();
    notifyListeners();
  }

  void clearFinished() {
    items.removeWhere((i) => i.state != DownloadState.running);
    _save();
    notifyListeners();
  }

  void _save() {
    try {
      stows.browserDownloadLog.value = jsonEncode([
        for (final i in items.where((i) => i.state != DownloadState.running)) i.toJson(),
      ]);
    } catch (_) {}
  }
}
