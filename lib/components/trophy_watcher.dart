import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:saber/components/day_line.dart';
import 'package:saber/components/trophy_share.dart';
import 'package:saber/data/day_log.dart';
import 'package:saber/data/move/achievements.dart';
import 'package:saber/data/move/move_config.dart';
import 'package:saber/data/prefs.dart';

/// Pokale, die noch nicht gefeiert wurden: gestern alle, heute nur echte Leistungen.
List<(DateTime, Trophy)> openTrophies(DayLog? yesterday, DayLog? today, DateTime now, Set<String> celebrated) {
  final out = <(DateTime, Trophy)>[];
  final before = DateTime(now.year, now.month, now.day - 1);
  for (final t in yesterday?.awarded ?? const <Trophy>[]) {
    if (!celebrated.contains('${moveDateKey(before)}:${t.id}')) out.add((before, t));
  }
  for (final t in today?.awarded ?? const <Trophy>[]) {
    if (!t.quiet && !celebrated.contains('${moveDateKey(now)}:${t.id}')) out.add((DateTime(now.year, now.month, now.day), t));
  }
  return out;
}

/// Wie oft [t] bis einschließlich [day] erreicht wurde (Tage mit diesem Pokal).
int timesReached(Map<DateTime, DayLog> logs, Trophy t, DateTime day) => [
  for (final e in logs.entries)
    if (!e.key.isAfter(day) && e.value.awarded.any((a) => a.id == t.id)) e.key,
].length;

String timesText(int times) => times <= 1 ? 'Zum ersten Mal erreicht' : 'Zum $times. Mal erreicht';

/// Unsichtbar auf der Startseite: zeigt neue Pokale einmal mit einer kleinen Feier.
class TrophyWatcher extends StatefulWidget {
  const TrophyWatcher({super.key});

  @override
  State<TrophyWatcher> createState() => _TrophyWatcherState();
}

class _TrophyWatcherState extends State<TrophyWatcher> {
  var _open = false;

  @override
  void initState() {
    super.initState();
    DayLogs.captured.addListener(_check);
    stows.healthShow.addListener(_check);
    WidgetsBinding.instance.addPostFrameCallback((_) => _check());
  }

  @override
  void dispose() {
    DayLogs.captured.removeListener(_check);
    stows.healthShow.removeListener(_check);
    super.dispose();
  }

  void _check() => unawaited(_show());

  Future<void> _show() async {
    if (_open || !mounted || !stows.healthShow.value || !(ModalRoute.of(context)?.isCurrent ?? false)) return;
    _open = true;
    try {
      final now = DateTime.now();
      final done = stows.healthCelebrated.value.split(',').where((e) => e.isNotEmpty).toSet();
      final open = openTrophies(await DayLogs.read(DateTime(now.year, now.month, now.day - 1)), await DayLogs.read(now), now, done);
      if (open.isEmpty || !mounted) return;
      // Sofort merken, damit nichts zweimal aufgeht.
      final next = [...done, for (final (d, t) in open) '${moveDateKey(d)}:${t.id}'];
      stows.healthCelebrated.value = next.skip(next.length > 200 ? next.length - 200 : 0).join(',');
      final logs = await DayLogs.all();
      if (!mounted) return;
      await showTrophies(context, open, now, logs);
    } finally {
      _open = false;
    }
  }

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}

Future<void> showTrophies(BuildContext context, List<(DateTime, Trophy)> open, DateTime now, [Map<DateTime, DayLog> logs = const {}]) => showDialog<void>(
  context: context,
  useRootNavigator: false,
  builder: (d) => AlertDialog(
    key: const Key('trophy-dialog'),
    title: const Text('🎉 Glückwunsch!'),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final (day, t) in open)
            TweenAnimationBuilder<double>(
              tween: Tween(begin: 0.2, end: 1),
              duration: const Duration(milliseconds: 900),
              curve: Curves.elasticOut,
              builder: (_, v, child) => Transform.scale(scale: v, child: child),
              child: Padding(
                padding: const EdgeInsets.only(bottom: 14),
                child: Column(
                  children: [
                    TrophyIcon(t.tier, shape: t.shape, size: 96),
                    Text('${t.title} · ${day.day == now.day ? 'heute' : 'gestern'}', style: Theme.of(d).textTheme.titleMedium),
                    Text(t.cheer, textAlign: TextAlign.center),
                    Text(timesText(timesReached(logs, t, day)), style: Theme.of(d).textTheme.labelLarge),
                    TrophyButtons(t, day),
                  ],
                ),
              ),
            ),
        ],
      ),
    ),
    actions: [FilledButton(onPressed: () => Navigator.pop(d), child: const Text('Freu mich!'))],
  ),
);
