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
    'k15': Trophy('k15', TrophyTier.silver, TrophyShape.shoe, 'Fleißige Füße', '15.000 Schritte an einem Tag!'),
    'k30': Trophy('k30', TrophyTier.diamond, TrophyShape.mountain, 'Kilometerfresser', '30.000 Schritte. Wer braucht schon ein Auto?'),
    'k40': Trophy('k40', TrophyTier.diamond, TrophyShape.rocket, 'Lauf, Forrest!', '40.000 Schritte an einem Tag. Völlig verrückt.'),
    'twice': Trophy('twice', TrophyTier.gold, TrophyShape.rocket, 'Doppelt hält besser', 'Doppeltes Schrittziel!'),
    'streak14': Trophy('streak14', TrophyTier.gold, TrophyShape.flame, 'Zwei Wochen am Stück', '14 Tage in Folge am Ziel.'),
    'streak60': Trophy('streak60', TrophyTier.diamond, TrophyShape.flame, 'Eiserner Wille', '60 Tage in Folge am Ziel!'),
    'streak100': Trophy('streak100', TrophyTier.diamond, TrophyShape.crown, 'Hundertertag', '100 Tage in Folge. Unfassbar.'),
    'streak365': Trophy('streak365', TrophyTier.diamond, TrophyShape.crown, 'Das ganze Jahr', '365 Tage in Folge. Legende.'),
    'month300': Trophy('month300', TrophyTier.gold, TrophyShape.flag, 'Monatsmarathon', '300.000 Schritte in 30 Tagen.'),
    'week100': Trophy('week100', TrophyTier.diamond, TrophyShape.flag, 'Siebenmeilenstiefel', '100.000 Schritte in sieben Tagen!'),
    'sum100k': Trophy('sum100k', TrophyTier.bronze, TrophyShape.compass, 'Erste Etappe', 'Insgesamt 100.000 Schritte.'),
    'sum500k': Trophy('sum500k', TrophyTier.silver, TrophyShape.compass, 'Weitwanderer', 'Insgesamt eine halbe Million Schritte.'),
    'sum1m': Trophy('sum1m', TrophyTier.gold, TrophyShape.compass, 'Millionär', 'Eine Million Schritte!'),
    'sum5m': Trophy('sum5m', TrophyTier.diamond, TrophyShape.compass, 'Fernreisender', 'Fünf Millionen Schritte.'),
    'monday': Trophy('monday', TrophyTier.silver, TrophyShape.bolt, 'Montagsbezwinger', '10.000 Schritte an einem Montag.'),
    'pal': Trophy('pal', TrophyTier.gold, TrophyShape.masks, 'Spiegelzahl', 'Deine Schrittzahl liest sich vorwärts wie rückwärts.'),
    'schnaps': Trophy('schnaps', TrophyTier.diamond, TrophyShape.drop, 'Schnapszahl', 'Lauter gleiche Ziffern. Prost mit Wasser!'),
    'exact': Trophy('exact', TrophyTier.gold, TrophyShape.star, 'Punktlandung', 'Genau aufs Ziel getroffen.'),
    'flat': Trophy('flat', TrophyTier.diamond, TrophyShape.star, 'Glatte Zehn', 'Exakt 10.000. Wie machst du das?'),
    'count': Trophy('count', TrophyTier.diamond, TrophyShape.bolt, 'Eins zwei drei', 'Exakt 12.345 Schritte!'),
    'pi': Trophy('pi', TrophyTier.diamond, TrophyShape.compass, 'Kreiszahl', 'Deine Schritte beginnen mit 3141.'),
    'fri13': Trophy('fri13', TrophyTier.gold, TrophyShape.moon, 'Aberglaube, ade', 'Ziel erreicht am Freitag, dem 13.'),
    'newyear': Trophy('newyear', TrophyTier.gold, TrophyShape.sun, 'Guter Vorsatz', 'Am Neujahrstag am Ziel!'),
    'xmas': Trophy('xmas', TrophyTier.silver, TrophyShape.sprout, 'Verdauungsspaziergang', 'An Weihnachten am Ziel.'),
    'silvester': Trophy('silvester', TrophyTier.silver, TrophyShape.star, 'Jahresendspurt', 'Silvester am Ziel.'),
    'leap': Trophy('leap', TrophyTier.diamond, TrophyShape.sun, 'Schalttagsheld', 'Ziel erreicht am 29. Februar.'),
    'early': Trophy('early', TrophyTier.silver, TrophyShape.sun, 'Frühaufsteher', 'Training vor sieben Uhr.'),
    'night': Trophy('night', TrophyTier.silver, TrophyShape.moon, 'Nachtschicht', 'Training nach 21 Uhr.'),
    'pair': Trophy('pair', TrophyTier.silver, TrophyShape.bolt, 'Doppelschicht', 'Zwei Einheiten an einem Tag.'),
    'long': Trophy('long', TrophyTier.gold, TrophyShape.heart, 'Ausdauerwunder', 'Zwei Stunden Training am Stück.'),
    'km20': Trophy('km20', TrophyTier.silver, TrophyShape.compass, 'Zwanziger', '20 Kilometer am Stück.'),
    'km42': Trophy('km42', TrophyTier.diamond, TrophyShape.crown, 'Marathon', '42,2 Kilometer am Stück!'),
    'km100': Trophy('km100', TrophyTier.diamond, TrophyShape.flag, 'Hunderter im Monat', '100 Trainingskilometer in 30 Tagen.'),
    's10': Trophy('s10', TrophyTier.bronze, TrophyShape.drop, 'Dranbleiber', 'Zehn Einheiten geschafft.'),
    's50': Trophy('s50', TrophyTier.silver, TrophyShape.drop, 'Stammgast', '50 Einheiten!'),
    's200': Trophy('s200', TrophyTier.gold, TrophyShape.heart, 'Sportskanone', '200 Einheiten.'),
    'sleep9': Trophy('sleep9', TrophyTier.silver, TrophyShape.moon, 'Winterschlaf', 'Neun Stunden am Stück. Herrlich.'),
    'sleep14': Trophy('sleep14', TrophyTier.diamond, TrophyShape.moon, 'Schlafmeister', '14 gute Nächte in Folge.'),
    'bp7': Trophy('bp7', TrophyTier.gold, TrophyShape.heart, 'Ruhiger Puls der Woche', 'Sieben Tage in Folge im Zielbereich.'),
    'weigh7': Trophy('weigh7', TrophyTier.silver, TrophyShape.scale, 'Waagenfreund', 'Sieben Tage in Folge gewogen.'),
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
    while (streak < 366 && (health.stepsOn(DateTime(day.year, day.month, day.day - streak)) ?? 0) >= target) {
      streak++;
    }
    // Die Serie gibt es an dem Tag, an dem sie voll wird (danach alle 7 Tage neu).
    if (streak == 365) {
      got.add('streak365');
    } else if (streak == 100) {
      got.add('streak100');
    } else if (streak == 60) {
      got.add('streak60');
    } else if (streak == 30) {
      got.add('streak30');
    } else if (streak == 14) {
      got.add('streak14');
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
  _wild(health, day, target, got);
  _totals(health, day, got);
  _runs(health, goals, day, got);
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
  if (steps >= 40000) {
    got.add('k40');
  } else if (steps >= 30000) {
    got.add('k30');
  } else if (steps >= 20000) {
    got.add('hike');
  } else if (steps >= 15000) {
    got.add('k15');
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

/// Einheiten eines Tages als (Minuten, Meter, Beginn in Minuten nach Mitternacht).
List<(int, int, int)> _sessions(MoveHealth health, DateTime day) {
  final v = health.value('sport', day);
  if (v is! List) return const [];
  return [
    for (final s in v)
      if (s is List && s.length >= 3 && s[0] is num && s[1] is num && s[2] is num) ((s[1] as num).toInt() - (s[0] as num).toInt(), (s[2] as num).toInt(), (s[0] as num).toInt()),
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
  int minutes(Iterable<(int, int, int)> l) => l.fold(0, (a, s) => a + s.$1);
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

/// Die verrückten: Zahlenspiele und besondere Tage.
void _wild(MoveHealth health, DateTime day, int? target, List<String> got) {
  final steps = health.stepsOn(day);
  if (steps == null) return;
  final digits = '$steps';
  if (steps >= 1000 && digits == digits.split('').reversed.join()) got.add('pal');
  if (steps >= 1111 && digits.split('').toSet().length == 1) got.add('schnaps');
  if (steps == 10000) got.add('flat');
  if (steps == 12345) got.add('count');
  if (steps >= 3141 && digits.startsWith('3141')) got.add('pi');
  if (day.weekday == DateTime.monday && steps >= 10000) got.add('monday');
  if (target == null || steps < target) return;
  if (steps >= target * 2) got.add('twice');
  if (steps - target <= 20) got.add('exact');
  if (day.weekday == DateTime.friday && day.day == 13) got.add('fri13');
  if (day.month == 1 && day.day == 1) got.add('newyear');
  if (day.month == 12 && day.day >= 24 && day.day <= 26) got.add('xmas');
  if (day.month == 12 && day.day == 31) got.add('silvester');
  if (day.month == 2 && day.day == 29) got.add('leap');
}

/// Summen: gefeiert wird der Tag, an dem die Marke fällt.
void _totals(MoveHealth health, DateTime day, List<String> got) {
  bool crossed(num before, num now, num mark) => before < mark && now >= mark;
  final today = health.stepsOn(day);
  if (today != null) {
    var before = 0;
    for (final d in health.daysOf('steps')) {
      if (d.isBefore(day)) before += health.stepsOn(d) ?? 0;
    }
    for (final (id, mark) in const [('sum100k', 100000), ('sum500k', 500000), ('sum1m', 1000000), ('sum5m', 5000000)]) {
      if (crossed(before, before + today, mark)) got.add(id);
    }
    num span(DateTime end, int days) => [for (var i = 0; i < days; i++) health.stepsOn(_before(end, i)) ?? 0].fold<num>(0, (a, b) => a + b);
    if (crossed(span(_before(day, 1), 30), span(day, 30), 300000)) got.add('month300');
    if (crossed(span(_before(day, 1), 7), span(day, 7), 100000)) got.add('week100');
  }
  final sessions = _sessions(health, day);
  if (sessions.isEmpty) return;
  var earlier = 0;
  for (final d in health.daysOf('sport')) {
    if (d.isBefore(day)) earlier += _sessions(health, d).length;
  }
  for (final (id, mark) in const [('s10', 10), ('s50', 50), ('s200', 200)]) {
    if (crossed(earlier, earlier + sessions.length, mark)) got.add(id);
  }
  num meters(DateTime end) => [for (var i = 0; i < 30; i++) ..._sessions(health, _before(end, i))].fold<num>(0, (a, s) => a + s.$2);
  if (crossed(meters(_before(day, 1)), meters(day), 100000)) got.add('km100');
  if (sessions.length >= 2) got.add('pair');
  if (sessions.any((s) => s.$3 < 7 * 60)) got.add('early');
  if (sessions.any((s) => s.$3 >= 21 * 60)) got.add('night');
  if (sessions.any((s) => s.$1 >= 120)) got.add('long');
  if (sessions.any((s) => s.$2 >= 42195)) {
    got.add('km42');
  } else if (sessions.any((s) => s.$2 >= 20000)) {
    got.add('km20');
  }
}

/// Reihen bei Schlaf und Werten: genau an dem Tag, an dem sie voll werden.
void _runs(MoveHealth health, HealthGoals goals, DateTime day, List<String> got) {
  int run(int limit, bool Function(DateTime) ok) {
    var n = 0;
    while (n < limit && ok(_before(day, n))) {
      n++;
    }
    return n;
  }

  final night = health.value('sleep', day);
  if (night is num && night >= 540) got.add('sleep9');
  if (run(15, (d) => health.value('sleep', d) is num && (health.value('sleep', d) as num) >= 420) == 14) got.add('sleep14');
  if (run(8, (d) => health.value('weight', d) != null) == 7) got.add('weigh7');
  final sys = goals.sys, dia = goals.dia;
  if (sys == null || dia == null) return;
  if (run(8, (d) {
        final bp = health.value('bp', d);
        return bp is List && bp.length > 1 && (bp[0] as num) <= sys && (bp[1] as num) <= dia;
      }) ==
      7) {
    got.add('bp7');
  }
}
