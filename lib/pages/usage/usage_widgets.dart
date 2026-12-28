import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:saber/data/usage/usage_calc.dart';
import 'package:saber/data/usage/usage_model.dart';
import 'package:saber/data/usage/usage_photos.dart';

/// Ampel: immer Farbe, Symbol und Wort.
class LightChip extends StatelessWidget {
  const LightChip(this.rating, {super.key});
  final Rating rating;

  static (Color, IconData) of(Light light) => switch (light) {
    Light.green => (const Color(0xFF2E7D32), Icons.check_circle),
    Light.yellow => (const Color(0xFFB26A00), Icons.warning_amber),
    Light.red => (const Color(0xFFC62828), Icons.error),
    Light.grey => (const Color(0xFF6B6B6B), Icons.help_outline),
  };

  @override
  Widget build(BuildContext context) {
    final (color, icon) = of(rating.light);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(16)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 16, color: Colors.white),
          const SizedBox(width: 4),
          Text(rating.preliminary ? '${rating.light.label} (vorläufig)' : rating.light.label, style: const TextStyle(color: Colors.white)),
        ],
      ),
    );
  }
}

/// „Verbrauch 310 m³ · 10 m³ je Tag“.
String periodText(UsageMeter m, Period p) =>
    '${usageNumber(p.amount, digits: p.amount < 100 ? 2 : 0)} ${m.unit} in ${usageNumber(p.days, digits: 0)} Tagen · ${usageNumber(p.perDay, digits: 2)} ${m.unit} je Tag${p.estimated ? ' (geschätzt)' : ''}';

/// Veränderung mit Pfeil, Prozent und Menge; `null` ohne Vergleich.
String? changeText(UsageMeter m, Period now, Period? then, String against) {
  if (then == null) return null;
  final diff = now.perDay - then.perDay;
  final arrow = diff.abs() < 1e-9 ? '→' : (diff > 0 ? '↑' : '↓');
  final percent = then.perDay.abs() < 1e-6 ? '' : '${usageNumber(diff.abs() / then.perDay * 100, digits: 0)} %, ';
  return '$arrow $percent${usageNumber(diff.abs(), digits: 2)} ${m.unit} je Tag gegenüber $against${then.estimated ? ' (geschätzt)' : ''}';
}

/// Ergebnis eines Zählers: Verbrauch, Vergleiche, Ampel und Begründung.
class ResultView extends StatelessWidget {
  const ResultView(this.meter, this.result, {super.key});
  final UsageMeter meter;
  final UsageResult result;

  @override
  Widget build(BuildContext context) {
    final r = result;
    final year = changeText(meter, r.compared ?? r.current, r.lastYear, r.months ? 'Vorjahr (2 Monate zusammen)' : 'Vorjahr');
    final before = changeText(meter, r.current, r.previous, 'vorigem Zeitraum');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(periodText(meter, r.current)),
        ?(year == null ? null : Text(year)),
        ?(before == null ? null : Text(before)),
        const SizedBox(height: 4),
        LightChip(r.rating),
        const SizedBox(height: 2),
        Text(r.rating.reason, style: Theme.of(context).textTheme.bodySmall),
      ],
    );
  }
}

/// Kleines Vorschaubild eines Zählerfotos; Antippen öffnet es groß.
class MeterPhoto extends StatefulWidget {
  const MeterPhoto(this.name, {super.key, this.size = 56, this.onRemove});
  final String name;
  final double size;
  final VoidCallback? onRemove;

  @override
  State<MeterPhoto> createState() => _MeterPhotoState();
}

class _MeterPhotoState extends State<MeterPhoto> {
  late Future<Uint8List?> _bytes = UsagePhotos.load(widget.name);

  @override
  void didUpdateWidget(MeterPhoto old) {
    super.didUpdateWidget(old);
    if (old.name != widget.name) _bytes = UsagePhotos.load(widget.name);
  }

  void _open(Uint8List bytes) {
    showDialog<void>(
      useRootNavigator: false,
      context: context,
      builder: (d) => Dialog.fullscreen(
        child: Scaffold(
          appBar: AppBar(
            title: const Text('Zählerfoto'),
            actions: [
              if (widget.onRemove != null)
                IconButton(
                  tooltip: 'Foto löschen',
                  icon: const Icon(Icons.delete_outline),
                  onPressed: () {
                    Navigator.of(d).pop();
                    widget.onRemove!();
                  },
                ),
            ],
          ),
          body: InteractiveViewer(maxScale: 8, child: Center(child: Image.memory(bytes))),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<Uint8List?>(
    future: _bytes,
    builder: (context, snap) {
      final bytes = snap.data;
      if (bytes == null) {
        final waiting = snap.connectionState == ConnectionState.done;
        return SizedBox(
          width: widget.size,
          height: widget.size,
          child: Tooltip(
            message: waiting ? 'Foto wird noch übertragen' : 'Foto wird geladen',
            child: const Icon(Icons.hourglass_empty),
          ),
        );
      }
      return InkWell(
        onTap: () => _open(bytes),
        child: Image.memory(
          bytes,
          width: widget.size,
          height: widget.size,
          fit: BoxFit.cover,
          cacheWidth: 200,
          errorBuilder: (_, _, _) => SizedBox(width: widget.size, height: widget.size, child: const Icon(Icons.broken_image_outlined)),
        ),
      );
    },
  );
}
