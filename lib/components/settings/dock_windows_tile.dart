import 'package:material_ui/material_ui.dart';
import 'package:saber/components/dock/feder_dock.dart';
import 'package:saber/components/pip_windows.dart';
import 'package:saber/data/prefs.dart';

/// Einstellung: je schwebendem Fenster ein Schalter für seinen Knopf im Dock bzw. auf dem Bildschirm.
class DockWindowsTile extends StatelessWidget {
  const DockWindowsTile({super.key});

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<String>(
    valueListenable: stows.dockWindowsOff,
    builder: (context, _, _) {
      final shown = FederDock.shownWindows;
      return ExpansionTile(
        key: const Key('settings-dock-windows'),
        leading: const Icon(Icons.picture_in_picture_outlined),
        title: const Text('Schwebende Fenster'),
        subtitle: Text('${shown.length} von ${PipKind.values.length} eingeschaltet. Ausgeschaltete Knöpfe machen Platz für Apps.'),
        children: [
          for (final k in PipKind.values)
            SwitchListTile(
              key: Key('settings-dock-window-${k.name}'),
              secondary: Icon(k.icon),
              title: Text(k.title),
              value: shown.contains(k),
              onChanged: (on) => FederDock.setWindowShown(k, on),
            ),
        ],
      );
    },
  );
}
