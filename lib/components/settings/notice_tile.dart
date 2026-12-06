import 'package:material_ui/material_ui.dart';
import 'package:saber/components/settings/battery_check_page.dart';
import 'package:saber/components/settings/settings_selection.dart';
import 'package:saber/data/battery_check.dart';
import 'package:saber/components/settings/settings_subtitle.dart';
import 'package:saber/components/settings/settings_switch.dart';
import 'package:saber/components/theming/adaptive_toggle_buttons.dart';
import 'package:saber/data/notify/notice_platform.dart';
import 'package:saber/data/notify/notices.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/pages/home/calendar_lab_page.dart';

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
          title: 'News: neue Artikel',
          subtitle:
              'Sammelmeldung über neue ungelesene Artikel der Lesestube, geprüft etwa '
              'alle 30 Minuten (Android erlaubt nicht öfter). Was du auf einem Gerät '
              'liest, verschwindet auch aus der Meldung der anderen.',
          icon: Icons.newspaper_outlined,
          pref: stows.noticeNews,
        ),
        if (BatteryCheck.supported)
          ListTile(
            key: const Key('open-battery-check'),
            leading: const Icon(Icons.battery_alert_outlined),
            title: const Text('Akku-Check'),
            subtitle: const Text('Was Feder im Hintergrund tut und wie Android Feder behandelt.'),
            onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const BatteryCheckPage())),
          ),
        ListTile(
          leading: const Icon(Icons.science_outlined),
          title: const Text('Kalender-Labor (Phase 0)'),
          subtitle: const Text('Prüft UID-Erhalt, Einladungs-Mails und exakte Alarme.'),
          onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const CalendarLabPage())),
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
          body: 'So melden sich Termine, Aufgaben und neue News.',
          channel: NoticeChannel.calendar,
        ),
      );
    } on Object catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('Meldung nicht möglich: $e')));
    }
  }
}
