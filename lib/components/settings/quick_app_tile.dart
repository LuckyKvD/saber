import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:saber/components/launcher/quick_app.dart';
import 'package:saber/components/settings/settings_button.dart';
import 'package:saber/data/launcher/launcher_api.dart';

/// Einstellungen: welche App ein Schnellstart-Knopf der Startseite öffnet.
class QuickAppTile extends StatelessWidget {
  const QuickAppTile(this.slot, {super.key});

  final QuickSlot slot;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([slot.stow, LauncherApi.apps]),
    builder: (context, _) {
      final a = QuickApp.find(slot.stow.value, LauncherApi.apps.value);
      return SettingsButton(
        key: Key('settings-quick-${slot.name}'),
        title: 'Knopf „${slot.label}“',
        subtitle: a != null ? 'Öffnet „${a.label}“. Antippen, um eine andere App zu wählen.' : 'Die App für diesen Knopf auf der Startseite wählen.',
        icon: slot.icon,
        onPressed: () => unawaited(QuickApp.choose(context, slot)),
      );
    },
  );
}
