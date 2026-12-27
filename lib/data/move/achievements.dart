import 'package:saber/data/move/health_goals.dart';
import 'package:saber/data/move/move_config.dart';
import 'package:saber/data/move/move_health.dart';
import 'package:saber/data/move/move_state.dart';

enum TrophyTier { bronze, silver, gold, diamond }

/// Die Form des Pokals: der Kelch oder eine Medaille mit Sinnbild.
enum TrophyShape { cup, shoe, star, flame, crown, mountain, rocket, heart, scale, feather, moon, book, film, sprout, bolt, compass, flag, drop, masks, sun, hat, spade, die, king, checker }

/// Ein Pokal des Tages.
class Trophy {
  const Trophy(this.id, this.tier, this.shape, this.title, this.cheer);
  final String id, title, cheer;
  final TrophyTier tier;
  final TrophyShape shape;

  /// Ohne eigene Leistung vergeben: wird nicht gefeiert.
  bool get quiet => tier == TrophyTier.bronze && id == 'dabei';

  static const all = <String, Trophy>{
    'walk': Trophy('walk', TrophyTier.bronze, TrophyShape.shoe, 'Gut unterwegs', '5.000 Schritte – du bist in Bewegung!'),
    'goal': Trophy('goal', TrophyTier.silver, TrophyShape.cup, 'Tagesziel', 'Schrittziel geschafft. Stark!'),
    'over': Trophy('over', TrophyTier.gold, TrophyShape.star, 'Überflieger', 'Anderthalbfaches Schrittziel – Wahnsinn!'),
    'ten': Trophy('ten', TrophyTier.silver, TrophyShape.shoe, 'Zehntausender', 'Fünfstellig! 10.000 Schritte an einem Tag.'),
    'hike': Trophy('hike', TrophyTier.diamond, TrophyShape.mountain, 'Gipfelstürmer', '20.000 Schritte. Deine Schuhe beantragen Urlaub.'),
    'record': Trophy('record', TrophyTier.gold, TrophyShape.rocket, 'Rekordjäger', 'So viele Schritte hattest du seit drei Monaten nicht!'),
    'comeback': Trophy('comeback', TrophyTier.silver, TrophyShape.bolt, 'Comeback', 'Nach ruhigen Tagen wieder voll da.'),
    'weekend': Trophy('weekend', TrophyTier.gold, TrophyShape.sun, 'Wochenend-Held', 'Samstag und Sonntag am Ziel. Das Sofa staunt.'),
    'week70': Trophy('week70', TrophyTier.gold, TrophyShape.flag, 'Siebzigtausender', '70.000 Schritte in sieben Tagen.'),
    'streak3': Trophy('streak3', TrophyTier.silver, TrophyShape.flame, 'Dreierserie', 'Drei Tage in Folge am Ziel.'),
    'streak7': Trophy('streak7', TrophyTier.gold, TrophyShape.flame, 'Volle Woche', 'Sieben Tage in Folge am Ziel!'),
    'streak30': Trophy('streak30', TrophyTier.diamond, TrophyShape.crown, 'Monatsheld', 'Dreißig Tage in Folge. Legendär!'),
    'sweat': Trophy('sweat', TrophyTier.bronze, TrophyShape.drop, 'Schweißperle', 'Eine Trainingseinheit im Kasten.'),
    'round': Trophy('round', TrophyTier.silver, TrophyShape.compass, 'Große Runde', 'Acht Kilometer und mehr am Stück.'),
    'hattrick': Trophy('hattrick', TrophyTier.silver, TrophyShape.hat, 'Hattrick', 'Drei Trainingstage in einer Woche.'),
    'active': Trophy('active', TrophyTier.gold, TrophyShape.heart, '150er-Club', '150 Minuten Training in dieser Woche.'),
    'sleep': Trophy('sleep', TrophyTier.bronze, TrophyShape.moon, 'Murmeltier', 'Mindestens sieben Stunden geschlafen.'),
    'sleep5': Trophy('sleep5', TrophyTier.gold, TrophyShape.moon, 'Ausgeschlafen', 'Fünf Nächte in Folge mindestens sieben Stunden.'),
    'bp': Trophy('bp', TrophyTier.silver, TrophyShape.heart, 'Grüner Bereich', 'Blutdruck im Ziel.'),
    'scale': Trophy('scale', TrophyTier.bronze, TrophyShape.scale, 'Auf der Waage', 'Hingeschaut ist halb gewonnen.'),
    'low': Trophy('low', TrophyTier.gold, TrophyShape.feather, 'Neues Tief', 'So leicht warst du seit dem Start noch nie!'),
    'weight': Trophy('weight', TrophyTier.diamond, TrophyShape.cup, 'Zielgewicht', 'Du hast dein Zielgewicht erreicht!'),
    'read': Trophy('read', TrophyTier.bronze, TrophyShape.book, 'Bücherwurm', 'Heute gelesen.'),
    'film': Trophy('film', TrophyTier.bronze, TrophyShape.film, 'Filmabend', 'Zurücklehnen gehört dazu.'),
    'culture': Trophy('culture', TrophyTier.silver, TrophyShape.masks, 'Kulturabend', 'Gelesen und geschaut am selben Tag.'),
    'dabei': Trophy('dabei', TrophyTier.bronze, TrophyShape.sprout, 'Dabei geblieben', 'Jeder Tag zählt – morgen geht es weiter.'),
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
  _moreSteps(health, day, target, got);
  _training(health, day, got);
  _sleep(health, day, got);
  if (read) got.add('read');
  if (film) got.add('film');
  if (read && film) got.add('culture');
  if (got.isEmpty) got.add('dabei');
  return [for (final id in got) Trophy.all[id]!];
}

DateTime _before(DateTime d, int days) => DateTime(d.year, d.month, d.day - days);

void _moreSteps(MoveHealth health, DateTime day, int? target, List<String> got) {
  final steps = health.stepsOn(day);
  if (steps == null) return;
  if (steps >= 20000) {
    got.add('hike');
  } else if (steps >= 10000) {
    got.add('ten');
  }
  // Rekord nur mit genug Vergleichstagen.
  final earlier = [for (var i = 1; i <= 90; i++) ?health.stepsOn(_before(day, i))];
  if (steps >= 5000 && earlier.length >= 14 && earlier.every((e) => e < steps)) got.add('record');
  num week(DateTime end) => [for (var i = 0; i < 7; i++) health.stepsOn(_before(end, i)) ?? 0].fold<num>(0, (a, b) => a + b);
  if (week(day) >= 70000 && week(_before(day, 1)) < 70000) got.add('week70');
  if (target == null || steps < target) return;
  final last = [for (var i = 1; i <= 3; i++) health.stepsOn(_before(day, i))];
  if (last.every((e) => e != null && e < target)) got.add('comeback');
  if (day.weekday == DateTime.sunday && (health.stepsOn(_before(day, 1)) ?? 0) >= target) got.add('weekend');
}

/// Einheiten eines Tages als (Minuten, Meter).
List<(int, int)> _sessions(MoveHealth health, DateTime day) {
  final v = health.value('sport', day);
  if (v is! List) return const [];
  return [
    for (final s in v)
      if (s is List && s.length >= 3 && s[0] is num && s[1] is num && s[2] is num) ((s[1] as num).toInt() - (s[0] as num).toInt(), (s[2] as num).toInt()),
  ];
}

void _training(MoveHealth health, DateTime day, List<String> got) {
  final today = _sessions(health, day);
  if (today.isEmpty) return;
  got.add('sweat');
  if (today.any((s) => s.$2 >= 8000)) got.add('round');
  // Die Kalenderwoche ab Montag; gefeiert wird nur der Tag, an dem die Marke fällt.
  final before = [for (var i = 1; i < day.weekday; i++) _sessions(health, _before(day, i))];
  final days = before.where((d) => d.isNotEmpty).length;
  if (days == 2) got.add('hattrick');
  int minutes(Iterable<(int, int)> l) => l.fold(0, (a, s) => a + s.$1);
  final earlier = minutes(before.expand((d) => d));
  if (earlier < 150 && earlier + minutes(today) >= 150) got.add('active');
}

void _sleep(MoveHealth health, DateTime day, List<String> got) {
  bool slept(DateTime d) {
    final v = health.value('sleep', d);
    return v is num && v >= 420;
  }

  if (!slept(day)) return;
  got.add('sleep');
  var nights = 0;
  while (nights < 6 && slept(_before(day, nights))) {
    nights++;
  }
  if (nights == 5) got.add('sleep5');
}
