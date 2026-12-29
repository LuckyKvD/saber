import 'package:material_ui/material_ui.dart';

/// Vergrößerung unten in der Statuszeile: Minus, Schieber, Plus, Prozent (Antippen = 100 %).
class ZoomSlider extends StatelessWidget {
  const ZoomSlider({super.key, required this.value, required this.min, required this.max, required this.onChanged});

  final double value, min, max;
  final ValueChanged<double> onChanged;

  void _set(double v) => onChanged(v.clamp(min, max).toDouble());

  Widget _icon(String key, IconData icon, VoidCallback onTap) =>
      InkWell(key: Key(key), onTap: onTap, child: SizedBox(width: 30, height: 28, child: Icon(icon, size: 16)));

  @override
  Widget build(BuildContext context) => Material(
    // Eigene Fläche: Die Tabelle nutzt noch die Material-Widgets von Flutter.
    type: MaterialType.transparency,
    child: Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      _icon('zoom-out', Icons.zoom_out, () => _set(value - 0.1)),
      SizedBox(
        width: 130,
        height: 28,
        child: SliderTheme(
          data: SliderTheme.of(context).copyWith(
            trackHeight: 2,
            thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
            overlayShape: const RoundSliderOverlayShape(overlayRadius: 12),
          ),
          child: Slider(key: const Key('zoom-slider'), min: min, max: max, value: value.clamp(min, max).toDouble(), onChanged: _set),
        ),
      ),
      _icon('zoom-in', Icons.zoom_in, () => _set(value + 0.1)),
      InkWell(
        key: const Key('zoom-reset'),
        onTap: () => _set(1),
        child: SizedBox(width: 48, height: 28, child: Center(child: Text('${(value * 100).round()} %', style: const TextStyle(fontSize: 12)))),
      ),
    ],
  ),
  );
}
