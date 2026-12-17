import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:saber/components/settings/settings_button.dart';
import 'package:saber/components/settings/settings_switch.dart';
import 'package:saber/data/launcher/launcher_api.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/pages/launcher/all_apps_page.dart';
import 'package:saber/pages/launcher/message_apps_page.dart';

/// Einstellungen: Feder als Startbildschirm anbieten, festlegen, Alle Apps.
class LauncherTile extends StatefulWidget {
  const LauncherTile({super.key});

  @override
  State<LauncherTile> createState() => _LauncherTileState();
}

class _LauncherTileState extends State<LauncherTile> with WidgetsBindingObserver {
  HomeState? _state;
  bool? _access;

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
    try {
      final s = await LauncherApi.homeState();
      final a = await LauncherApi.notificationAccess();
      if (mounted) {
        setState(() {
          _state = s;
          _access = a;
        });
      }
    } on Object {
      // nicht verfügbar
    }
  }

  Future<void> _showExitReasons() async {
    final l = await LauncherApi.exitReasons();
    if (!mounted) return;
    await showDialog<void>(useRootNavigator: false, 
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Letzte Beendigungen von Feder'),
        content: SizedBox(
          width: double.maxFinite,
          child: l.isEmpty
              ? const Text('Android hat dazu nichts gespeichert (oder die Android-Version ist zu alt: Das gibt es ab Android 11).')
              : ListView(
                  shrinkWrap: true,
                  children: [for (final e in l) Padding(padding: const EdgeInsets.only(bottom: 10), child: Text(e.line, key: const Key('exit-reason-line')))],
                ),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Schließen'))],
      ),
    );
  }

  Future<void> _toggle(bool on) async {
    final s = await LauncherApi.setHomeEnabled(on);
    if (mounted) setState(() => _state = s);
  }

  @override
  Widget build(BuildContext context) {
    if (!LauncherApi.supported) return const SizedBox.shrink();
    final s = _state;
    final on = s?.enabled ?? false;
    return Column(
      children: [
        SwitchListTile(
          secondary: const Icon(Icons.home_outlined),
          title: const Text('Feder als Startbildschirm anbieten'),
          subtitle: const Text(
            'Aus: Feder erscheint nicht in der Auswahl der Startbildschirme. Ein: Du kannst Feder unten als Startbildschirm festlegen. '
            'Zurück zum alten Startbildschirm: Android-Einstellungen, Standard-Apps, Startbildschirm.',
          ),
          value: on,
          onChanged: s == null ? null : _toggle,
        ),
        SettingsButton(
          title: 'Als Startbildschirm festlegen',
          subtitle: s == null
              ? ''
              : s.isDefault
              ? 'Feder ist jetzt dein Startbildschirm.'
              : on
              ? 'Feder ist noch nicht dein Startbildschirm. Android fragt dich beim Festlegen nach der Bestätigung.'
              : 'Zuerst oben einschalten.',
          icon: Icons.check_circle_outline,
          onPressed: on ? () => LauncherApi.requestHome() : null,
        ),
        SettingsButton(
          title: 'Hinweise anderer Apps (rote Punkte)',
          subtitle: _access == true
              ? 'Aktiv. Feder zählt nur, wie viele Benachrichtigungen je App offen sind, nie deren Inhalt.'
              : 'Aus. Einschalten: „Feder“ in der Liste aktivieren. Falls Android es sperrt: erst unten „Feder-App-Info“ öffnen, '
                    'dort ⋮ und „Eingeschränkte Einstellungen zulassen“, dann nochmal hier.',
          icon: Icons.notifications_active_outlined,
          onPressed: () => LauncherApi.openNotificationAccess(),
        ),
        SettingsButton(
          title: 'Nachrichten-Fenster',
          subtitle: 'Für gewählte Apps (z. B. WhatsApp, Signal) ein Fenster mit Absender und Text bei neuen Nachrichten. Standard: aus.',
          icon: Icons.chat_bubble_outline,
          onPressed: _access == true ? () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const MessageAppsPage())) : null,
        ),
        SettingsSwitch(
          title: 'In der App-Übersicht ausblenden',
          subtitle: 'Wie bei anderen Startbildschirmen: Feder erscheint nicht als Karte in der Übersicht. Wirkt nur, wenn Feder der Startbildschirm ist.',
          icon: Icons.visibility_off_outlined,
          pref: stows.hideFromRecents,
        ),
        SettingsButton(
          key: const Key('launcher-exit-reasons'),
          title: 'Warum wurde Feder zuletzt beendet?',
          subtitle: 'Zeigt, was Android über die letzten Abstürze und Beendigungen von Feder weiß (Absturz, zu wenig Speicher, nicht reagiert).',
          icon: Icons.bug_report_outlined,
          onPressed: _showExitReasons,
        ),
        SettingsButton(
          title: 'Feder-App-Info',
          subtitle: 'Systemseite von Feder (dort „Eingeschränkte Einstellungen zulassen“ und Akku-Einstellungen).',
          icon: Icons.info_outline,
          onPressed: () => LauncherApi.openOwnAppInfo(),
        ),
        SettingsButton(
          title: 'Alle Apps',
          subtitle: 'Alle startbaren Apps mit Suche und Buchstabenleiste.',
          icon: Icons.apps,
          onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const AllAppsPage())),
        ),
      ],
    );
  }
}
