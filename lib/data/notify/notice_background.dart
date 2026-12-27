import 'dart:async';

import 'package:flutter_local_notifications/flutter_local_notifications.dart' show NotificationResponse;
import 'package:logging/logging.dart';
import 'package:saber/data/birthdays/birthday_service.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/flavor_config.dart';
import 'package:saber/data/notify/notice_platform.dart';
import 'package:saber/data/notify/notices.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/data/tasks/nextcloud_dav.dart';

final _log = Logger('NoticeBackground');

/// Auftragsname des Widget-Hakens: „feder-done|<Adresse der Aufgabe>“ (Android setzt ihn selbst, s. AgendaWidgets.kt).
const widgetDonePrefix = 'feder-done|';

/// Adresse der Aufgabe aus dem Auftragsnamen, sonst `null`.
String? widgetDoneHref(String task) => task.startsWith(widgetDonePrefix) && task.length > widgetDonePrefix.length ? task.substring(widgetDonePrefix.length) : null;

/// Haken im Widget: Aufgabe in Nextcloud erledigen. `false` = später noch einmal versuchen.
Future<bool> runWidgetDone(String href, {Future<void> Function(String href)? complete}) async {
  try {
    if (complete == null) {
      await prepareNoticeIsolate();
      await NextcloudDav.waitReady();
    }
    await (complete ?? (h) => NextcloudDav.updateTask(DavTask(title: '', href: h), complete: true))(href);
    return true;
  } on Object catch (e, st) {
    _log.warning('Widget-Haken fehlgeschlagen: $e', e, st);
    return false;
  }
}

/// Grundausstattung für Läufe ohne Oberfläche: Einstellungen lesen und die
/// Dateiablage öffnen (für die Bestätigungsdatei). Mehrfaches Aufrufen ist harmlos.
Future<void> prepareNoticeIsolate() async {
  FlavorConfig.setupFromEnvironment();
  await Future.wait([
    FileManager.init(),
    stows.url.waitUntilRead(),
    stows.username.waitUntilRead(),
    stows.ncPassword.waitUntilRead(),
    stows.key.waitUntilRead(),
    stows.allowInsecureConnections.waitUntilRead(),
    stows.dashCalendars.waitUntilRead(),
    stows.dashTaskLists.waitUntilRead(),
    stows.noticeEvents.waitUntilRead(),
    stows.noticeTasks.waitUntilRead(),
    stows.noticeNews.waitUntilRead(),
    stows.noticeEventLead.waitUntilRead(),
    stows.pdfDeviceId.waitUntilRead(),
  ]);
}

/// Der 30-Minuten-Lauf: Termine/Aufgaben neu planen, News prüfen.
Future<bool> runNoticeBackground() async {
  try {
    await prepareNoticeIsolate();
    final n = Notices.instance;
    await n.init();
    n.onPlanBirthdays = BirthdayService.instance.plan;
    await n.runAll();
    return true;
  } on Object catch (e, st) {
    _log.warning('Meldungen im Hintergrund fehlgeschlagen: $e', e, st);
    return false;
  }
}

/// Schaltfläche in einer Meldung gedrückt, ohne dass die App läuft (eigener
/// Isolate): Einstellungen laden, Meldungen anbinden, Aktion ausführen.
@pragma('vm:entry-point')
Future<void> noticeBackgroundResponse(NotificationResponse r) async {
  try {
    await prepareNoticeIsolate();
    final n = Notices.instance;
    await n.platform.init();
    await n.handleTap(decodeNoticePayload(r.payload), r.actionId);
  } on Object catch (e, st) {
    _log.warning('Meldungs-Aktion im Hintergrund fehlgeschlagen: $e', e, st);
  }
}
