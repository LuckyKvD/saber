import 'package:material_ui/material_ui.dart';
import 'package:saber/components/navbar/global_nav.dart';
import 'package:saber/components/settings/settings_selection.dart';
import 'package:saber/components/theming/adaptive_toggle_buttons.dart';
import 'package:saber/data/prefs.dart';

/// Einstellung: obere Leiste auf allen Seiten (Notizen, Dokumente, Tabellen, Lesestube …).
class NavBarSettingsTile extends StatelessWidget {
  const NavBarSettingsTile({super.key});

  @override
  Widget build(BuildContext context) {
    return SettingsSelection<int>(
      title: 'Obere Leiste auf allen Seiten',
      subtitle:
          'Aus: nur auf den Startseiten. An: überall, mit dem Pfeil unter der Leiste oder '
          'Strg+Umschalt+M ein- und ausklappbar. Dauerhaft: überall, nicht ausblendbar. '
          'In Kamera und Film-Vollbild immer aus.',
      icon: Icons.menu_open,
      pref: stows.navBarMode,
      optionsWidth: 92,
      options: const [
        ToggleButtonsOption(NavBarMode.off, Text('Aus')),
        ToggleButtonsOption(NavBarMode.on, Text('An')),
        ToggleButtonsOption(NavBarMode.always, Text('Dauerhaft')),
      ],
    );
  }
}
