import 'dart:math';

import 'package:saber/data/move/move_config.dart';
import 'package:saber/data/move/health_goals.dart';
import 'package:saber/data/move/move_health.dart';
import 'package:saber/data/move/move_repo.dart';
import 'package:saber/data/move/move_state.dart';

/// Ein Erholungszeichen: der jüngste Wert gegen den eigenen Schnitt der vier Wochen davor.
typedef RecoverySignal = ({String type, String name, double value, double usual, int weight});

/// Art, Name, kleinste bedeutsame Abweichung, Richtung (1 = höher ist schlechter).
const _checks = [
  ('rhr', 'Ruhepuls', 4.0, 1),
  ('npulse', 'Puls im Schlaf', 4.0, 1),
  ('hrv', 'Herzfrequenzvariabilität', 5.0, -1),
  ('sleep', 'Schlaf', 45.0, -1),
  ('resp', 'Atemfrequenz', 1.5, 1),
  ('temp', 'Körpertemperatur', 0.4, 1),
];

/// So viele Vergleichstage braucht es, bevor ein Wert beurteilt wird.
const recoveryBaselineDays = 14;

/// Alle Werte, die sich heute beurteilen lassen. `weight`: 0 unauffällig, 1 auffällig, 2 deutlich.
/// Die Schwelle richtet sich nach der eigenen Schwankung, mindestens nach der bedeutsamen Abweichung.
List<RecoverySignal> recoverySignals(MoveState state, DateTime now) {
  final health = MoveHealth(state);
  num? on(String type, int ago) {
    final v = health.value(type, DateTime(now.year, now.month, now.day - ago));
    return v is num && v > 0 ? v : null;
  }

  final out = <RecoverySignal>[];
  for (final (type, name, min, dir) in _checks) {
    final ago = on(type, 0) != null ? 0 : 1;
    final value = on(type, ago)?.toDouble();
    if (value == null) continue;
    final base = [for (var i = ago + 1; i <= ago + 28; i++) ?on(type, i)?.toDouble()];
    if (base.length < recoveryBaselineDays) continue;
    final mean = base.reduce((a, b) => a + b) / base.length;
    final sd = sqrt(base.fold(0.0, (s, v) => s + (v - mean) * (v - mean)) / base.length);
    final off = (value - mean) * dir;
    final weight = off >= max(2 * min, 2 * sd) ? 2 : (off >= max(min, sd) ? 1 : 0);
    out.add((type: type, name: name, value: value, usual: mean, weight: weight));
  }
  // Der Puls im Schlaf ist nur Ersatz, wenn kein Ruhepuls geliefert wird.
  if (out.any((s) => s.type == 'rhr')) out.removeWhere((s) => s.type == 'npulse');
  return out;
}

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

String _why(RecoverySignal s) => switch (s.type) {
  'sleep' => 'Schlaf kürzer als sonst',
  'hrv' => 'Herzfrequenzvariabilität niedriger als sonst',
  'temp' => 'Körpertemperatur erhöht',
  _ => '${s.name} höher als sonst',
};

/// Hinweis auf einen Ruhetag oder `null`. Maßstab sind die Vitalwerte: ein deutliches oder zwei
/// auffällige Zeichen; ein einzelnes nur nach mindestens drei aktiven Tagen. Entsteht nur auf dem Gerät.
String? restHint(MoveState state, DateTime now) {
  final hits = recoverySignals(state, now).where((s) => s.weight > 0).toList();
  final score = hits.fold(0, (sum, s) => sum + s.weight);
  if (score < 2 && !(score == 1 && activeStreak(state, now) >= 3)) return null;
  return 'Ruhetag empfohlen: ${hits.map(_why).join(', ')}.';
}

/// Was die Karte sagt, wenn kein Ruhetag nötig ist – auch, wenn die Werte dafür fehlen.
String recoveryStatus(MoveState state, DateTime now) {
  final signals = recoverySignals(state, now);
  return signals.isEmpty
      ? 'Ruhetag-Prüfung: noch zu wenig Vitalwerte aus Health Connect (nötig sind $recoveryBaselineDays Tage Schlaf, Ruhepuls oder Herzfrequenzvariabilität).'
      : 'Erholung: kein Ruhetag nötig (geprüft: ${signals.map((s) => s.name).join(', ')}).';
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
    if (recoverySignals(state, now) case final signals when signals.isNotEmpty)
      'Erholungswerte zuletzt, in Klammern der eigene Schnitt von vier Wochen: '
          '${signals.map((s) => '${s.name} ${s.value.toStringAsFixed(s.type == 'temp' || s.type == 'resp' ? 1 : 0)} (${s.usual.toStringAsFixed(s.type == 'temp' || s.type == 'resp' ? 1 : 0)})').join(', ')}'
          '${signals.any((s) => s.type == 'sleep') ? '; Schlaf in Minuten' : ''}',
    'Aktive Tage in Folge mit erreichtem Schrittziel: ${activeStreak(state, now)}',
    if (restHint(state, now) case final hint?) hint,
    if (recent.isNotEmpty)
      'Hinweise und Wünsche der Person (in Vorschlägen berücksichtigen): '
          '${recent.map((w) => '${moveDateKey(w.at)}: ${w.text}').join('; ')}',
  ];
}
