import 'package:saber/data/prefs.dart';

/// Welche Meldungen als Fenster erscheinen: der Hauptschalter „Nicht stören“ und je Art ein Schalter.
/// Die Meldungen in der Android-Statusleiste bleiben davon unberührt.
enum PopupKind { mail, event, task, weather, news, apps }

abstract class PopupRules {
  static bool allows(PopupKind kind) => !stows.popupDnd.value && switch (kind) {
    PopupKind.mail => stows.popupMail.value,
    PopupKind.event => stows.popupEvents.value,
    PopupKind.task => stows.popupTasks.value,
    PopupKind.weather => stows.popupWeather.value,
    PopupKind.news => stows.popupNews.value,
    PopupKind.apps => stows.popupApps.value,
  };

  static Future<void> load() => Future.wait([
    for (final s in [stows.popupDnd, stows.popupMail, stows.popupEvents, stows.popupTasks, stows.popupWeather, stows.popupNews, stows.popupApps]) s.waitUntilRead(),
  ]);
}
