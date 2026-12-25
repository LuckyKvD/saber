import 'package:logging/logging.dart';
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

  /// Wie viele Tage nachgelesen werden: beim ersten Mal 30, sonst seit dem letzten eigenen Wert.
  static int daysToRead(MoveRepo repo, String device, DateTime now) {
    var newest = '';
    for (final k in repo.state.withPrefix('day/').keys) {
      final p = k.split('/');
      if (p.length == 4 && p[2] == device && p[0].compareTo(newest) > 0) newest = p[0];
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
      if (!force && _last != null && now.difference(_last!) < const Duration(minutes: 15)) return false;
      final device = repo.device();
      final r = await source(force ? 30 : daysToRead(repo, device, now));
      if (r == null || r['state'] != 'ok') return false;
      _last = now;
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
      await pushRanking(repo, now);
      return true;
    } on Object {
      _log.warning('Health Connect konnte nicht gelesen werden');
      return false;
    }
  }

  /// Das Schritte-Widget zählt dieselbe Quelle wie „Bewegung“ (nie die Summe).
  static Future<void> pushRanking(MoveRepo repo, DateTime now) async {
    final device = repo.device();
    final health = MoveHealth(repo.state);
    final own = [for (final s in health.sources(MoveGroup.steps)) if (s.device == device) s];
    if (health.configured(MoveGroup.steps).isEmpty) {
      num today(MoveSource s) => s.lastDay == moveDateKey(now) && s.lastValue is num ? s.lastValue! as num : 0;
      own.sort((a, b) => today(b).compareTo(today(a)));
    }
    if (own.isNotEmpty) await rank([for (final s in own) s.app]);
  }
}
