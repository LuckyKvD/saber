import 'package:flutter/material.dart';
import 'package:saber/data/prefs.dart';

/// Die zwei Netz-Schalter für Hintergrundläufe (Sync, Meldungsprüfung). Für Verbindungen,
/// die du selbst in der App auslöst, gelten die Einstellungen des Android-Systems.
class NetworkSettingsTile extends StatelessWidget {
  const NetworkSettingsTile({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([stows.syncMobileData, stows.syncRoaming]),
      builder: (context, _) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SwitchListTile(
              key: const Key('settings-net-mobile'),
              secondary: const Icon(Icons.signal_cellular_alt),
              title: const Text('Mobile Daten für Hintergrundläufe'),
              subtitle: const Text('Aus: Sync und Meldungsprüfung im Hintergrund laufen nur im WLAN.'),
              value: stows.syncMobileData.value,
              onChanged: (v) => stows.syncMobileData.value = v,
            ),
            SwitchListTile(
              key: const Key('settings-net-roaming'),
              secondary: const Icon(Icons.public),
              title: const Text('Hintergrundläufe auch im Roaming'),
              subtitle: const Text('Nur wirksam, wenn mobile Daten erlaubt sind.'),
              value: stows.syncRoaming.value,
              onChanged: stows.syncMobileData.value ? (v) => stows.syncRoaming.value = v : null,
            ),
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Text(
                'Gilt nur für Hintergrundläufe. Mobile Daten und Roaming für ganz Feder stellst du in den '
                'Android-Einstellungen ein (Apps, Feder, Mobile Daten).',
                style: TextStyle(fontSize: 12),
              ),
            ),
          ],
        );
      },
    );
  }
}
