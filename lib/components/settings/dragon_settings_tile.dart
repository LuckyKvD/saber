import 'package:material_ui/material_ui.dart';
import 'package:saber/components/dragon/dragon_overlay.dart';
import 'package:saber/components/settings/animation_figures_tile.dart';
import 'package:saber/data/prefs.dart';

/// Schalter und Größe für den kleinen Drachen, der ab und zu über den Bildschirm läuft.
class DragonSettingsTile extends StatelessWidget {
  const DragonSettingsTile({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([stows.dragon, stows.dragonSize, stows.dragonSigns]),
      builder: (context, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SwitchListTile(
            key: const Key('settings-dragon'),
            secondary: const Icon(Icons.pest_control_outlined),
            title: const Text('Kleiner Drache (Animationsfigur)'),
            subtitle: const Text(
              'Läuft ab und zu über den Bildschirm, schaut dich an, speit Feuer und verschwindet wieder. '
              'Antippen verscheucht ihn oder weckt ihn auf, wenn er schläft. Bei Akkuproblemen hier ausschalten.',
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
          if (stows.dragon.value) const AnimationFiguresTile(),
          if (stows.dragon.value)
            SwitchListTile(
              key: const Key('settings-dragon-signs'),
              secondary: const Icon(Icons.sign_language_outlined),
              title: const Text('Schilder'),
              subtitle: const Text(
                'Mittags „Pause“, mehrmals am Tag „Hopp Hopp“, alle 15 Minuten „Trink was“. Nur zwischen 7 und 21 Uhr und nur, wenn die gewählte Figur diese Bögen hat.',
              ),
              value: stows.dragonSigns.value,
              onChanged: (v) => stows.dragonSigns.value = v,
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
