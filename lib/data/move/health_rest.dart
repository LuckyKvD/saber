import 'package:saber/data/move/move_config.dart';
import 'package:saber/data/move/health_goals.dart';
import 'package:saber/data/move/move_health.dart';
import 'package:saber/data/move/move_repo.dart';
import 'package:saber/data/move/move_state.dart';

/// Ab so vielen aktiven Tagen in Folge empfiehlt Feder einen Ruhetag.
const restAfterDays = 5;

/// Volle Tage in Folge (bis gestern), an denen das Schrittziel erreicht wurde.
int activeStreak(MoveState state, DateTime now) {
  final goal = HealthGoals.of(state).steps ?? 10000;
  final health = MoveHealth(state);
  var n = 0;
  while (n < 60 && (health.stepsOn(DateTime(now.year, now.month, now.day - n - 1)) ?? 0) >= goal) {
    n++;
  }
  return n;
}

/// Hinweis auf einen Ruhetag oder `null`. Entsteht nur auf dem Gerät.
String? restHint(MoveState state, DateTime now) {
  final n = activeStreak(state, now);
  return n < restAfterDays ? null : 'Ruhetag empfohlen: $n Tage in Folge das Schrittziel erreicht. Heute darfst du Pause machen.';
}

/// Ein Hinweis oder Wunsch, den die KI bei künftigen Vorschlägen beachtet.
typedef HealthWish = ({String id, DateTime at, String text});

const _wishes = 'health/wish/';

List<HealthWish> healthWishes(MoveState state) {
  final out = <HealthWish>[];
  for (final e in state.withPrefix(_wishes).entries) {
    final v = e.value;
    if (v is! Map) continue;
    final at = DateTime.tryParse('${v['at']}');
    if (at != null) out.add((id: e.key, at: at, text: '${v['text']}'));
  }
  return out..sort((a, b) => b.at.compareTo(a.at));
}

Future<void> addHealthWish(MoveRepo repo, String text, DateTime now) =>
    repo.set('$_wishes${now.millisecondsSinceEpoch}', {'at': now.toIso8601String(), 'text': text});

Future<void> removeHealthWish(MoveRepo repo, String id) => repo.set('$_wishes$id', null);

/// Zeilen für die KI: Ruhetag und die Hinweise der letzten 60 Tage (höchstens zehn).
List<String> restAndWishLines(MoveState state, DateTime now) {
  final recent = healthWishes(state).where((w) => now.difference(w.at).inDays <= 60).take(10).toList();
  return [
    if (restHint(state, now) case final hint?) hint,
    if (recent.isNotEmpty)
      'Hinweise und Wünsche der Person (in Vorschlägen berücksichtigen): '
          '${recent.map((w) => '${moveDateKey(w.at)}: ${w.text}').join('; ')}',
  ];
}
