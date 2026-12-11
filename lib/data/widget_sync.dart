import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:logging/logging.dart';
import 'package:saber/data/agenda_widget.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/data/tasks/nextcloud_dav.dart';

/// Holt Termine und Aufgaben wie die Startseite und gibt sie an die Android-Widgets weiter.
abstract class WidgetSync {
  static final _log = Logger('WidgetSync');
  static Timer? _timer;
  static var _running = false;
  static var _again = false;

  /// Zeitraum in Tagen (wie die Startseite).
  static const days = 7;

  /// Termine und Aufgaben der gewählten Kalender und Listen (Zeitraum [from] bis [to]).
  static Future<({List<DavEvent> events, List<DavTask> tasks})> fetch(List<String> cals, List<String> lists, DateTime from, DateTime to) async {
    const limit = Duration(seconds: 15);
    final events = <DavEvent>[];
    final tasks = <DavTask>[];
    if (cals.isNotEmpty) {
      for (final c in await NextcloudDav.fetchCollections(NcKind.event).timeout(limit)) {
        if (!cals.contains(c.url.toString())) continue;
        events.addAll(await NextcloudDav.fetchEvents(c, from, to).timeout(limit));
      }
    }
    if (lists.isNotEmpty) {
      for (final c in await NextcloudDav.fetchCollections(NcKind.task).timeout(limit)) {
        if (!lists.contains(c.url.toString())) continue;
        tasks.addAll(await NextcloudDav.fetchOpenTasks(c).timeout(limit));
      }
    }
    events.sort((a, b) => a.start.compareTo(b.start));
    return (events: events, tasks: tasks);
  }

  /// Widgets bald neu füllen. Mehrere Änderungen kurz hintereinander ergeben einen Abruf.
  static void request({Duration delay = const Duration(seconds: 2)}) {
    if (kIsWeb || !Platform.isAndroid) return;
    _timer?.cancel();
    _timer = Timer(delay, () => unawaited(_run()));
  }

  static Future<void> _run() async {
    if (_running) {
      _again = true;
      return;
    }
    _running = true;
    try {
      await Future.wait([NextcloudDav.waitReady(), stows.dashCalendars.waitUntilRead(), stows.dashTaskLists.waitUntilRead()]);
      if (NextcloudDav.notReadyReason() != null) return;
      final cals = stows.dashCalendars.value;
      final lists = stows.dashTaskLists.value;
      if (cals.isEmpty && lists.isEmpty) return;
      final today = DateTime.now();
      final from = DateTime(today.year, today.month, today.day);
      final to = DateTime(from.year, from.month, from.day + days);
      final r = await fetch(cals, lists, from, to);
      stows.dashCache.value = jsonEncode({
        'e': [for (final e in r.events) e.toJson()],
        't': [for (final t in r.tasks) t.toJson()],
        's': DateTime.now().millisecondsSinceEpoch,
      });
      await AgendaWidget.push(r.events, r.tasks);
    } on Object catch (e) {
      _log.fine('Widget-Abgleich nicht möglich: $e');
    } finally {
      _running = false;
      if (_again) {
        _again = false;
        request();
      }
    }
  }
}
