import 'package:material_ui/material_ui.dart';
import 'package:saber/components/net_icon.dart';
import 'package:saber/data/net_policy.dart';
import 'package:saber/data/net_status.dart';
import 'package:saber/data/prefs.dart';

/// Netz-Einstellung für ganz Feder: WLAN ist immer erlaubt, Mobilfunk und Roaming einzeln.
class NetworkSettingsTile extends StatelessWidget {
  const NetworkSettingsTile({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([stows.syncMobileData, stows.syncRoaming, NetStatus.kind]),
      builder: (context, _) {
        final kind = NetStatus.kind.value;
        final (_, label) = NetIcon.describe(kind);
        final why = NetPolicy.decide(kind: kind, mobile: stows.syncMobileData.value, roaming: stows.syncRoaming.value);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ListTile(
              key: const Key('settings-net-status'),
              leading: const Icon(Icons.network_check),
              title: Text('Verbindung jetzt: $label'),
              subtitle: Text(why == null ? 'Feder darf laden.' : '$why Feder lädt nicht.'),
            ),
            SwitchListTile(
              key: const Key('settings-net-mobile'),
              secondary: const Icon(Icons.signal_cellular_alt),
              title: const Text('Mobilfunk erlauben'),
              subtitle: const Text(
                'Aus: Feder lädt nur über WLAN. Gilt für Nextcloud, Mail, Wetter, Downloads, Mediathek, '
                'Live-TV und Browser-Seiten sowie die Hintergrundläufe.',
              ),
              value: stows.syncMobileData.value,
              onChanged: (v) => stows.syncMobileData.value = v,
            ),
            SwitchListTile(
              key: const Key('settings-net-roaming'),
              secondary: const Icon(Icons.public),
              title: const Text('Auch im Roaming (Ausland)'),
              subtitle: const Text('Nur wirksam, wenn Mobilfunk erlaubt ist. Aus ist die sichere Einstellung gegen hohe Kosten im Ausland.'),
              value: stows.syncRoaming.value,
              onChanged: stows.syncMobileData.value ? (v) => stows.syncRoaming.value = v : null,
            ),
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Text(
                'Ist eine Verbindung gesperrt, zeigt Feder unten einen Hinweis und lässt sich für eine Stunde erlauben. '
                'Verbindungen im eigenen Netz (zum Beispiel zum Handy oder zu Geräten im WLAN) sind nie gesperrt. '
                'Nicht erfasst: was Android-Bausteine selbst laden, und ein Film, der schon läuft, wenn die Verbindung wechselt.',
                style: TextStyle(fontSize: 12),
              ),
            ),
          ],
        );
      },
    );
  }
}
