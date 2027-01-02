import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:saber/components/settings/battery_check_page.dart';
import 'package:saber/components/settings/settings_selection.dart';
import 'package:saber/data/android_calendar_mirror.dart';
import 'package:saber/data/battery_check.dart';
import 'package:saber/data/launcher/launcher_api.dart';
import 'package:saber/data/tasks/nextcloud_dav.dart';
import 'package:saber/components/settings/settings_subtitle.dart';
import 'package:saber/components/settings/settings_switch.dart';
import 'package:saber/components/theming/adaptive_toggle_buttons.dart';
import 'package:saber/data/notify/notice_platform.dart';
import 'package:saber/data/notify/notices.dart';
import 'package:saber/data/prefs.dart';

/// Einstellungen für Benachrichtigungen (Termine, Aufgaben, neue News).
class NoticeSettingsTile extends StatelessWidget {
  const NoticeSettingsTile({super.key});

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        const SettingsSubtitle(subtitle: 'Benachrichtigungen'),
        SettingsSwitch(
          title: 'Termine: Erinnerung',
          subtitle:
              'Meldung kurz vor jedem Termin aus den Kalendern, die auf der Startseite '
              'gewählt sind. Hat ein Termin eigene Erinnerungen (im Kalender einstellbar), '
              'gelten diese; sonst der Vorlauf unten. Ganztägige Termine ohne eigene '
              'Erinnerung melden sich morgens um 8 Uhr.',
          icon: Icons.event_available_outlined,
          pref: stows.noticeEvents,
        ),
        SettingsSelection<int>(
          title: 'Vorlauf vor dem Termin (Minuten)',
          icon: Icons.timer_outlined,
          pref: stows.noticeEventLead,
          optionsWidth: 56,
          options: const [
            ToggleButtonsOption(5, Text('5')),
            ToggleButtonsOption(15, Text('15')),
            ToggleButtonsOption(30, Text('30')),
            ToggleButtonsOption(60, Text('60')),
          ],
        ),
        SettingsSwitch(
          title: 'Aufgaben: Fälligkeit',
          subtitle:
              'Meldung zur Fälligkeit (mit Uhrzeit zur Uhrzeit, sonst um 8 Uhr) für '
              'die Aufgabenlisten der Startseite. „Erledigt“ in der Meldung schließt '
              'die Aufgabe in Nextcloud, also auf allen Geräten.',
          icon: Icons.task_alt_outlined,
          pref: stows.noticeTasks,
        ),
        SettingsSwitch(
          title: 'Erinnerungsfenster in der App',
          subtitle:
              'Ist Feder offen, wenn ein Termin oder eine Aufgabe fällig wird, öffnet sich '
              'ein Fenster in der Mitte: OK, Erledigt (Aufgaben) oder Verschieben (10 Min., '
              '30 Min., 1 Std., morgen früh).',
          icon: Icons.notifications_active_outlined,
          pref: stows.noticeDialog,
        ),
        SettingsSwitch(
          title: 'Geburtstage: Meldung',
          subtitle: 'Geburtstage deiner Kontakte, mit Fenster und Konfetti. Die Uhrzeit wählst du darunter.',
          icon: Icons.cake_outlined,
          pref: stows.noticeBirthdays,
        ),
        const _BirthdayTimeTile(),
        SettingsSwitch(
          title: 'Tagebuch: ein Tag am Tag',
          subtitle: 'Einmal täglich ein zufälliger früherer Eintrag zum Nachlesen. In der Meldung steht nur das Datum.',
          icon: Icons.auto_stories_outlined,
          pref: stows.noticeDiary,
        ),
        ValueListenableBuilder(
          valueListenable: stows.noticeDiaryMinute,
          builder: (context, minute, _) => ListTile(
            key: const Key('diary-notice-time'),
            leading: const Icon(Icons.schedule_outlined),
            title: const Text('Tagebuch-Meldung: Uhrzeit'),
            subtitle: Text('${minute ~/ 60}:${(minute % 60).toString().padLeft(2, '0')} Uhr'),
            onTap: () async {
              final picked = await showTimePicker(context: context, initialTime: TimeOfDay(hour: minute ~/ 60, minute: minute % 60));
              if (picked != null) stows.noticeDiaryMinute.value = picked.hour * 60 + picked.minute;
            },
          ),
        ),
        SettingsSwitch(
          title: 'Wochenplan: Meldung am Montag',
          subtitle: 'Vorschläge und Rückblick, sobald du Vorhaben angelegt oder den KI-Wochenplan eingeschaltet hast.',
          icon: Icons.event_note_outlined,
          pref: stows.noticeWeek,
        ),
        const _WeekTimeTile(),
        const SettingsSubtitle(subtitle: 'Meldefenster'),
        const _OverlayTile(),
        SettingsSwitch(
          title: 'Sperrbildschirm: Inhalt zeigen',
          subtitle: 'Aus: Auf dem gesperrten Bildschirm steht nur die Art der Meldung, ohne Absender und Text.',
          icon: Icons.lock_outline,
          pref: stows.popupLockContent,
        ),
        SettingsSwitch(title: 'Fenster: E-Mail', subtitle: 'Mit Antworten, Weiterleiten, Öffnen und Später.', icon: Icons.mail_outline, pref: stows.popupMail),
        SettingsSwitch(title: 'Fenster: Termine', subtitle: 'Braucht das Erinnerungsfenster.', icon: Icons.event_outlined, pref: stows.popupEvents),
        SettingsSwitch(title: 'Fenster: Aufgaben', subtitle: 'Braucht das Erinnerungsfenster.', icon: Icons.task_alt_outlined, pref: stows.popupTasks),
        SettingsSwitch(title: 'Fenster: Wetter', subtitle: 'Frost, Regen und starker Temperaturwechsel am Standort, auch über anderen Apps. Braucht die Wetterwarnungen.', icon: Icons.thunderstorm_outlined, pref: stows.popupWeather),
        SettingsSwitch(title: 'Fenster: News', subtitle: 'Neue Artikel der Lesestube. Braucht „News: neue Artikel“.', icon: Icons.newspaper_outlined, pref: stows.popupNews),
        SettingsSwitch(title: 'Fenster: Geburtstage', subtitle: 'Mit viel Konfetti.', icon: Icons.cake_outlined, pref: stows.popupBirthdays),
        SettingsSwitch(title: 'Fenster: Wochenplan', subtitle: 'Montags.', icon: Icons.event_note_outlined, pref: stows.popupWeek),
        SettingsSwitch(title: 'Fenster: Zählerstände', subtitle: 'Zum Monatsende.', icon: Icons.speed_outlined, pref: stows.popupUsage),
        SettingsSwitch(title: 'Fenster: Befinden', subtitle: 'Die Abfrage, wie es dir geht.', icon: Icons.mood, pref: stows.popupMood),
        SettingsSwitch(title: 'Fenster: andere Apps', subtitle: 'Die Apps, die du dafür ausgewählt hast.', icon: Icons.chat_bubble_outline, pref: stows.popupApps),
        SettingsSwitch(
          title: 'News: neue Artikel',
          subtitle:
              'Sammelmeldung über neue ungelesene Artikel der Lesestube, geprüft etwa '
              'alle 30 Minuten (Android erlaubt nicht öfter). Was du auf einem Gerät '
              'liest, verschwindet auch aus der Meldung der anderen.',
          icon: Icons.newspaper_outlined,
          pref: stows.noticeNews,
        ),
        if (AndroidCalendarMirror.supported) const _MirrorTile(),
        if (BatteryCheck.supported)
          ListTile(
            key: const Key('open-battery-check'),
            leading: const Icon(Icons.battery_alert_outlined),
            title: const Text('Akku-Check'),
            subtitle: const Text('Was Feder im Hintergrund tut und wie Android Feder behandelt.'),
            onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const BatteryCheckPage())),
          ),
        ListTile(
          leading: const Icon(Icons.notifications_active_outlined),
          title: const Text('Testmeldung senden'),
          subtitle: const Text(
            'Fragt bei Bedarf die Erlaubnis von Android ab und zeigt eine Probe-Meldung.',
          ),
          onTap: () => _test(context),
        ),
      ],
    );
  }

  Future<void> _test(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final n = Notices.instance;
      await n.init();
      var ok = await n.platform.enabled();
      if (!ok) ok = await n.platform.requestPermission();
      if (!ok) {
        messenger.showSnackBar(
          const SnackBar(
            content: Text('Android blockiert Meldungen für Feder. In den Android-Einstellungen unter Apps → Feder → Benachrichtigungen erlauben.'),
          ),
        );
        return;
      }
      await n.platform.show(
        const NoticeRequest(
          id: 2,
          title: 'Feder-Testmeldung',
          body: 'So melden sich Termine, Aufgaben und neue News. „Navigation“ öffnet Google Maps mit Mainz Hauptbahnhof.',
          channel: NoticeChannel.calendar,
          payload: {'k': 'e', 'key': 'test', 't': 'Feder-Testmeldung', 'b': '', 'loc': 'Mainz Hauptbahnhof'},
          actions: [
            NoticeAction('ok', 'OK'),
            NoticeAction('snooze', '10 Min.'),
            NoticeAction('nav', 'Navigation', opensApp: true),
          ],
        ),
      );
    } on Object catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('Meldung nicht möglich: $e')));
    }
  }
}

/// Schalter: Termine in den Android-Kalender spiegeln (Android Auto, Google Maps u. a. lesen ihn).
class _MirrorTile extends StatefulWidget {
  const _MirrorTile();

  @override
  State<_MirrorTile> createState() => _MirrorTileState();
}

class _MirrorTileState extends State<_MirrorTile> {
  bool _busy = false;

  Future<void> _set(bool on) async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    try {
      if (!on) {
        stows.mirrorCalendar.value = false;
        await AndroidCalendarMirror.remove();
        return;
      }
      if (!await AndroidCalendarMirror.requestPermission()) {
        messenger.showSnackBar(const SnackBar(content: Text('Ohne Kalender-Erlaubnis kann Feder keine Termine in den Android-Kalender legen.')));
        return;
      }
      stows.mirrorCalendar.value = true;
      var n = 0;
      try {
        await NextcloudDav.waitReady();
        final r = await Notices.instance.sources.calendar();
        n = await AndroidCalendarMirror.push(r.events);
      } on Object {
        // Der nächste Abruf der Startseite füllt den Kalender.
      }
      messenger.showSnackBar(SnackBar(content: Text(n > 0 ? '$n Termine in den Android-Kalender „Feder“ gelegt.' : 'Eingeschaltet. Die Termine folgen beim nächsten Abruf der Startseite.')));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: stows.mirrorCalendar,
    builder: (context, _) => SwitchListTile(
      key: const Key('mirror-android-calendar'),
      secondary: const Icon(Icons.directions_car_outlined),
      title: const Text('Termine in den Android-Kalender spiegeln'),
      subtitle: const Text(
        'Legt die Termine der Startseite (nächste Tage, nur Lesen) in einen eigenen Kalender „Feder“ auf dem Gerät. '
        'So sieht sie auch der Kalender in Android Auto (mit Navigation zum Ort). Einweg: Änderungen dort kommen nicht zurück. '
        'Zeigst du schon einen Nextcloud-Kalender per DAVx5 an, erscheinen Termine doppelt.',
      ),
      value: stows.mirrorCalendar.value,
      onChanged: _busy ? null : _set,
    ),
  );
}

class _OverlayTile extends StatefulWidget {
  const _OverlayTile();

  @override
  State<_OverlayTile> createState() => _OverlayTileState();
}

class _OverlayTileState extends State<_OverlayTile> with WidgetsBindingObserver {
  var _ok = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_load());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_load());
  }

  Future<void> _load() async {
    final ok = await LauncherApi.canOverlay();
    if (mounted) setState(() => _ok = ok);
  }

  @override
  Widget build(BuildContext context) => _ok
      ? const SizedBox.shrink()
      : ListTile(
          leading: const Icon(Icons.warning_amber_outlined),
          title: const Text('Fenster im Hintergrund freigeben'),
          subtitle: const Text('Android braucht „Über anderen Apps einblenden“ für Feder. Antippen öffnet die Einstellung.'),
          onTap: () => unawaited(LauncherApi.openOverlaySettings()),
        );
}

class _BirthdayTimeTile extends StatelessWidget {
  const _BirthdayTimeTile();

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: stows.birthdayMinute,
    builder: (context, minute, _) => ListTile(
      key: const Key('birthday-time'),
      leading: const Icon(Icons.schedule_outlined),
      title: const Text('Geburtstage: Uhrzeit'),
      subtitle: Text('${minute ~/ 60}:${(minute % 60).toString().padLeft(2, '0')} Uhr'),
      onTap: () async {
        final picked = await showTimePicker(context: context, initialTime: TimeOfDay(hour: minute ~/ 60, minute: minute % 60));
        if (picked != null) stows.birthdayMinute.value = picked.hour * 60 + picked.minute;
      },
    ),
  );
}

class _WeekTimeTile extends StatelessWidget {
  const _WeekTimeTile();

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: stows.weekPlanMinute,
    builder: (context, minute, _) => ListTile(
      key: const Key('week-time'),
      leading: const Icon(Icons.schedule_outlined),
      title: const Text('Wochenplan: Uhrzeit (montags)'),
      subtitle: Text('${minute ~/ 60}:${(minute % 60).toString().padLeft(2, '0')} Uhr'),
      onTap: () async {
        final picked = await showTimePicker(context: context, initialTime: TimeOfDay(hour: minute ~/ 60, minute: minute % 60));
        if (picked != null) stows.weekPlanMinute.value = picked.hour * 60 + picked.minute;
      },
    ),
  );
}
