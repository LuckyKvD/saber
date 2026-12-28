/// Erinnerung zum Monatsende: am letzten Tag und danach täglich bis zum 5., nur für noch fehlende Zähler.
/// Die Meldung nennt nur die Gruppen, nie Stände.
library;

import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:logging/logging.dart';
import 'package:saber/data/move/move_repo.dart';
import 'package:saber/data/move/move_state.dart';
import 'package:saber/data/notify/notice_platform.dart';
import 'package:saber/data/notify/notices.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/data/usage/usage_data.dart';
import 'package:saber/data/usage/usage_model.dart';
import 'package:saber/data/usage/usage_service.dart';

typedef UsageDue = ({int id, DateTime at, String month, Set<UsageMeter> missing});

abstract class UsageReminder {
  static final _log = Logger('Verbrauch');
  static const firstId = 72200, _perMonth = 8, followDays = 5, defaultMinute = 18 * 60, testId = 72299;

  static int minuteOf(MoveState s) => (s.value('remind') as num?)?.toInt() ?? defaultMinute;

  static int _id(DateTime end, int index) => firstId + (end.year * 12 + end.month) % 12 * _perMonth + index;

  static String monthKey(DateTime end) => '${end.year}-${end.month.toString().padLeft(2, '0')}';

  /// Zähler, die für das Monatsende [end] noch fehlen. Nur Zähler, die überhaupt benutzt werden.
  static Set<UsageMeter> missing(MoveState s, DateTime end, [List<Reading>? all]) {
    final readings = all ?? s.readings;
    final from = usageDay(end.year, end.month, end.day - 3);
    final until = usageDay(end.year, end.month, end.day + followDays);
    final used = {for (final r in readings) r.meter};
    final done = {for (final r in readings) if (!r.day.isBefore(from) && !r.day.isAfter(until)) r.meter};
    return used.difference(done).difference(s.skipped(monthKey(end)));
  }

  static String body(Set<UsageMeter> meters) => 'Verbrauch erfassen: ${[for (final g in UsageGroup.values) if (meters.any((m) => m.group == g)) g.label].join(', ')}';

  /// Alle Termine vom Vormonat bis drei Monatsenden voraus; `missing` leer = dort nichts mehr zu tun.
  static List<UsageDue> plan(MoveState s, DateTime now) {
    final readings = s.readings;
    final minute = minuteOf(s);
    final list = <UsageDue>[];
    for (var offset = -1; offset <= 2; offset++) {
      final end = DateTime(now.year, now.month + offset + 1, 0);
      final open = missing(s, usageDay(end.year, end.month, end.day), readings);
      for (var i = 0; i <= followDays; i++) {
        list.add((id: _id(end, i), at: DateTime(end.year, end.month, end.day + i, minute ~/ 60, minute % 60), month: monthKey(end), missing: open));
      }
    }
    return list;
  }

  static NoticeRequest request(int id, Set<UsageMeter> meters, String month) => NoticeRequest(
    id: id,
    title: 'Zählerstände',
    body: body(meters),
    channel: NoticeChannel.usage,
    payload: {'k': 'v', 'z': meters.map((m) => m.name).join(','), 'mo': month},
    actions: const [NoticeAction('usageOpen', 'Jetzt erfassen', opensApp: true), NoticeAction('usageLater', 'Später', opensApp: true)],
  );

  static Set<UsageMeter> metersOf(Object? payload) => {
    for (final name in '${payload ?? ''}'.split(','))
      if (UsageMeter.byName(name) case final m?) m,
  };

  static Future<void> apply(MoveRepo repo, {DateTime? at}) async {
    try {
      await stows.noticeUsage.waitUntilRead();
      await stows.usageLater.waitUntilRead();
      await stows.usageShown.waitUntilRead();
      await repo.load();
      if (!repo.loaded) return;
      final platform = Notices.instance.platform;
      await platform.init();
      final now = at ?? DateTime.now();
      final all = plan(repo.state, now);
      final shown = await platform.shownIds();
      final later = DateTime.fromMillisecondsSinceEpoch(stows.usageLater.value);
      final on = stows.noticeUsage.value;
      UsageDue? current;
      for (final d in all) {
        if (on && d.missing.isNotEmpty && !d.at.isAfter(now)) {
          final last = DateTime(d.at.year, d.at.month, d.at.day);
          // Jüngster fälliger Termin innerhalb der letzten 24 Stunden (Nachholen).
          if (now.difference(d.at) < const Duration(hours: 24) && (current == null || last.isAfter(current.at))) current = d;
        }
      }
      for (final d in all) {
        if (!on || d.missing.isEmpty) {
          await platform.cancel(d.id);
        } else if (d.at.isAfter(now) && d.at.isAfter(later)) {
          await platform.schedule(request(d.id, d.missing, d.month), d.at);
        } else if (d.id != current?.id && shown.contains(d.id)) {
          await platform.cancel(d.id);
        }
      }
      // „Später“: einmal zum gewählten Zeitpunkt.
      final snoozed = all.where((d) => d.missing.isNotEmpty && !d.at.isAfter(later)).lastOrNull;
      if (on && snoozed != null && later.isAfter(now)) {
        await platform.schedule(request(snoozed.id, snoozed.missing, snoozed.month), later);
      } else if (current != null && !later.isAfter(now)) {
        final today = '${current.month}/${current.at.day}';
        if (stows.usageShown.value != today && !shown.contains(current.id)) await platform.show(request(current.id, current.missing, current.month));
        stows.usageShown.value = today;
      }
      // Damit eine anderswo erfasste Ablesung die Meldung hier entfernt.
      if (on && all.any((d) => d.missing.isNotEmpty) && stows.loggedIn) stows.moveActive.value = true;
    } on Object catch (e) {
      _log.warning('Verbrauchs-Erinnerung nicht geplant: ${e.runtimeType}');
    }
  }

  static Future<void> test() async {
    final platform = Notices.instance.platform;
    await platform.init();
    await platform.requestPermission();
    await platform.show(request(testId, {...UsageMeter.values}, ''));
  }

  static var _started = false;
  static Timer? _debounce;

  static void start() {
    if (_started) return;
    _started = true;
    void later([Duration delay = const Duration(seconds: 3)]) {
      _debounce?.cancel();
      _debounce = Timer(delay, () => unawaited(apply(UsageService.repo)));
    }

    UsageService.repo.addListener(later);
    stows.noticeUsage.addListener(later);
    WidgetsBinding.instance.addObserver(_Resume(later));
    Timer.periodic(const Duration(hours: 6), (_) => later());
    later(const Duration(seconds: 25));
  }
}

class _Resume extends WidgetsBindingObserver {
  _Resume(this.run);
  final void Function() run;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) run();
  }
}
