import 'package:material_ui/material_ui.dart';
import 'package:saber/components/dragon/dragon_overlay.dart';
import 'package:saber/data/prefs.dart';

/// Schalter und Größe für den kleinen Drachen, der ab und zu über den Bildschirm läuft.
class DragonSettingsTile extends StatelessWidget {
  const DragonSettingsTile({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([stows.dragon, stows.dragonSize]),
      builder: (context, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SwitchListTile(
            key: const Key('settings-dragon'),
            secondary: const Icon(Icons.pest_control_outlined),
            title: const Text('Kleiner Drache'),
            subtitle: const Text(
              'Läuft ab und zu über den Bildschirm, schaut dich an, speit Feuer und verschwindet wieder. '
              'Er stört keine Bedienung. Bei Akkuproblemen hier ausschalten.',
            ),
            value: stows.dragon.value,
            onChanged: (v) => stows.dragon.value = v,
          ),
          if (stows.dragon.value)
            ValueListenableBuilder<String>(
              valueListenable: DragonOverlay.status,
              builder: (context, text, _) => ListTile(
                key: const Key('settings-dragon-status'),
                dense: true,
                title: Text('Status: $text'),
                trailing: OutlinedButton(
                  key: const Key('settings-dragon-summon'),
                  onPressed: () => DragonOverlay.summon.value++,
                  child: const Text('Jetzt rufen'),
                ),
              ),
            ),
          if (stows.dragon.value)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                children: [
                  const Text('Größe'),
                  Expanded(
                    child: Slider(
                      key: const Key('settings-dragon-size'),
                      min: 0.4,
                      max: 3.0,
                      divisions: 26,
                      value: stows.dragonSize.value.clamp(0.4, 3.0),
                      onChanged: (v) => stows.dragonSize.value = v,
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
