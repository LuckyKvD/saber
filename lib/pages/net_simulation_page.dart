import 'package:feder_net/feder_net.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/net/net_countries.dart';
import 'package:saber/data/net/net_policy.dart';
import 'package:saber/data/prefs.dart';

/// Testseite „Netz simulieren“: ändert nur die Werte, die die Prüfstelle sieht. Sie greift selbst nie aufs
/// Netz zu und kann kein Datenvolumen verbrauchen. Schaltet sich nach 30 Minuten und beim Neustart ab.
class NetSimulationPage extends StatefulWidget {
  const NetSimulationPage({super.key});

  @override
  State<NetSimulationPage> createState() => _NetSimulationPageState();
}

class _NetSimulationPageState extends State<NetSimulationPage> {
  String _kind = 'roaming';
  bool _metered = false;
  String _country = 'ch';

  static const _kinds = {
    'wifi': 'WLAN',
    'cell': 'Mobilfunk (Heimat)',
    'roaming': 'Roaming',
    'none': 'Kein Netz',
  };

  NetDecision get _decision => NetPolicy.decide(
    _input(),
    bytes: 100 * 1024 * 1024,
    background: false,
  );

  NetInput _input() {
    return NetInput(
      kind: _kind,
      metered: _metered,
      country: _country,
      roamingEuOnly: stows.roamingEuOnly.value,
      countries: NetCountries.parse(stows.roamingCountries.value),
      dataSaver: stows.dataSaver.value,
      syncMobile: stows.syncMobileData.value,
      syncRoaming: stows.syncRoaming.value,
      bigLimitBytes: stows.bigFileLimitMb.value * 1024 * 1024,
    );
  }

  @override
  Widget build(BuildContext context) {
    final d = _decision;
    return ValueListenableBuilder<bool>(
      valueListenable: NetPolicy.simulating,
      builder: (context, on, _) => Scaffold(
        appBar: AppBar(title: const Text('Netz simulieren')),
        body: ListView(
          children: [
            if (on)
              Container(
                key: const Key('net-sim-banner'),
                color: Theme.of(context).colorScheme.errorContainer,
                padding: const EdgeInsets.all(12),
                child: const Text('Netz wird nur vorgetäuscht. Schaltet sich nach 30 Minuten und beim Neustart ab.'),
              ),
            const Padding(
              padding: EdgeInsets.all(16),
              child: Text(
                'Nur zum Prüfen: Hier änderst du, was Feders Netzprüfung sieht. Die Seite greift nie aufs Netz zu und verbraucht kein Datenvolumen. '
                'Echte Übertragungen laufen trotzdem über das echte Netz, aber die Prüfung entscheidet nach den vorgetäuschten Werten.',
              ),
            ),
            for (final e in _kinds.entries)
              RadioListTile<String>(title: Text(e.value), value: e.key, groupValue: _kind, onChanged: (v) => setState(() => _kind = v!)),
            SwitchListTile(title: const Text('Getaktet (Hotspot)'), value: _metered, onChanged: (v) => setState(() => _metered = v)),
            ListTile(
              title: const Text('Land'),
              subtitle: Text(_country.isEmpty ? 'unbekannt' : NetCountries.name(_country)),
              trailing: const Icon(Icons.arrow_drop_down),
              onTap: () async {
                final v = await showDialog<String>(
                  context: context,
                  builder: (c) => SimpleDialog(
                    title: const Text('Land'),
                    children: [
                      SimpleDialogOption(onPressed: () => Navigator.pop(c, ''), child: const Text('unbekannt')),
                      for (final code in NetCountries.all()) SimpleDialogOption(onPressed: () => Navigator.pop(c, code), child: Text(NetCountries.name(code))),
                    ],
                  ),
                );
                if (v != null) setState(() => _country = v);
              },
            ),
            ListTile(
              key: const Key('net-sim-result'),
              leading: Icon(d.allowed ? Icons.check_circle_outline : Icons.pause_circle_outline),
              title: Text(d.allowed ? 'Eine große Übertragung (100 MB) wäre erlaubt.' : 'Eine große Übertragung (100 MB) würde warten: ${d.wait!.label}.'),
            ),
            Padding(
              padding: const EdgeInsets.all(16),
              child: Wrap(
                spacing: 8,
                children: [
                  FilledButton(
                    key: const Key('net-sim-on'),
                    onPressed: () {
                      NetPolicy.simulate(NetInfo(type: _kind, metered: _metered, country: _country));
                      setState(() {});
                    },
                    child: const Text('Simulation einschalten'),
                  ),
                  OutlinedButton(
                    key: const Key('net-sim-off'),
                    onPressed: () {
                      NetPolicy.simulate(null);
                      setState(() {});
                    },
                    child: const Text('Ausschalten'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
