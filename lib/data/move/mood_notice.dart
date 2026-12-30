import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:logging/logging.dart';
import 'package:saber/data/move/mood.dart';
import 'package:saber/data/move/move_repo.dart';
import 'package:saber/data/move/move_service.dart';
import 'package:saber/data/notify/notice_platform.dart';
import 'package:saber/data/notify/notices.dart';
import 'package:saber/data/prefs.dart';

/// Meldungen zur Befinden-Abfrage. Sie werden für zwei Wochen im Voraus gestellt und kommen so auch ohne Netz.
/// Die Meldung enthält nur die Frage, nie Angaben.
abstract class MoodNotices {
  static final _log = Logger('Befinden');
  static const firstId = 72100, _ring = 30, days = 14;

  /// Feste Kennung je Tag und Abfrage, damit eine beantwortete gezielt verschwindet.
  static int idFor(DateTime day, MoodSlot slot) =>
      firstId + (DateTime.utc(day.year, day.month, day.day).millisecondsSinceEpoch ~/ 86400000 % _ring) * 3 + slot.index;

  /// Zu welcher Abfrage die Meldungs-Kennung [id] gehört, sonst `null`.
  static MoodSlot? slotOf(int id) => id >= firstId && id < firstId + _ring * 3 ? MoodSlot.values[(id - firstId) % 3] : null;

  static DateTime _time(DateTime day, int minute) => DateTime(day.year, day.month, day.day, minute ~/ 60, minute % 60);

  /// Was geplant und was entfernt wird. Von den bereits fälligen bleibt nur die jüngste unbeantwortete stehen.
  static ({List<({int id, DateTime at, DateTime until, DateTime day, MoodSlot slot})> schedule, List<int> cancel}) plan(MoveRepo repo, DateTime now) {
    final config = MoodConfig.of(repo.state);
    final entries = {for (final e in MoodLog.all(repo.state)) '${e.day}/${e.slot.name}'};
    final times = <({DateTime at, DateTime day, MoodSlot slot})>[];
    final cancel = <int>[];
    for (var offset = -1; offset <= days; offset++) {
      final day = DateTime(now.year, now.month, now.day + offset);
      for (final slot in MoodSlot.values) {
        final minute = config.minutes[slot.index];
        if (minute < 0) {
          cancel.add(idFor(day, slot));
        } else {
          times.add((at: _time(day, minute), day: day, slot: slot));
        }
      }
    }
    times.sort((a, b) => a.at.compareTo(b.at));
    final latestDue = times.lastIndexWhere((t) => !t.at.isAfter(now));
    final schedule = <({int id, DateTime at, DateTime until, DateTime day, MoodSlot slot})>[];
    for (final (i, t) in times.indexed) {
      final id = idFor(t.day, t.slot);
      final done = entries.contains('${MoodLog.dayKey(t.day)}/${t.slot.name}');
      if (done || i < latestDue) {
        cancel.add(id);
      } else if (t.at.isAfter(now)) {
        final until = i + 1 < times.length ? times[i + 1].at : t.at.add(const Duration(hours: 12));
        schedule.add((id: id, at: t.at, until: until, day: t.day, slot: t.slot));
      }
    }
    return (schedule: schedule, cancel: cancel);
  }

  /// Die jüngste fällige Abfrage, sofern noch offen und nicht älter als zwölf Stunden.
  static ({int id, DateTime day, MoodSlot slot})? due(MoveRepo repo, DateTime now) {
    final config = MoodConfig.of(repo.state);
    ({DateTime at, DateTime day, MoodSlot slot})? latest;
    for (var offset = -1; offset <= 0; offset++) {
      final day = DateTime(now.year, now.month, now.day + offset);
      for (final slot in MoodSlot.values) {
        final minute = config.minutes[slot.index];
        if (minute < 0) continue;
        final at = _time(day, minute);
        if (!at.isAfter(now) && (latest == null || at.isAfter(latest.at))) latest = (at: at, day: day, slot: slot);
      }
    }
    if (latest == null || now.difference(latest.at) >= const Duration(hours: 12)) return null;
    if (MoodLog.answered(repo.state, latest.day, latest.slot)) return null;
    return (id: idFor(latest.day, latest.slot), day: latest.day, slot: latest.slot);
  }

  /// Probemeldung zur Fehlersuche: sofort oder in einer Minute (über den Android-Wecker).
  static const testId = firstId + _ring * 3;

  static Future<void> test({required bool delayed}) async {
    final platform = Notices.instance.platform;
    await platform.init();
    final now = DateTime.now();
    final request = NoticeRequest(
      id: delayed ? testId + 1 : testId,
      title: 'Wie geht es dir?',
      body: delayed ? 'Probe: eine Minute später' : 'Probe: sofort',
      channel: NoticeChannel.mood,
      payload: {'k': 'mood', 'd': MoodLog.dayKey(now), 's': MoodSlot.at(now).name},
    );
    delayed ? await platform.schedule(request, now.add(const Duration(minutes: 1))) : await platform.show(request);
  }

  static Future<void> apply(MoveRepo repo) async {
    try {
      await repo.load();
      if (!repo.loaded) return;
      final platform = Notices.instance.platform;
      await platform.init();
      final p = plan(repo, DateTime.now());
      for (final id in p.cancel) {
        await platform.cancel(id);
      }
      for (final s in p.schedule) {
        await platform.schedule(
          NoticeRequest(
            id: s.id,
            title: 'Wie geht es dir?',
            body: '😀 😐 😣  ${s.slot.label}: kurz antippen.',
            channel: NoticeChannel.mood,
            payload: {'k': 'mood', 'd': MoodLog.dayKey(s.day), 's': s.slot.name},
            // Verschwindet spätestens, wenn die nächste Abfrage fällig ist: nichts stapelt sich.
            timeout: s.until.difference(s.at),
          ),
          s.at,
        );
      }
      // Damit der Hintergrundabgleich läuft und eine anderswo beantwortete Meldung hier verschwindet.
      if (p.schedule.isNotEmpty && stows.loggedIn) stows.moveActive.value = true;
    } on Object catch (e) {
      _log.warning('Befinden-Meldung nicht geplant: ${e.runtimeType}');
    }
  }

  static var _started = false;
  static Timer? _debounce;
  static String? _planned;

  static void start() {
    if (_started) return;
    _started = true;
    void later([Duration delay = const Duration(seconds: 3)]) {
      _debounce?.cancel();
      _debounce = Timer(delay, () => unawaited(apply(MoveService.repo)));
    }

    // Nur neu planen, wenn sich Zeiten oder Antworten geändert haben.
    MoveService.repo.addListener(() {
      final state = MoveService.repo.state;
      final now = '${MoodConfig.of(state).toJson()}|${MoodLog.all(state).map((e) => '${e.day}${e.slot.name}').join()}';
      if (now == _planned) return;
      _planned = now;
      later();
    });
    WidgetsBinding.instance.addObserver(_Resume(later));
    Timer.periodic(const Duration(hours: 6), (_) => later());
    later(const Duration(seconds: 20));
  }
}

class _Resume extends WidgetsBindingObserver {
  _Resume(this.run);
  final void Function() run;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Nach Reise und Zeitumstellung gelten wieder die Uhrzeiten am Ort.
    if (state == AppLifecycleState.resumed) run();
  }
}
