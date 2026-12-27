import 'package:material_ui/material_ui.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:saber/components/weather/weather_effect.dart';
import 'package:saber/data/diary.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/data/weather/weather_service.dart';

void showWeatherSheet(BuildContext context) {
  showModalBottomSheet<void>(useRootNavigator: false, 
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
                ] else if (w.loading) ...[
                  const SizedBox(height: 8),
                  Text('Lädt … Schritt: ${w.stage.isEmpty ? 'Start' : w.stage}${w.timings.isEmpty ? '' : '\nFertig: ${w.timings}'}', key: const Key('weather-stage')),
                ] else if (w.lastError != null) ...[
                  const SizedBox(height: 8),
                  Text('Kein Wetter: ${w.lastError}', key: const Key('weather-error'), style: TextStyle(color: Theme.of(ctx).colorScheme.error)),
                ],
                if (w.locNote.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text(w.locNote, key: const Key('weather-locnote'), style: const TextStyle(fontSize: 12)),
                  if (Diary.locationBlocked)
                    TextButton(key: const Key('weather-location-settings'), onPressed: openAppSettings, child: const Text('Standort-Berechtigung in den Android-Einstellungen öffnen')),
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

/// Wetterzeile unter der Kopfzeile der Startseite (kleine Schrift, rechts): Ort (Handy-GPS),
/// Wettersymbol, Temperatur und Regenwahrscheinlichkeit. Antippen öffnet die Details.
class WeatherPlaceLine extends StatelessWidget implements PreferredSizeWidget {
  const WeatherPlaceLine({super.key, this.compact = false});

  /// In der Kopfzeile neben dem Datum: ohne eigene Höhe und kleiner.
  final bool compact;

  static const _height = 22.0;

  /// Nur mit Wetter und bekanntem Ort (oder vorhandenen Wetterdaten) sichtbar; sonst keine Höhe.
  static bool visible() => stows.weatherOn.value && (Weather.instance.place.isNotEmpty || Weather.instance.home != null);

  @override
  Size get preferredSize => const Size.fromHeight(_height);

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([Weather.instance, stows.weatherOn]),
      builder: (context, _) {
        if (!visible()) return const SizedBox.shrink();
        final w = Weather.instance;
        final p = w.home?.now;
        final style = Theme.of(context).textTheme.bodySmall;
        // In der Kopfzeile sind Symbol und Werte größer und spielen beim
        // Antippen das Wetter; der Ortsname öffnet die Vorhersage.
        final big = compact ? Theme.of(context).textTheme.titleMedium : style;
        return InkWell(
          key: const Key('weather-place'),
          onTap: () => showWeatherSheet(context),
          child: SizedBox(
            height: compact ? null : _height,
            child: Align(
              alignment: Alignment.centerRight,
              child: Padding(
                padding: EdgeInsets.only(right: compact ? 0 : 16),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.place_outlined, size: 14, color: style?.color),
                    const SizedBox(width: 2),
                    Flexible(child: Text(Weather.placeLabel(w.place, w.positionAt, DateTime.now()), key: const Key('weather-place-text'), style: style, maxLines: 1, overflow: TextOverflow.ellipsis)),
                    if (p == null && !w.loading && w.lastError != null) ...[
                      const SizedBox(width: 10),
                      Icon(Icons.cloud_off_outlined, size: 13, color: style?.color),
                      const SizedBox(width: 3),
                      Text('kein Wetter', key: const Key('weather-off'), style: style),
                    ],
                    if (p != null) ...[
                      const SizedBox(width: 10),
                      InkWell(
                        key: const Key('weather-now'),
                        borderRadius: BorderRadius.circular(8),
                        onTap: compact ? () => WeatherEffect.play(context, WeatherFx.of(p.code, DateTime.now()), temp: p.temp) : null,
                        child: Padding(
                          padding: EdgeInsets.symmetric(horizontal: compact ? 4 : 0),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(p.emoji, style: TextStyle(fontSize: compact ? 26 : 14)),
                              SizedBox(width: compact ? 6 : 3),
                              Text(p.tempText, key: const Key('weather-bar'), style: big),
                              const SizedBox(width: 8),
                              Icon(Icons.water_drop_outlined, size: compact ? 18 : 13, color: Theme.of(context).colorScheme.primary),
                              Text('${p.rain}%', style: big),
                            ],
                          ),
                        ),
                      ),
                    ],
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
  const EventWeather({super.key, required this.location, required this.when, this.allDay = false, this.color});

  final String? location;
  final DateTime when;
  final bool allDay;

  /// Schriftfarbe, z. B. auf farbigem Grund; sonst die Standardfarbe.
  final Color? color;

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
          child: Text('${p.emoji} ${p.tempText}', key: const Key('event-weather'), style: Theme.of(context).textTheme.bodySmall?.copyWith(color: widget.color)),
        );
      },
    );
  }
}
