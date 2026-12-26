import 'package:saber/data/move/health_goals.dart';
import 'package:saber/data/move/move_config.dart';
import 'package:saber/data/move/move_health.dart';
import 'package:saber/data/move/move_state.dart';

enum TrophyTier { bronze, silver, gold, diamond }

/// Ein Pokal des Tages.
class Trophy {
  const Trophy(this.id, this.tier, this.title, this.cheer);
  final String id, title, cheer;
  final TrophyTier tier;

  /// Ohne eigene Leistung vergeben: wird nicht gefeiert.
  bool get quiet => tier == TrophyTier.bronze && id == 'dabei';

  static const all = <String, Trophy>{
    'walk': Trophy('walk', TrophyTier.bronze, 'Gut unterwegs', '5.000 Schritte – du bist in Bewegung!'),
    'goal': Trophy('goal', TrophyTier.silver, 'Tagesziel', 'Schrittziel geschafft. Stark!'),
    'over': Trophy('over', TrophyTier.gold, 'Überflieger', 'Anderthalbfaches Schrittziel – Wahnsinn!'),
    'streak3': Trophy('streak3', TrophyTier.silver, 'Dreierserie', 'Drei Tage in Folge am Ziel.'),
    'streak7': Trophy('streak7', TrophyTier.gold, 'Volle Woche', 'Sieben Tage in Folge am Ziel!'),
    'streak30': Trophy('streak30', TrophyTier.diamond, 'Monatsheld', 'Dreißig Tage in Folge. Legendär!'),
    'bp': Trophy('bp', TrophyTier.silver, 'Grüner Bereich', 'Blutdruck im Ziel.'),
    'scale': Trophy('scale', TrophyTier.bronze, 'Auf der Waage', 'Hingeschaut ist halb gewonnen.'),
    'low': Trophy('low', TrophyTier.gold, 'Neues Tief', 'So leicht warst du seit dem Start noch nie!'),
    'weight': Trophy('weight', TrophyTier.diamond, 'Zielgewicht', 'Du hast dein Zielgewicht erreicht!'),
    'read': Trophy('read', TrophyTier.bronze, 'Bücherwurm', 'Heute gelesen.'),
    'film': Trophy('film', TrophyTier.bronze, 'Filmabend', 'Zurücklehnen gehört dazu.'),
    'dabei': Trophy('dabei', TrophyTier.bronze, 'Dabei geblieben', 'Jeder Tag zählt – morgen geht es weiter.'),
  };
}

/// Die Pokale eines Tages aus Werten und Zielen. [read] und [film]: an dem Tag gelesen bzw. geschaut.
List<Trophy> trophiesFor(MoveState state, DateTime day, {bool read = false, bool film = false}) {
  final health = MoveHealth(state);
  final goals = HealthGoals.of(state);
  final got = <String>[];
  num? on(String type, DateTime d) {
    final v = health.value(type, d);
    return v is num ? v : null;
  }

  final steps = health.stepsOn(day);
  final target = goals.steps;
  if (steps != null) {
    if (target != null && steps >= target * 1.5) {
      got.add('over');
    } else if (target != null && steps >= target) {
      got.add('goal');
    } else if (steps >= 5000) {
      got.add('walk');
    }
  }
  if (target != null) {
    var streak = 0;
    while (streak < 30 && (health.stepsOn(DateTime(day.year, day.month, day.day - streak)) ?? 0) >= target) {
      streak++;
    }
    // Die Serie gibt es an dem Tag, an dem sie voll wird (danach alle 7 Tage neu).
    if (streak == 30) {
      got.add('streak30');
    } else if (streak > 0 && streak % 7 == 0) {
      got.add('streak7');
    } else if (streak == 3) {
      got.add('streak3');
    }
  }
  final bp = health.value('bp', day);
  if (bp is List && bp.length > 1 && goals.sys != null && goals.dia != null && (bp[0] as num) <= goals.sys! && (bp[1] as num) <= goals.dia!) got.add('bp');
  final weight = on('weight', day);
  if (weight != null) {
    got.add('scale');
    final since = goals.since;
    if (goals.weight != null && weight <= goals.weight!) {
      got.add('weight');
    } else if (since != null && goals.weightStart != null) {
      var best = goals.weightStart!;
      for (var d = DateTime(since.year, since.month, since.day); moveDateKey(d) != moveDateKey(day) && d.isBefore(day); d = DateTime(d.year, d.month, d.day + 1)) {
        final w = on('weight', d);
        if (w != null && w < best) best = w.toDouble();
      }
      if (weight < best) got.add('low');
    }
  }
  if (read) got.add('read');
  if (film) got.add('film');
  if (got.isEmpty) got.add('dabei');
  return [for (final id in got) Trophy.all[id]!];
}
