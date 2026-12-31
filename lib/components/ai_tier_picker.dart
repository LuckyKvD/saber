import 'package:material_ui/material_ui.dart';
import 'package:saber/data/ai/ai_client.dart';
import 'package:saber/data/prefs.dart';

/// Modell direkt beim Benutzen wählen. Die Wahl gilt für diese Aufgabe auch beim nächsten Mal.
class AiTierPicker extends StatelessWidget {
  const AiTierPicker({super.key, required this.area, this.provider, this.onChanged});

  final AiArea area;
  final AiProvider? provider;
  final VoidCallback? onChanged;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<String>(
    valueListenable: stows.aiTiers,
    builder: (context, _, _) {
      final p = provider ?? AiClient.provider;
      return Wrap(
        key: Key('ai-tier-${area.name}'),
        spacing: 6,
        children: [
          for (final t in AiTier.values)
            ChoiceChip(
              key: Key('ai-tier-${area.name}-${t.name}'),
              label: Text(p.tierName(t)),
              selected: area.tier == t,
              onSelected: (_) {
                area.tier = t;
                onChanged?.call();
              },
            ),
        ],
      );
    },
  );
}
