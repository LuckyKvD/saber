import 'package:material_ui/material_ui.dart';
import 'package:saber/data/data_saver.dart';
import 'package:saber/data/net_status.dart';
import 'package:saber/data/prefs.dart';

/// Netz-Einstellungen: Datensparmodus (große Dinge warten im Mobilfunk auf WLAN) und die zwei
/// Schalter für Hintergrundläufe. Mobile Daten und Roaming für ganz Feder gehören ins Android-System.
class NetworkSettingsTile extends StatelessWidget {
  const NetworkSettingsTile({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([stows.dataSaver, stows.syncMobileData, stows.syncRoaming, NetStatus.kind, DataSaver.changed]),
      builder: (context, _) {
        final holding = DataSaver.active;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SwitchListTile(
              key: const Key('settings-net-datasaver'),
              secondary: const Icon(Icons.data_saver_on),
              title: const Text('Datensparmodus'),
              subtitle: const Text(
                'Im Mobilfunk und Roaming warten große Dinge auf WLAN: Filme und Live-TV, Speichern aus der Mediathek, '
                'Browser-Downloads und das Laden der Sprachmodelle. Kleines wie Mail, Kalender, Aufgaben und Wetter läuft weiter.',
              ),
              value: stows.dataSaver.value,
              onChanged: (v) => stows.dataSaver.value = v,
            ),
            if (holding)
              ListTile(
                key: const Key('settings-net-datasaver-allow'),
                dense: true,
                leading: const Icon(Icons.pause_circle_outline),
                title: const Text('Gerade im Mobilfunk: große Dinge warten auf WLAN.'),
                trailing: TextButton(
                  onPressed: () => DataSaver.allowFor(const Duration(hours: 1)),
                  child: const Text('1 Stunde erlauben'),
                ),
              ),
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
                'Mobile Daten und Roaming für ganz Feder stellst du in den Android-Einstellungen ein '
                '(Apps, Feder, Mobile Daten).',
                style: TextStyle(fontSize: 12),
              ),
            ),
          ],
        );
      },
    );
  }
}
