import 'package:material_ui/material_ui.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/data/weather/weather_service.dart';

void showWeatherSheet(BuildContext context) {
  showModalBottomSheet<void>(
    context: context,
    builder: (ctx) => SafeArea(
      child: ListenableBuilder(
        listenable: Weather.instance,
        builder: (_, _) {
          final w = Weather.instance;
          final p = w.home?.now;
          return Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(w.place.isEmpty ? 'Aktueller Standort' : w.place, style: Theme.of(ctx).textTheme.titleLarge),
                if (p != null) ...[
                  const SizedBox(height: 8),
                  Text('${p.emoji}  ${WxIcons.label(p.code)} · ${p.tempText} · Regen bis heute Abend bis zu ${p.rain} %'),
                ],
                const SizedBox(height: 8),
                const Text(Weather.attribution, style: TextStyle(fontSize: 12)),
                const SizedBox(height: 8),
                FilledButton.tonalIcon(
                  key: const Key('weather-refresh'),
                  onPressed: w.loading ? null : () => w.refreshHome(force: true),
                  icon: const Icon(Icons.refresh),
                  label: Text(w.loading ? 'Lädt …' : 'Aktualisieren'),
                ),
              ],
            ),
          );
        },
      ),
    ),
  );
}

/// Kopfzeile der Startseite: Ort, Wettersymbol, Temperatur und Regenwahrscheinlichkeit.
class WeatherBar extends StatefulWidget {
  const WeatherBar({super.key});

  @override
  State<WeatherBar> createState() => _WeatherBarState();
}

class _WeatherBarState extends State<WeatherBar> {
  @override
  void initState() {
    super.initState();
    Weather.instance.refreshHome();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([Weather.instance, stows.weatherOn]),
      builder: (context, _) {
        final w = Weather.instance;
        final p = w.home?.now;
        if (!stows.weatherOn.value || p == null) return const SizedBox.shrink();
        final style = Theme.of(context).textTheme.bodyMedium;
        return InkWell(
          key: const Key('weather-bar'),
          borderRadius: BorderRadius.circular(8),
          onTap: () => showWeatherSheet(context),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(p.emoji, style: const TextStyle(fontSize: 20)),
                const SizedBox(width: 4),
                Text(p.tempText, style: style),
                const SizedBox(width: 8),
                Icon(Icons.water_drop_outlined, size: 16, color: Theme.of(context).colorScheme.primary),
                Text('${p.rain}%', style: style),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Ort des Handys (GPS) in kleiner Schrift unter den Symbolen der Kopfzeile; leer, solange kein Ort bekannt ist.
class WeatherPlaceLine extends StatelessWidget implements PreferredSizeWidget {
  const WeatherPlaceLine({super.key});

  static const _height = 20.0;

  /// Nur mit Wetter und bekanntem Ort (oder vorhandenen Wetterdaten) sichtbar (sonst keine zusätzliche Höhe).
  static bool visible() => stows.weatherOn.value && (Weather.instance.place.isNotEmpty || Weather.instance.home != null);

  @override
  Size get preferredSize => const Size.fromHeight(_height);

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([Weather.instance, stows.weatherOn]),
      builder: (context, _) {
        if (!visible()) return const SizedBox.shrink();
        final style = Theme.of(context).textTheme.bodySmall;
        return InkWell(
          key: const Key('weather-place'),
          onTap: () => showWeatherSheet(context),
          child: SizedBox(
            height: _height,
            child: Align(
              alignment: Alignment.centerRight,
              child: Padding(
                padding: const EdgeInsets.only(right: 16),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.place_outlined, size: 14, color: style?.color),
                    const SizedBox(width: 2),
                    Flexible(child: Text(Weather.instance.place.isEmpty ? 'Aktueller Standort' : Weather.instance.place, style: style, maxLines: 1, overflow: TextOverflow.ellipsis)),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Kleines Wettersymbol mit Temperatur für einen Termin mit Ort; leer ohne Ort oder Daten.
class EventWeather extends StatefulWidget {
  const EventWeather({super.key, required this.location, required this.when, this.allDay = false});

  final String? location;
  final DateTime when;
  final bool allDay;

  @override
  State<EventWeather> createState() => _EventWeatherState();
}

class _EventWeatherState extends State<EventWeather> {
  Future<WxPoint?>? _future;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(EventWeather old) {
    super.didUpdateWidget(old);
    if (old.location != widget.location || old.when != widget.when || old.allDay != widget.allDay) _load();
  }

  void _load() {
    final loc = widget.location;
    _future = loc == null || loc.trim().isEmpty ? null : Weather.instance.forEvent(loc, widget.when, allDay: widget.allDay);
  }

  @override
  Widget build(BuildContext context) {
    final f = _future;
    if (f == null) return const SizedBox.shrink();
    return FutureBuilder<WxPoint?>(
      future: f,
      builder: (context, snap) {
        final p = snap.data;
        if (p == null) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Text('${p.emoji} ${p.tempText}', key: const Key('event-weather'), style: Theme.of(context).textTheme.bodySmall),
        );
      },
    );
  }
}
