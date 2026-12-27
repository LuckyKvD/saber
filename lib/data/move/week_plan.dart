import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/security/app_lock.dart';
import 'package:saber/data/kino/kino_player_service.dart';
import 'package:saber/data/move/health_coach.dart';
import 'package:saber/data/move/move_config.dart';
import 'package:saber/data/move/move_health.dart';
import 'package:saber/data/move/move_report.dart';
import 'package:saber/data/move/move_repo.dart';
import 'package:saber/data/move/move_service.dart';
import 'package:saber/data/move/move_state.dart';
import 'package:saber/data/notify/notice_platform.dart';
import 'package:saber/data/notify/notices.dart';
import 'package:saber/data/notify/popup_rules.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/pages/move/move_week.dart';
import 'package:saber/pages/organizer/organizer_page.dart';

const _days = ['Mo', 'Di', 'Mi', 'Do', 'Fr', 'Sa', 'So'];

DateTime weekMonday(DateTime now) => DateTime(now.year, now.month, now.day - (now.weekday - 1));

/// Der nächste Montag zur Uhrzeit [minute], der noch bevorsteht.
DateTime nextPlanTime(DateTime now, int minute) {
  var t = weekMonday(now);
  t = DateTime(t.year, t.month, t.day, 0, minute);
  return t.isAfter(now) ? t : DateTime(t.year, t.month, t.day + 7, 0, minute);
}

/// Rückblick auf die vorige Woche (Montag bis Sonntag): Aktivitäten und Mittelwerte.
List<(String, String)> lastWeekRows(MoveState state, DateTime now) {
  final to = weekMonday(now);
  final from = DateTime(to.year, to.month, to.day - 7);
  final done = moveAllDone(state, from, to);
  final out = <(String, String)>[];
  for (final g in state.goals) {
    final n = (done[g.id] ?? const <DateTime>[]).where((d) => !d.isBefore(from) && d.isBefore(to)).length;
    out.add((g.name, '$n von ${g.perWeek}'));
  }
  final health = MoveHealth(state);
  void add(String label, String type, String Function(double v) show, {int? second}) {
    final a = health.average(type, to, includeToday: false);
    if (a == null) return;
    var text = show(a.value);
    var before = a.before == null ? '' : show(a.before!);
    if (second != null) {
      final b = health.average(type, to, part: second, includeToday: false);
      if (b != null) {
        text = '$text/${show(b.value)}';
        if (before.isNotEmpty && b.before != null) before = '$before/${show(b.before!)}';
      }
    }
    out.add((label, before.isEmpty ? text : '$text (davor $before)'));
  }

  String one(double v) => v.toStringAsFixed(1).replaceAll('.', ',');
  add('Schritte je Tag', 'steps', (v) => '${v.round()}');
  add('Schlaf je Nacht', 'sleep', (v) => '${v.round() ~/ 60} h ${v.round() % 60} min');
  add('Gewicht', 'weight', (v) => '${one(v)} kg');
  add('Blutdruck', 'bp', (v) => '${v.round()}', second: 1);
  add('Puls', 'pulse', (v) => '${v.round()}');
  return out;
}

/// Die vorgeschlagenen Zeiten einer Woche als kurze Zeilen. Keine Terminnamen.
List<String> weekSuggestionLines(MoveSnapshot data, {int alternatives = 0}) {
  final rows = <(DateTime, String)>[
    for (final p in data.plans)
      for (final s in [...p.suggestions, ...p.alternatives.take(alternatives)])
        (s.start, '${_days[s.start.weekday - 1]} ${moveClock(s.start.hour * 60 + s.start.minute)}–${moveClock(s.end.hour * 60 + s.end.minute)} ${p.goal.name}'),
  ]..sort((a, b) => a.$1.compareTo(b.$1));
  return [for (final r in rows) r.$2];
}

class _At extends MoveSources {
  const _At(this.at);
  final DateTime at;
  @override
  DateTime now() => at;
  @override
  Future<({int steps, int goal})?> steps() async => null;
}

/// Zusatz für die KI: letzte Woche, Vorhaben und freie Zeitfenster.
Future<List<String>> weekContext(MoveRepo repo, DateTime now, {MoveSources sources = const MoveSources()}) async {
  final state = repo.state;
  final last = lastWeekRows(state, now);
  var free = const <String>[];
  try {
    free = weekSuggestionLines(await readMoveWeek(repo, sources), alternatives: 3);
  } on Object {
    free = const [];
  }
  return [
    if (last.isNotEmpty) 'Vorige Woche: ${last.map((r) => '${r.$1} ${r.$2}').join('; ')}',
    if (state.goals.isNotEmpty) 'Vorhaben: ${state.goals.map((g) => '${g.name} ${g.perWeek}× je Woche').join('; ')}',
    if (free.isNotEmpty) 'Freie Zeitfenster diese Woche: ${free.join('; ')}',
  ];
}

/// Montagsmeldung zum Wochenplan. Sie enthält nur Zeiten und Vorhaben, nie Gesundheitswerte.
class WeekPlanService with WidgetsBindingObserver {
  WeekPlanService._();
  static final instance = WeekPlanService._();
  static final _log = Logger('WeekPlan');
  static const _firstId = 72000, _slots = 4;

  Timer? _timer, _debounce;
  DateTime? _planned;
  var _started = false;
  var _showing = false;

  void start() {
    if (_started) return;
    _started = true;
    HealthCoach.weekContext = weekContext;
    WidgetsBinding.instance.addObserver(this);
    for (final s in <Listenable>[stows.noticeWeek, stows.weekPlanMinute, MoveService.repo]) {
      s.addListener(() {
        _debounce?.cancel();
        _debounce = Timer(const Duration(seconds: 10), () => unawaited(plan()));
      });
    }
    _timer = Timer.periodic(const Duration(seconds: 30), (_) => unawaited(check()));
    Timer(const Duration(seconds: 25), () => unawaited(plan()));
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    final last = _planned;
    if (last == null || DateTime.now().difference(last) > const Duration(hours: 1)) unawaited(plan());
    unawaited(check());
  }

  bool _wanted(MoveState state) => state.goals.isNotEmpty || stows.healthAutoWeekly.value;

  /// Plant die nächste Meldung mit den Vorschlägen der kommenden Woche, dahinter eine ohne.
  Future<void> plan() async {
    try {
      await Future.wait([stows.noticeWeek.waitUntilRead(), stows.weekPlanMinute.waitUntilRead(), stows.healthAutoWeekly.waitUntilRead()]);
      final repo = MoveService.repo;
      await repo.load();
      final platform = Notices.instance.platform;
      await platform.init();
      final shown = await platform.shownIds();
      final free = [for (var i = 0; i < _slots; i++) if (!shown.contains(_firstId + i)) _firstId + i];
      for (final id in free) {
        await platform.cancel(id);
      }
      _planned = DateTime.now();
      if (!stows.noticeWeek.value || !_wanted(repo.state) || free.length < 2) return;
      final first = nextPlanTime(DateTime.now(), stows.weekPlanMinute.value);
      var lines = const <String>[];
      try {
        lines = weekSuggestionLines(await readMoveWeek(repo, _At(DateTime(first.year, first.month, first.day))));
      } on Object catch (e) {
        _log.fine('Woche nicht berechnet: ${e.runtimeType}');
      }
      for (final (i, when) in [first, DateTime(first.year, first.month, first.day + 7, first.hour, first.minute)].indexed) {
        await platform.schedule(
          NoticeRequest(
            id: free[i],
            title: '🗓️ Dein Wochenplan',
            body: i == 0 && lines.isNotEmpty ? lines.take(5).join(' · ') : 'Rückblick und Vorschläge für diese Woche.',
            lines: i == 0 ? lines.take(5).toList() : const [],
            channel: NoticeChannel.week,
            payload: const {'k': 'p'},
          ),
          when,
        );
      }
    } on Object catch (e) {
      _log.warning('Wochenplan-Meldung nicht geplant: ${e.runtimeType}');
    }
  }

  /// Montags ab der gewählten Uhrzeit einmal das Fenster, solange Feder offen ist.
  Future<void> check() async {
    if (_showing || WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed || AppLock.isLocked.value) return;
    _showing = true;
    try {
      await stows.weekPlanShown.waitUntilRead();
      final now = DateTime.now();
      final id = moveDateKey(weekMonday(now));
      if (now.weekday != DateTime.monday || stows.weekPlanShown.value == id) return;
      if (now.hour * 60 + now.minute < stows.weekPlanMinute.value) return;
      if (!stows.noticeWeek.value || !PopupRules.allows(PopupKind.week) || !_wanted(MoveService.repo.state)) return;
      final ctx = kinoNavigatorKey.currentState?.overlay?.context;
      if (ctx == null || !ctx.mounted) return;
      stows.weekPlanShown.value = id;
      final open = await showDialog<bool>(
        useRootNavigator: false,
        context: ctx,
        builder: (c) => AlertDialog(
          key: const Key('week-plan-dialog'),
          icon: const Icon(Icons.event_note, size: 32),
          title: const Text('Dein Wochenplan', textAlign: TextAlign.center),
          content: const Text('Rückblick und Vorschläge für diese Woche.', textAlign: TextAlign.center),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Später')),
            FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Öffnen')),
          ],
        ),
      );
      if (open == true) OrganizerPage.open(OrganizerTab.move);
    } on Object catch (e) {
      _log.warning('Wochenplan-Fenster: ${e.runtimeType}');
    } finally {
      _showing = false;
    }
  }

  void dispose() {
    _timer?.cancel();
    _debounce?.cancel();
  }
}
