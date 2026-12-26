import 'package:saber/data/health_steps.dart';
import 'package:saber/data/move/health_goals.dart';
import 'package:saber/data/move/move_config.dart';
import 'package:saber/data/move/move_health.dart';
import 'package:saber/data/move/move_service.dart';

/// Werte aus „Bewegung“ für Kopfzeile und Widget, damit überall dieselbe Zahl steht.
class MoveToday {
  const MoveToday({this.steps, this.weight, this.fat, this.temp, this.goals = const []});
  final int? steps;
  final double? weight, fat, temp;
  final List<GoalProgress> goals;
}

/// In Tests ersetzbar.
Future<MoveToday> Function(DateTime now) moveToday = _read;

Future<MoveToday> _read(DateTime now) async {
  if (!MoveService.started) return const MoveToday();
  try {
    final repo = MoveService.repo;
    if (!repo.loaded) await repo.load();
    if (!repo.state.hasSetup) return const MoveToday();
    final h = MoveHealth(repo.state);
    return MoveToday(steps: h.stepsOn(now), weight: (h.latest('weight', now) as num?)?.toDouble(), fat: (h.latest('fat', now) as num?)?.toDouble(), temp: (h.latest('temp', now, within: 2) as num?)?.toDouble(), goals: healthProgress(repo.state, now));
  } on Object {
    return const MoveToday();
  }
}

/// Der Stand mit der Schrittzahl aus der gewählten Quelle (falls „Bewegung“ eine kennt).
StepsStatus moveApply(StepsStatus s, MoveToday today) {
  final steps = today.steps;
  return steps == null || s.state != 'ok' ? s : s.withTotal(steps);
}

String moveKg(double v) => '${v.toStringAsFixed(1).replaceAll('.', ',')} kg';
String movePercent(double v) => '${v.toStringAsFixed(1).replaceAll('.', ',')} %';
