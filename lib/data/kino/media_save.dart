import 'package:saber/data/net/net_policy.dart';
import 'package:saber/data/data_saver.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:saber/data/kino/kino_library.dart';
import 'package:saber/data/kino/media_save_plan.dart';
import 'package:saber/data/kino/mediathek.dart';
import 'package:saber/data/prefs.dart';

/// Ein Eintrag der Speicher-Liste („Medien speichern“).
class MediaSaveEntry {
  MediaSaveEntry({required this.id, required this.title, required this.url, required this.name, this.sub = '', this.doc, this.state = 'waiting', this.done = 0, this.total = -1, this.message = ''});

  final String id, title, url, name, sub;
  String? doc;

  /// waiting, running, paused, done, error, cancelled, interrupted (App/Dienst wurde beendet, fortsetzbar)
  String state;
  int done, total;
  String message;

  bool get active => state == 'waiting' || state == 'running' || state == 'paused';
  double? get fraction => total > 0 ? (done / total).clamp(0.0, 1.0) : null;

  Map<String, dynamic> toJson() => {'i': id, 't': title, 'u': url, 'n': name, 'b': sub, 'd': doc, 's': state, 'p': done, 'z': total, 'm': message};

  static MediaSaveEntry? fromJson(Object? j) {
    if (j is! Map || j['i'] is! String || j['u'] is! String || j['n'] is! String) return null;
    return MediaSaveEntry(
      id: j['i'] as String,
      title: (j['t'] as String?) ?? '',
      url: j['u'] as String,
      name: j['n'] as String,
      sub: (j['b'] as String?) ?? '',
      doc: j['d'] as String?,
      state: (j['s'] as String?) ?? 'interrupted',
      done: ((j['p'] as num?) ?? 0).toInt(),
      total: ((j['z'] as num?) ?? -1).toInt(),
      message: (j['m'] as String?) ?? '',
    );
  }
}

/// Speichert Beiträge in einen Unterordner der Bibliothek (Hintergrunddienst in Kotlin, mit Fortsetzen).
/// Netz: richtet sich nach „Mobile Daten erlaubt“ und „Auch im Roaming“ aus den Einstellungen.
class MediaSave extends ChangeNotifier {
  MediaSave._();
  static final instance = MediaSave._();

  static const _ch = MethodChannel('de.luckykvd.feder/mediasave');

  /// In Tests austauschbar.
  @visibleForTesting
  static Future<Object?> Function(String method, Map<String, Object?> args) invoke = (m, a) => _ch.invokeMethod<Object?>(m, a);
  @visibleForTesting
  static Future<String> Function() loadStore = _read;
  @visibleForTesting
  static Future<void> Function(String) saveStore = _write;
  @visibleForTesting
  static bool Function() mobileAllowed = () => stows.syncMobileData.value;
  @visibleForTesting
  static bool Function() roamingAllowed = () {
    final i = NetPolicy.current();
    if (!stows.roamingEuOnly.value) return stows.syncRoaming.value;
    return NetPolicy.released || i.countries.contains(i.country);
  };

  List<MediaSaveEntry> entries = [];
  Timer? _poll;
  var _loaded = false;

  static Future<File> _file() async => File('${(await getApplicationSupportDirectory()).path}/media_save.json');
  static Future<String> _read() async {
    final f = await _file();
    return f.existsSync() ? f.readAsString() : '';
  }

  static Future<void> _write(String s) async => (await _file()).writeAsString(s);

  /// Beste Adresse, die eine einzelne Datei ist (Playlisten `.m3u8` gehen noch nicht); sonst null.
  static String? urlFor(MediathekItem i) {
    for (final u in [i.urlHd, i.url, i.urlLow]) {
      final s = MediathekItem.secure(u);
      if (s.startsWith('https://') && !s.toLowerCase().contains('.m3u8')) return s;
    }
    return null;
  }

  MediaSaveEntry? entryFor(String id) {
    for (final e in entries) {
      if (e.id == id) return e;
    }
    return null;
  }

  Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final raw = await loadStore();
      if (raw.isNotEmpty) {
        entries = [for (final e in jsonDecode(raw) as List) ?MediaSaveEntry.fromJson(e)];
      }
    } on Object {
      entries = [];
    }
    await _sync();
    notifyListeners();
  }

  Future<void> _persist() async {
    try {
      await saveStore(jsonEncode([for (final e in entries) e.toJson()]));
    } on Object {
      // Liste geht nur für den Neustart verloren; das Speichern selbst läuft weiter.
    }
  }

  /// Startet das Speichern; Rückgabe: Fehlertext oder null.
  Future<String?> save(MediathekItem item, MediaSavePlan plan) async {
    await load();
    final jobId = 'ms-${item.id}';
    final hold = NetPolicy.isAllowedOnce(jobId) ? null : (DataSaver.blockMessage('Das Speichern') ?? await NetPolicy.gate('Das Speichern', jobId: jobId));
    if (hold != null) {
      NetJobs.add(NetJob(id: jobId, title: 'Speichern: ${item.title}', wait: NetPolicy.darfJetztUebertragen(background: false).wait ?? NetWait.wifi, retry: () async => await save(item, plan)));
      return hold;
    }
    NetJobs.remove(jobId);
    final root = KinoLibrary.instance.rootUri;
    if (root == null) return 'Erst in „Kino“ einen Bibliotheksordner wählen.';
    final url = urlFor(item);
    if (url == null) return 'Dieser Beitrag liegt nur als Datenstrom vor; das geht noch nicht.';
    final old = entryFor(item.id);
    if (old != null && (old.active || old.state == 'done')) return null;
    entries.removeWhere((e) => e.id == item.id);
    final e = MediaSaveEntry(id: item.id, title: item.title, url: url, name: plan.name, sub: plan.sub);
    entries.insert(0, e);
    return _start(e);
  }

  /// Unterbrochenen oder fehlgeschlagenen Eintrag erneut starten (setzt in der Datei fort).
  Future<String?> resume(String id) async {
    final e = entryFor(id);
    if (e == null) return null;
    final hold = DataSaver.blockMessage('Das Speichern') ?? await NetPolicy.gate('Das Speichern');
    if (hold != null) return hold;
    if (KinoLibrary.instance.rootUri == null) return 'Bibliotheksordner fehlt.';
    return _start(e);
  }

  Future<String?> _start(MediaSaveEntry e) async {
    final root = KinoLibrary.instance.rootUri!;
    try {
      await invoke('start', {
        'id': e.id,
        'title': e.title,
        'url': e.url,
        'tree': root,
        'sub': e.sub,
        'name': e.name,
        'mobile': mobileAllowed(),
        'roaming': roamingAllowed(),
        'doc': e.doc,
      });
    } on Object catch (x) {
      e.state = 'error';
      e.message = '$x';
      await _persist();
      notifyListeners();
      return 'Start nicht möglich: $x';
    }
    e.state = 'waiting';
    e.message = '';
    await _persist();
    _watch();
    notifyListeners();
    return null;
  }

  Future<void> cancel(String id) async {
    try {
      await invoke('cancel', {'id': id});
    } on Object {
      // nichts laufend
    }
    final e = entryFor(id);
    if (e != null && !e.active) {
      entries.remove(e);
      await _persist();
      notifyListeners();
    }
  }

  /// Fertige und abgebrochene Einträge aus der Liste nehmen (die Dateien bleiben).
  Future<void> clearFinished() async {
    entries.removeWhere((e) => !e.active);
    await _persist();
    notifyListeners();
  }

  void _watch() {
    _poll ??= Timer.periodic(const Duration(seconds: 2), (_) => unawaited(_tick()));
  }

  Future<void> _tick() async {
    await _sync();
    if (!entries.any((e) => e.active)) {
      _poll?.cancel();
      _poll = null;
    }
  }

  /// Zustand vom Dienst holen und die Netz-Einstellungen weitergeben.
  Future<void> _sync() async {
    List<Object?> st;
    try {
      st = (await invoke('status', const {})) as List<Object?>? ?? const [];
      if (entries.any((e) => e.active)) {
        await invoke('policy', {'mobile': mobileAllowed(), 'roaming': roamingAllowed()});
      }
    } on Object {
      return;
    }
    final byId = <String, Map<Object?, Object?>>{
      for (final m in st)
        if (m is Map && m['id'] is String) m['id']! as String: m,
    };
    var finished = false;
    for (final e in entries) {
      final m = byId[e.id];
      if (m == null) {
        // Dienst kennt den Auftrag nicht mehr (App oder Dienst beendet): fortsetzbar
        if (e.active) e.state = 'interrupted';
        continue;
      }
      final was = e.state;
      e.state = (m['state'] as String?) ?? e.state;
      e.done = ((m['done'] as num?) ?? e.done).toInt();
      e.total = ((m['total'] as num?) ?? e.total).toInt();
      e.message = (m['message'] as String?) ?? '';
      e.doc = (m['doc'] as String?) ?? e.doc;
      if (was != 'done' && e.state == 'done') finished = true;
    }
    await _persist();
    notifyListeners();
    if (finished) unawaited(KinoLibrary.instance.rescan());
  }
}
