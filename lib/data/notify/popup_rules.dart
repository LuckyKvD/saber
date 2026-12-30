import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:saber/data/launcher/launcher_api.dart';
import 'package:saber/data/launcher/message_alert.dart';
import 'package:saber/data/prefs.dart';

/// Welche Meldungen als Fenster erscheinen: der Hauptschalter „Nicht stören“ und je Art ein Schalter.
/// Die Meldungen in der Android-Statusleiste bleiben davon unberührt.
enum PopupKind { mail, event, task, weather, news, apps, birthday, week, usage, mood }

abstract class PopupRules {
  static bool allows(PopupKind kind) => !stows.popupDnd.value && switch (kind) {
    PopupKind.mail => stows.popupMail.value,
    PopupKind.event => stows.popupEvents.value,
    PopupKind.task => stows.popupTasks.value,
    PopupKind.weather => stows.popupWeather.value,
    PopupKind.news => stows.popupNews.value,
    PopupKind.apps => stows.popupApps.value,
    PopupKind.birthday => stows.popupBirthdays.value,
    PopupKind.week => stows.popupWeek.value,
    PopupKind.usage => stows.popupUsage.value,
    PopupKind.mood => stows.popupMood.value,
  };

  static Future<void> load() => Future.wait([
    for (final s in [stows.popupDnd, stows.popupMail, stows.popupEvents, stows.popupTasks, stows.popupWeather, stows.popupNews, stows.popupApps, stows.popupBirthdays, stows.popupWeek, stows.popupUsage, stows.popupMood]) s.waitUntilRead(),
  ]);

  static var _started = false;

  /// Gibt die Schalter an Android weiter und hält sie dort aktuell.
  static Future<void> start() async {
    await load();
    await Future.wait([stows.popupLockContent.waitUntilRead(), stows.messageAlertApps.waitUntilRead()]);
    if (!_started) {
      _started = true;
      for (final s in <Listenable>[stows.popupDnd, stows.popupMail, stows.popupEvents, stows.popupTasks, stows.popupWeather, stows.popupNews, stows.popupApps, stows.popupBirthdays, stows.popupWeek, stows.popupUsage, stows.popupMood, stows.popupLockContent, stows.messageAlertApps]) {
        s.addListener(() => unawaited(push()));
      }
    }
    await push();
  }

  static Future<void> push() => LauncherApi.setPopupConfig(
    [for (final k in PopupKind.values) if (allows(k)) k.name],
    MessageApps.parse(stows.messageAlertApps.value),
    lockContent: stows.popupLockContent.value,
  );
}
