import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

/// Kanäle der Benachrichtigungen.
enum NoticeChannel {
  calendar('feder_termine', 'Termine und Aufgaben', 'Erinnerungen an Termine und fällige Aufgaben'),
  news('feder_news', 'News', 'Neue Artikel aus der Lesestube'),
  mail('feder_mail', 'E-Mail', 'Neue E-Mails in den Posteingängen'),
  weather('feder_wetter', 'Wetterwarnungen', 'Frost und Regen für gemerkte Orte'),
  briefing('feder_briefing', 'Briefing', 'Tages-, Wochen- und Monatsbriefing, das du selbst abrufst'),
  birthday('feder_geburtstag', 'Geburtstage', 'Geburtstage deiner Kontakte'),
  week('feder_wochenplan', 'Wochenplan', 'Montags: Rückblick und Vorschläge für die Woche'),
  mood('feder_befinden_dringend', 'Befinden (auffällig)', 'Kurze Frage, wie es dir geht'),
  usage('feder_verbrauch', 'Verbrauch', 'Zählerstände zum Monatsende'),
  diary('feder_tagebuch', 'Tagebuch', 'Einmal am Tag ein früherer Tag zum Nachlesen');

  const NoticeChannel(this.id, this.label, this.description);
  final String id, label, description;
}

/// Schaltfläche in einer Meldung.
class NoticeAction {
  const NoticeAction(this.id, this.label, {this.opensApp = false});
  final String id, label;

  /// Öffnet Feder beim Antippen (nötig, wenn die Aktion ein anderes Programm startet).
  final bool opensApp;
}

/// Inhalt einer Meldung. [payload] ist JSON und kommt beim Antippen zurück.
class NoticeRequest {
  const NoticeRequest({
    required this.id,
    required this.title,
    required this.body,
    required this.channel,
    this.payload = const {},
    this.timeout,
    this.actions = const [],
    this.lines = const [],
    this.group,
    this.quiet = false,
    this.persistent = false,
  });

  /// Danach verschwindet die Meldung von selbst.
  final Duration? timeout;
  final int id;
  final String title, body;
  final NoticeChannel channel;
  final Map<String, Object?> payload;
  final List<NoticeAction> actions;

  /// Zusatzzeilen (Liste der Artikeltitel).
  final List<String> lines;
  final String? group;

  /// Aktualisiert eine bestehende Meldung ohne erneuten Ton.
  final bool quiet;

  /// Bleibt nach dem Antippen stehen (nur Wischen entfernt sie).
  final bool persistent;
}

/// Antippen einer Meldung oder einer ihrer Schaltflächen.
typedef NoticeTap = FutureOr<void> Function(Map<String, Object?> payload, String? actionId);

/// Schnittstelle zur Plattform. In Tests ersetzt eine Attrappe sie.
abstract class NoticePlatform {
  Future<void> init({NoticeTap? onTap});
  Future<bool> requestPermission();
  Future<bool> enabled();

  /// Darf Feder exakte Alarme setzen? (`null`: unbekannt)
  Future<bool?> canScheduleExact();
  Future<void> show(NoticeRequest r);
  Future<void> schedule(NoticeRequest r, DateTime when);
  Future<void> cancel(int id);

  /// Meldung, deren Antippen die App gestartet hat (App war beendet); sonst `null`.
  Future<({Map<String, Object?> payload, String? actionId})?> launchTap() async => null;

  /// Ids der aktuell angezeigten Meldungen.
  Future<Set<int>> shownIds();
}

Map<String, Object?> decodeNoticePayload(String? raw) {
  if (raw == null || raw.isEmpty) return const {};
  try {
    final j = jsonDecode(raw);
    if (j is Map) return {for (final e in j.entries) e.key.toString(): e.value};
  } on FormatException {
    // unlesbare Nutzlast: wie keine behandeln
  }
  return const {};
}

/// Echte Meldungen über `flutter_local_notifications`.
class LocalNoticePlatform implements NoticePlatform {
  LocalNoticePlatform({this.onBackground});

  /// Einstieg für Schaltflächen ohne laufende App (muss eine Top-Level-Funktion sein).
  final DidReceiveBackgroundNotificationResponseCallback? onBackground;

  final _plugin = FlutterLocalNotificationsPlugin();
  var _ready = false;

  @override
  Future<void> init({NoticeTap? onTap}) async {
    if (_ready) return;
    tzdata.initializeTimeZones();
    tz.setLocalLocation(tz.UTC);
    await _plugin.initialize(
      settings: const InitializationSettings(android: AndroidInitializationSettings('@mipmap/ic_launcher')),
      onDidReceiveNotificationResponse: onTap == null
          ? null
          : (r) => onTap(decodeNoticePayload(r.payload), r.actionId),
      onDidReceiveBackgroundNotificationResponse: onBackground,
    );
    _ready = true;
  }

  AndroidFlutterLocalNotificationsPlugin? get _android =>
      _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();

  @override
  Future<({Map<String, Object?> payload, String? actionId})?> launchTap() async {
    final d = await _plugin.getNotificationAppLaunchDetails();
    final r = d?.notificationResponse;
    if (d == null || !d.didNotificationLaunchApp || r == null) return null;
    return (payload: decodeNoticePayload(r.payload), actionId: r.actionId);
  }

  @override
  Future<bool> requestPermission() async => await _android?.requestNotificationsPermission() ?? false;

  @override
  Future<bool> enabled() async => await _android?.areNotificationsEnabled() ?? false;

  @override
  Future<bool?> canScheduleExact() async => _android?.canScheduleExactNotifications();

  NotificationDetails _details(NoticeRequest r) => NotificationDetails(
    android: AndroidNotificationDetails(
      r.channel.id,
      r.channel.label,
      channelDescription: r.channel.description,
      importance: r.channel == NoticeChannel.calendar || r.channel == NoticeChannel.mood ? Importance.high : (r.channel == NoticeChannel.briefing ? Importance.low : Importance.defaultImportance),
      priority: r.channel == NoticeChannel.calendar || r.channel == NoticeChannel.mood ? Priority.high : Priority.defaultPriority,
      category: switch (r.channel) {
        // Daran erkennt das Meldefenster Termin, Aufgabe oder sonstige Erinnerung.
        NoticeChannel.calendar => switch (r.payload['k']) {
          'e' => AndroidNotificationCategory.event,
          't' => AndroidNotificationCategory.reminder,
          _ => AndroidNotificationCategory.recommendation,
        },
        NoticeChannel.mail => AndroidNotificationCategory.email,
        NoticeChannel.news => AndroidNotificationCategory.social,
        NoticeChannel.weather => AndroidNotificationCategory.status,
        NoticeChannel.briefing => AndroidNotificationCategory.status,
        NoticeChannel.birthday => AndroidNotificationCategory.event,
        NoticeChannel.week => AndroidNotificationCategory.recommendation,
        NoticeChannel.mood => AndroidNotificationCategory.recommendation,
        NoticeChannel.usage => AndroidNotificationCategory.recommendation,
        NoticeChannel.diary => AndroidNotificationCategory.recommendation,
      },
      // Mails: auf dem gesperrten Bildschirm nur „neue E-Mail“, ohne Absender/Betreff.
      visibility: r.channel == NoticeChannel.mail || r.channel == NoticeChannel.birthday || r.channel == NoticeChannel.week || r.channel == NoticeChannel.mood || r.channel == NoticeChannel.diary ? NotificationVisibility.private : null,
      groupKey: r.group,
      timeoutAfter: r.timeout?.inMilliseconds,
      onlyAlertOnce: r.quiet,
      autoCancel: !r.persistent,
      styleInformation: r.lines.isEmpty
          ? BigTextStyleInformation(r.body)
          : InboxStyleInformation(r.lines, contentTitle: r.title, summaryText: r.body),
      actions: [
        for (final a in r.actions) AndroidNotificationAction(a.id, a.label, cancelNotification: true, showsUserInterface: a.opensApp),
      ],
    ),
  );

  @override
  Future<void> show(NoticeRequest r) => _plugin.show(
    id: r.id,
    title: r.title,
    body: r.body,
    notificationDetails: _details(r),
    payload: jsonEncode(r.payload),
  );

  @override
  Future<void> schedule(NoticeRequest r, DateTime when) async {
    Future<void> go(AndroidScheduleMode mode) => _plugin.zonedSchedule(
      id: r.id,
      title: r.title,
      body: r.body,
      scheduledDate: tz.TZDateTime.from(when.toUtc(), tz.UTC),
      notificationDetails: _details(r),
      androidScheduleMode: mode,
      payload: jsonEncode(r.payload),
    );
    try {
      await go(AndroidScheduleMode.exactAllowWhileIdle);
    } on PlatformException {
      // Ohne Erlaubnis für exakte Alarme: ungefähre Zeit (kann wenige Minuten abweichen).
      await go(AndroidScheduleMode.inexactAllowWhileIdle);
    }
  }

  @override
  Future<void> cancel(int id) => _plugin.cancel(id: id);

  @override
  Future<Set<int>> shownIds() async => {
    for (final n in await _android?.getActiveNotifications() ?? const <ActiveNotification>[])
      if (n.id != null) n.id!,
  };
}
