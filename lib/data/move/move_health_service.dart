import 'dart:convert';
import 'dart:io';

import 'package:logging/logging.dart';
import 'package:path_provider/path_provider.dart';
import 'package:saber/data/health_steps.dart';
import 'package:saber/data/move/move_config.dart';
import 'package:saber/data/move/move_health.dart';
import 'package:saber/data/move/move_repo.dart';

/// Liest die Tageswerte dieses Geräts aus Health Connect in den Bewegungs-Stand. Nur lesen, nie protokollieren.
abstract class MoveHealthService {
  static final _log = Logger('Bewegung');
  static DateTime? _last;
  static Future<bool>? _running;

  /// In Tests ersetzbar.
  static Future<Map<Object?, Object?>?> Function(int days) source = HealthSteps.moveDays;
  static Future<void> Function(List<String> apps) rank = HealthSteps.ranking;
  static Future<Map<Object?, Object?>?> Function(int days, int back) older = HealthSteps.moveDays;

  /// Ordner, den Android nicht sichert; dort legt der Hintergrundlauf ab. `null` = keiner (Tests).
  static Future<Directory?> Function() nativeDir = _nativeDir;

  static Future<Directory?> _nativeDir() async {
    if (!Platform.isAndroid) return null;
    return Directory('${(await getApplicationSupportDirectory()).parent.path}/no_backup');
  }

  /// Wie viele Tage nachgelesen werden: beim ersten Mal 30, sonst seit dem letzten eigenen Wert.
  static int daysToRead(MoveRepo repo, String device, DateTime now) {
    var newest = '';
    for (final k in repo.state.withPrefix('day/').keys) {
      final p = k.split('/');
      if (p.length == 4 && p[2] == device && p[3] != MoveHealth.manual && p[0].compareTo(newest) > 0) newest = p[0];
    }
    final d = DateTime.tryParse(newest);
    if (d == null) return 30;
    return (DateTime(now.year, now.month, now.day).difference(d).inHours / 24).round().clamp(0, 27) + 3;
  }

  static Future<bool> refresh(MoveRepo repo, {bool force = false, DateTime? now}) =>
      _running ??= _refresh(repo, force, now ?? DateTime.now()).whenComplete(() => _running = null);

  static Future<bool> _refresh(MoveRepo repo, bool force, DateTime now) async {
    try {
      if (!repo.loaded) await repo.load();
      if (!repo.state.hasSetup) return false;
      await _importPending(repo);
      if (!force && _last != null && now.difference(_last!) < const Duration(minutes: 1)) return false;
      final device = repo.device();
      final r = await source(force ? 30 : daysToRead(repo, device, now));
      if (r == null || r['state'] != 'ok') return false;
      _last = now;
      await _apply(repo, r);
      await pushRanking(repo, now);
      await writeWidget(repo, now);
      return true;
    } on Object {
      _log.warning('Health Connect konnte nicht gelesen werden');
      return false;
    }
  }

  static Future<void> _apply(MoveRepo repo, Map<Object?, Object?> r) async {
      final device = repo.device();
      final values = <String, Object?>{};
      for (final row in (r['rows'] as List? ?? const [])) {
        if (row is! Map) continue;
        var v = row['v'] as Object?;
        if (v is double) v = double.parse(v.toStringAsFixed(1));
        values[MoveHealth.key('${row['d']}', '${row['t']}', device, '${row['a']}')] = v;
      }
      for (final e in (r['labels'] as Map? ?? const {}).entries) {
        values['applabel/${e.key}'] = '${e.value}';
      }
      await repo.setAll(values);
  }

  /// Übernimmt, was der Android-Hintergrundlauf gelesen hat, und löscht die Datei.
  static Future<bool> importPending(MoveRepo repo) async {
    try {
      if (!repo.loaded) await repo.load();
      return await _importPending(repo);
    } on Object {
      _log.warning('Hintergrundwerte nicht übernommen');
      return false;
    }
  }

  static Future<bool> _importPending(MoveRepo repo) async {
    if (!repo.loaded || !repo.state.hasSetup) return false;
    final dir = await nativeDir();
    if (dir == null) return false;
    final file = File('${dir.path}/health_pending.json');
    if (!file.existsSync()) return false;
    try {
      final r = jsonDecode(await file.readAsString());
      if (r is Map) await _apply(repo, r);
    } on FormatException {
      // unbrauchbar: verwerfen
    }
    await file.delete();
    return true;
  }

  /// Ältere Werte in Monatsschritten nachlesen. Liefert die Zahl der gelesenen Monate.
  static Future<int> backfill(MoveRepo repo, {int months = 12}) async {
    if (!repo.loaded) await repo.load();
    var done = 0;
    for (var i = 0; i < months; i++) {
      final r = await older(30, i * 30);
      if (r == null || r['state'] != 'ok') break;
      await _apply(repo, r);
      done++;
    }
    return done;
  }

  /// Fürs Android-Widget: Ziel und, falls ein anderes Gerät heute die gewählte Quelle ist, dessen Schritte.
  static Future<void> writeWidget(MoveRepo repo, DateTime now) async {
    try {
      final dir = await nativeDir();
      if (dir == null) return;
      final pick = MoveHealth(repo.state).chosen('steps', now);
      final other = pick != null && (pick.device != repo.device() || pick.app == MoveHealth.manual);
      final goal = repo.state.value('health/goal/steps');
      await dir.create(recursive: true);
      await File('${dir.path}/health_widget.txt').writeAsString('${moveDateKey(now)};${other ? (pick.value as num).round() : ''};${goal ?? ''}');
      await HealthSteps.renderWidget();
    } on Object {
      _log.warning('Widget nicht aktualisiert');
    }
  }

  /// Das Schritte-Widget zählt dieselbe Quelle wie „Bewegung“ (nie die Summe).
  static Future<void> pushRanking(MoveRepo repo, DateTime now) async {
    final device = repo.device();
    final health = MoveHealth(repo.state);
    final own = [for (final s in health.sources(MoveGroup.steps)) if (s.device == device && s.app != MoveHealth.manual) s];
    if (health.configured(MoveGroup.steps).isEmpty) {
      num today(MoveSource s) => s.lastDay == moveDateKey(now) && s.lastValue is num ? s.lastValue! as num : 0;
      own.sort((a, b) => today(b).compareTo(today(a)));
    }
    if (own.isNotEmpty) await rank([for (final s in own) s.app]);
  }
}
