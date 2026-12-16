import 'package:material_ui/material_ui.dart';
import 'package:saber/data/prefs.dart';

/// Schalter für den Wächter: Hängt die Oberfläche längere Zeit, beendet sich Feder und startet neu.
class WatchdogSettingsTile extends StatelessWidget {
  const WatchdogSettingsTile({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: stows.watchdog,
      builder: (context, _) => SwitchListTile(
        key: const Key('settings-watchdog'),
        secondary: const Icon(Icons.shield_outlined),
        title: const Text('Wächter: bei hängender Oberfläche neu starten'),
        subtitle: const Text(
          'Zeichnet Feder im Vordergrund 25 Sekunden lang nichts mehr, beendet sich die App und startet neu '
          '(als Startbildschirm von selbst). Ungespeicherte Eingaben der letzten Sekunden können dabei fehlen. '
          'Höchstens zwei Neustarts in zehn Minuten, danach gibt der Wächter auf.',
        ),
        value: stows.watchdog.value,
        onChanged: (v) => stows.watchdog.value = v,
      ),
    );
  }
}
