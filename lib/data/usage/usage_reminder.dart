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
import 'package:saber/data/usage/usage_contract.dart';
import 'package:saber/data/usage/usage_data.dart';
import 'package:saber/data/usage/usage_model.dart';
import 'package:saber/data/usage/usage_service.dart';
import 'package:saber/data/usage/usage_tariff.dart';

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
      await _applyContracts(repo.state, platform, now);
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

  // ------------------------------------------------------------ Kündigung, Preisgarantie, Stichtag

  static const contractFirstId = 72400, _perTariff = 8, _maxTariffs = 12;
  static const _before = [56, 28, 14, 3, 0];

  /// Alle Termine je Vertrag. `until` = bis dahin lohnt das Nachholen.
  static List<({int id, DateTime at, DateTime until, String tariff, String text})> contractPlan(MoveState s, DateTime now) {
    final today = dayOf(now);
    final list = <({int id, DateTime at, DateTime until, String tariff, String text})>[];
    final tariffs = s.tariffs;
    DateTime at(DateTime day, [int hour = 10]) => DateTime(day.year, day.month, day.day, hour);
    for (var i = 0; i < tariffs.length && i < _maxTariffs; i++) {
      final t = tariffs[i];
      final base = contractFirstId + i * _perTariff;
      final name = '${t.group.label}-Vertrag';
      if (t.billingDay case var day?) {
        while (day.isBefore(today)) {
          day = addMonths(day, 12);
        }
        list.add((id: base + 7, at: at(day), until: at(day, 23), tariff: t.id, text: '${t.group.label}: Abrechnungsstichtag, bitte ablesen und melden'));
      }
      if (t.group == UsageGroup.water) continue;
      final status = contractStatus(t.contract, today);
      final last = status.lastDay;
      if (status.state == ContractState.open && last != null) {
        for (var k = 0; k < _before.length; k++) {
          final day = usageDay(last.year, last.month, last.day - _before[k]);
          final text = '$name: Kündigung bis ${usageDate(last)} (noch ${_before[k]} Tage)';
          list.add((id: base + k, at: at(day), until: at(last, 23), tariff: t.id, text: text));
        }
      }
      final price = priceReminder(t.contract, today);
      if (price != null && status.state != ContractState.cancelled) {
        final until = t.contract.priceUntil!;
        final latest = price.lastDay == null ? '' : ', Kündigung dafür bis ${usageDate(price.lastDay!)}';
        list.add((id: base + 5, at: at(price.remind), until: at(until, 23), tariff: t.id, text: '$name: Preisgarantie endet am ${usageDate(until)}$latest'));
      }
      final cancelled = t.contract.cancelled;
      if (cancelled != null && !t.contract.confirmed) {
        final day = usageDay(cancelled.year, cancelled.month, cancelled.day + 14);
        list.add((id: base + 6, at: at(day), until: at(usageDay(day.year, day.month, day.day + 30), 23), tariff: t.id, text: '$name: Die Kündigungsbestätigung fehlt noch'));
      }
    }
    return list;
  }

  static NoticeRequest contractRequest(int id, String text, String tariff, {bool decide = true}) => NoticeRequest(
    id: id,
    title: 'Vertrag',
    body: text,
    channel: NoticeChannel.usage,
    payload: {'k': 'v', 'c': tariff},
    actions: [
      if (decide) ...const [NoticeAction('usageCancelled', 'Gekündigt', opensApp: true), NoticeAction('usageKeep', 'Vertrag behalten', opensApp: true)],
      const NoticeAction('usageLater', 'Später', opensApp: true),
    ],
  );

  static Future<void> _applyContracts(MoveState s, NoticePlatform platform, DateTime now) async {
    await stows.usageContractShown.waitUntilRead();
    final plan = contractPlan(s, now);
    final shown = await platform.shownIds();
    final seen = stows.usageContractShown.value.split('|').toSet();
    // Je Vertrag nur der jüngste verpasste Termin.
    final missed = <String, ({int id, DateTime at, DateTime until, String tariff, String text})>{};
    for (final p in plan) {
      if (p.at.isAfter(now) || p.until.isBefore(now)) continue;
      final group = '${p.tariff}/${(p.id - contractFirstId) % _perTariff < _before.length ? 'k' : p.id}';
      if (missed[group] == null || p.at.isAfter(missed[group]!.at)) missed[group] = p;
    }
    final keep = {for (final p in missed.values) p.id};
    final future = {for (final p in plan) if (p.at.isAfter(now)) p.id};
    for (var id = contractFirstId; id < contractFirstId + _perTariff * _maxTariffs; id++) {
      if (!future.contains(id) && !(keep.contains(id) && shown.contains(id))) await platform.cancel(id);
    }
    bool decide(int id) => (id - contractFirstId) % _perTariff < _before.length;
    for (final p in plan) {
      if (p.at.isAfter(now)) await platform.schedule(contractRequest(p.id, p.text, p.tariff, decide: decide(p.id)), p.at);
    }
    for (final p in missed.values) {
      final key = '${p.tariff}/${dayKey(p.at)}/${p.id}';
      if (!seen.contains(key) && !shown.contains(p.id)) await platform.show(contractRequest(p.id, p.text, p.tariff, decide: decide(p.id)));
      seen.add(key);
    }
    stows.usageContractShown.value = (seen.toList()..removeWhere((e) => e.isEmpty)).reversed.take(100).join('|');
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
