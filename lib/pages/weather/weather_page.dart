import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:saber/components/weather/weather_detail.dart';
import 'package:saber/components/weather/weather_warn_widgets.dart';
import 'package:saber/data/weather/weather_places.dart';
import 'package:saber/data/weather/weather_service.dart';
import 'package:saber/data/weather/weather_warnings.dart';
import 'package:saber/components/theming/feder_context_menu.dart';

const _weekdays = ['Mo', 'Di', 'Mi', 'Do', 'Fr', 'Sa', 'So'];

/// Wetter-Fenster: der letzte Standort und bis zu fünf gemerkte Orte mit Stundenverlauf,
/// den nächsten Tagen und Hinweis auf Frost und Regen.
class WeatherPage extends StatefulWidget {
  const WeatherPage({super.key});

  @override
  State<WeatherPage> createState() => _WeatherPageState();
}

class _WeatherPageState extends State<WeatherPage> {
  List<WxPlace> _places = WxPlaces.load();
  final _data = <String, WxForecast?>{};
  var _loading = false;

  @override
  void initState() {
    super.initState();
    Weather.instance.addListener(_changed);
    unawaited(_load());
  }

  @override
  void dispose() {
    Weather.instance.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  Future<void> _load() async {
    if (!Weather.supported) return;
    setState(() => _loading = true);
    unawaited(Weather.instance.refreshHome());
    await Future.wait([
      for (final p in _places)
        Weather.instance.forecastFor(p.lat, p.lon).then((f) {
          if (mounted) setState(() => _data[p.key] = f);
        }),
    ]);
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _add() async {
    final p = await showDialog<WxPlace>(useRootNavigator: false, context: context, builder: (_) => const _AddPlaceDialog());
    if (p == null || !mounted) return;
    if (WxPlaces.add(p)) {
      setState(() => _places = WxPlaces.load());
      unawaited(_load());
    }
  }

  void _remove(WxPlace p) {
    WxPlaces.remove(p.key);
    setState(() {
      _places = WxPlaces.load();
      _data.remove(p.key);
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!Weather.supported) {
      return const Center(child: Padding(padding: EdgeInsets.all(24), child: Text('Das Wetter gibt es nur auf Android.', textAlign: TextAlign.center)));
    }
    final home = Weather.instance.home;
    final full = _places.length >= WxPlaces.max;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 8, 0),
          child: Row(
            children: [
              const Expanded(child: Text('Wetter', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold))),
              IconButton(key: const Key('weather-refresh'), tooltip: 'Aktualisieren', icon: const Icon(Icons.refresh), onPressed: _loading ? null : _load),
              IconButton(
                key: const Key('weather-add'),
                tooltip: full ? 'Höchstens ${WxPlaces.max} Orte' : 'Ort hinzufügen',
                icon: const Icon(Icons.add_location_alt_outlined),
                onPressed: full ? null : _add,
              ),
            ],
          ),
        ),
        if (_loading) const LinearProgressIndicator(minHeight: 2),
        Expanded(
          child: ListView(
            key: const Key('weather-list'),
            padding: const EdgeInsets.all(8),
            children: [
              if (home != null) _PlaceCard(title: Weather.instance.place.isEmpty ? 'Standort' : Weather.instance.place, subtitle: 'Standort', forecast: home),
              for (final p in _places) _PlaceCard(key: Key('weather-place-${p.key}'), title: p.name, subtitle: p.detail, forecast: _data[p.key], onRemove: () => _remove(p)),
              if (home == null && _places.isEmpty)
                const Padding(padding: EdgeInsets.all(24), child: Text('Noch kein Ort. Mit dem Symbol oben rechts fügst du Orte hinzu, die du regelmäßig ansiehst.', textAlign: TextAlign.center)),
              const Padding(padding: EdgeInsets.fromLTRB(8, 8, 8, 16), child: Text(Weather.attribution, style: TextStyle(fontSize: 12))),
            ],
          ),
        ),
      ],
    );
  }
}

class _PlaceCard extends StatelessWidget {
  const _PlaceCard({super.key, required this.title, this.subtitle = '', required this.forecast, this.onRemove});

  final String title, subtitle;
  final WxForecast? forecast;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final f = forecast;
    final now = DateTime.now();
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 4),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
                      if (subtitle.isNotEmpty) Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: cs.outline)),
                    ],
                  ),
                ),
                if (f != null && _warnOf(f, now) != null) Text(warnSymbols(_warnOf(f, now)!), key: const Key('weather-card-warn'), style: const TextStyle(fontSize: 20)),
                if (f != null)
                  TextButton(
                    key: const Key('weather-14'),
                    onPressed: () => showDialog<void>(useRootNavigator: false, context: context, builder: (_) => WeatherDetail(forecast: f, title: title)),
                    child: const Text('14 Tage'),
                  ),
                if (onRemove != null)
                  IconButton(tooltip: 'Ort entfernen', icon: const Icon(Icons.delete_outline), onPressed: onRemove),
              ],
            ),
            if (f == null)
              const Padding(padding: EdgeInsets.symmetric(vertical: 8), child: Text('Wird geladen … oder gerade kein Netz.'))
            else ...[
              _now(f, now),
              const SizedBox(height: 6),
              _warnings(f, now, cs),
              const SizedBox(height: 6),
              _hours(f, now, cs),
              const SizedBox(height: 6),
              _days(f, now, cs),
            ],
          ],
        ),
      ),
    );
  }

  static WxWarn? _warnOf(WxForecast f, DateTime now) {
    final w = assessWarn(f, now);
    return w.frost || w.rain ? w : null;
  }

  Widget _now(WxForecast f, DateTime now) {
    final today = f.day(now);
    return Row(
      children: [
        Text(f.now.emoji, style: const TextStyle(fontSize: 34)),
        const SizedBox(width: 8),
        Text(f.now.tempText, style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w300)),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            '${WxIcons.label(f.curCode)}${today == null ? '' : '  ·  ${today.minText} bis ${today.maxText}'}  ·  Regen ${f.dayRain} %',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }

  Widget _warnings(WxForecast f, DateTime now, ColorScheme cs) {
    final w = assessWarn(f, now);
    if (!w.frost && !w.rain) return const SizedBox.shrink();
    return Wrap(
      spacing: 6,
      runSpacing: 4,
      children: [
        if (w.frost) Chip(visualDensity: VisualDensity.compact, avatar: const Text('❄️'), label: Text('Frost ${w.frostLow!.round()}° gegen ${w.frostAt!.hour} Uhr')),
        if (w.rain) Chip(visualDensity: VisualDensity.compact, avatar: const Text('☔'), label: Text('Regen ${w.rainPct} % gegen ${w.rainAt!.hour} Uhr')),
      ],
    );
  }

  Widget _hours(WxForecast f, DateTime now, ColorScheme cs) {
    final start = DateTime(now.year, now.month, now.day, now.hour);
    var i = f.times.indexWhere((t) => t == start);
    if (i < 0) i = 0;
    final end = (i + 24).clamp(0, f.times.length);
    return SizedBox(
      height: 84,
      child: ListView.builder(
        scrollDirection: Axis.horizontal,
        itemCount: end - i,
        itemBuilder: (_, k) {
          final j = i + k;
          return SizedBox(
            width: 46,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text('${f.times[j].hour}', style: TextStyle(fontSize: 12, color: cs.outline)),
                Text(WxIcons.emoji(f.codes[j]), style: const TextStyle(fontSize: 20)),
                Text('${f.temps[j].round()}°', style: const TextStyle(fontSize: 14)),
                Text('${j < f.rain.length ? f.rain[j] : 0} %', style: TextStyle(fontSize: 11, color: cs.primary)),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _days(WxForecast f, DateTime now, ColorScheme cs) {
    final days = <Widget>[];
    for (var d = 1; d <= 3; d++) {
      final day = f.day(now.add(Duration(days: d)));
      if (day == null) continue;
      days.add(
        Expanded(
          child: Column(
            children: [
              Text(_weekdays[day.day.weekday - 1], style: TextStyle(fontSize: 12, color: cs.outline)),
              Text(day.emoji, style: const TextStyle(fontSize: 20)),
              Text('${day.maxText} / ${day.minText}', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
              Text('${day.rain} %', style: TextStyle(fontSize: 11, color: cs.primary)),
            ],
          ),
        ),
      );
    }
    return Row(children: days);
  }
}

class _AddPlaceDialog extends StatefulWidget {
  const _AddPlaceDialog();

  @override
  State<_AddPlaceDialog> createState() => _AddPlaceDialogState();
}

class _AddPlaceDialogState extends State<_AddPlaceDialog> {
  final _ctrl = TextEditingController();
  List<WxPlace>? _hits;
  var _busy = false;

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _search() async {
    setState(() => _busy = true);
    final r = await Weather.instance.searchPlaces(_ctrl.text);
    if (mounted) {
      setState(() {
        _hits = r;
        _busy = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Ort hinzufügen'),
      content: SizedBox(
        width: 360,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(contextMenuBuilder: federContextMenu, 
              key: const Key('weather-search'),
              controller: _ctrl,
              autofocus: true,
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                hintText: 'Ortsname, z. B. Hamburg',
                helperText: 'Nur der Ortsname geht an Open-Meteo.',
                suffixIcon: IconButton(icon: const Icon(Icons.search), onPressed: _busy ? null : _search),
              ),
              onSubmitted: (_) => _search(),
            ),
            const SizedBox(height: 8),
            if (_busy) const LinearProgressIndicator(minHeight: 2),
            if (_hits != null && _hits!.isEmpty) const Padding(padding: EdgeInsets.all(8), child: Text('Nichts gefunden (oder kein Netz).')),
            if (_hits != null && _hits!.isNotEmpty)
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 260),
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    for (final p in _hits!)
                      ListTile(
                        dense: true,
                        title: Text(p.name),
                        subtitle: p.detail.isEmpty ? null : Text(p.detail),
                        onTap: () => Navigator.of(context).pop(p),
                      ),
                  ],
                ),
              ),
          ],
        ),
      ),
      actions: [TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Abbrechen'))],
    );
  }
}
