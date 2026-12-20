import 'package:material_ui/material_ui.dart';
import 'package:saber/data/data_saver.dart';
import 'package:saber/data/net/net_countries.dart';
import 'package:saber/data/net/net_policy.dart';
import 'package:saber/data/net_status.dart';
import 'package:saber/pages/net_simulation_page.dart';
import 'package:saber/data/prefs.dart';

/// Netz-Einstellungen: Datensparmodus (große Dinge warten im Mobilfunk auf WLAN) und die zwei
/// Schalter für Hintergrundläufe. Mobile Daten und Roaming für ganz Feder gehören ins Android-System.
class NetworkSettingsTile extends StatelessWidget {
  const NetworkSettingsTile({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([stows.dataSaver, stows.syncMobileData, stows.syncRoaming, stows.roamingEuOnly, stows.roamingCountries, stows.bigFileLimitMb, NetStatus.kind, DataSaver.changed]),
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
                'Browser-Downloads, das Laden der Sprachmodelle, die Dokumentenablage und große Mails. '
                'Kleines wie Mail-Kopfzeilen, Kalender, Aufgaben und Wetter läuft weiter. Ein Handy-Hotspot oder getaktetes WLAN zählt wie Mobilfunk.',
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
            SwitchListTile(
              key: const Key('settings-net-roaming-eu'),
              secondary: const Icon(Icons.travel_explore),
              title: const Text('Roaming nur in EU/EWR'),
              subtitle: const Text('An: Im Roaming überträgt Feder nur in Ländern der Liste Daten. Außerhalb wartet alles auf WLAN.'),
              value: stows.roamingEuOnly.value,
              onChanged: (v) => stows.roamingEuOnly.value = v,
            ),
            ListTile(
              key: const Key('settings-net-countries'),
              enabled: stows.roamingEuOnly.value,
              leading: const Icon(Icons.flag_outlined),
              title: const Text('Länderliste für Roaming'),
              subtitle: Text('${NetCountries.parse(stows.roamingCountries.value).length} Länder'),
              onTap: () => showCountryEditor(context),
            ),
            ListTile(
              key: const Key('settings-net-biglimit'),
              leading: const Icon(Icons.straighten),
              title: const Text('Grenze für große Dateien'),
              subtitle: Text('${stows.bigFileLimitMb.value} MB. Im Datensparmodus warten Dateien ab dieser Größe im Mobilfunk auf WLAN.'),
              onTap: () async {
                final v = await showDialog<int>(
                  context: context,
                  builder: (c) => SimpleDialog(
                    title: const Text('Grenze für große Dateien'),
                    children: [
                      for (final mb in const [10, 25, 50, 100, 250, 500])
                        SimpleDialogOption(onPressed: () => Navigator.pop(c, mb), child: Text('$mb MB')),
                    ],
                  ),
                );
                if (v != null) stows.bigFileLimitMb.value = v;
              },
            ),
            ListTile(
              key: const Key('settings-net-simulate'),
              dense: true,
              leading: const Icon(Icons.science_outlined),
              title: const Text('Netz simulieren (Test)'),
              onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const NetSimulationPage())),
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

/// Bearbeitet die Länderliste (deutsche Namen); Änderungen gelten sofort.
Future<void> showCountryEditor(BuildContext context) {
  return showDialog<void>(
    context: context,
    builder: (c) {
      return StatefulBuilder(
        builder: (c, setState) {
          final on = NetCountries.parse(stows.roamingCountries.value);
          return AlertDialog(
            title: const Text('Länder mit erlaubtem Roaming'),
            content: SizedBox(
              width: double.maxFinite,
              child: ListView(
                shrinkWrap: true,
                children: [
                  for (final code in NetCountries.all())
                    CheckboxListTile(
                      key: Key('net-country-$code'),
                      dense: true,
                      title: Text(NetCountries.name(code)),
                      value: on.contains(code),
                      onChanged: (v) {
                        final n = {...on};
                        v == true ? n.add(code) : n.remove(code);
                        stows.roamingCountries.value = NetCountries.encode(n);
                        setState(() {});
                      },
                    ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () {
                  stows.roamingCountries.value = NetCountries.defaultText;
                  setState(() {});
                },
                child: const Text('Standard'),
              ),
              FilledButton(onPressed: () => Navigator.pop(c), child: const Text('Fertig')),
            ],
          );
        },
      );
    },
  );
}
