import 'package:material_ui/material_ui.dart';
import 'package:saber/components/pip_windows.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/data/weather/weather_service.dart';

/// Großes Wetterfenster: jetzt, die nächsten 24 Stunden und bis zu 14 Tage; ein Tag klappt in Stunden auf.
/// Schließen mit dem X oben rechts.
/// Öffnet das schwebende Wetter-Fenster (alle gemerkten Orte); ohne Fensterebene wie bisher das große Fenster.
Future<void> showWeatherDetail(BuildContext context) async {
  if (FederPip.open(PipKind.weather)) return;
  await showDialog<void>(useRootNavigator: false, context: context, builder: (_) => const WeatherDetail());
}

class WeatherDetail extends StatefulWidget {
  const WeatherDetail({super.key, this.forecast, this.title, this.onRefresh});

  /// Vorhersage eines bestimmten Orts (gemerkter Ort, Tests); ohne Angabe die des Standorts.
  final WxForecast? forecast;

  /// Ortsname in der Kopfzeile (bei [forecast] der Name dieses Orts).
  final String? title;

  /// Aktualisieren für einen bestimmten Ort; bei fester [forecast] ohne diesen Rückruf fehlt der Knopf.
  final VoidCallback? onRefresh;

  @override
  State<WeatherDetail> createState() => _WeatherDetailState();
}

class _WeatherDetailState extends State<WeatherDetail> {
  static const _wd = ['Mo', 'Di', 'Mi', 'Do', 'Fr', 'Sa', 'So'];

  static String _two(int n) => n.toString().padLeft(2, '0');

  static String _dayLabel(DateTime d, DateTime today) {
    final diff = DateTime(d.year, d.month, d.day).difference(today).inDays;
    final date = '${_two(d.day)}.${_two(d.month)}.';
    if (diff == 0) return 'Heute · $date';
    if (diff == 1) return 'Morgen · $date';
    return '${_wd[d.weekday - 1]} · $date';
  }

  Widget _hour(ThemeData theme, WxForecast f, int i, {bool withDate = false}) {
    final t = f.times[i];
    return SizedBox(
      width: 60,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(withDate ? '${_wd[t.weekday - 1]} ${_two(t.hour)}' : '${_two(t.hour)}:00', style: theme.textTheme.labelSmall),
          Text(WxIcons.emoji(f.codes[i]), style: const TextStyle(fontSize: 24)),
          Text('${f.temps[i].round()}°', style: theme.textTheme.titleSmall),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.water_drop_outlined, size: 11, color: theme.colorScheme.primary),
              Text('${f.rain[i]}%', style: theme.textTheme.labelSmall),
            ],
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final size = MediaQuery.sizeOf(context);
    return Dialog(
      key: const Key('weather-detail'),
      insetPadding: const EdgeInsets.all(12),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: 560, maxHeight: size.height * 0.92),
        child: ListenableBuilder(
          listenable: Listenable.merge([Weather.instance, stows.weatherOn]),
          builder: (context, _) {
            final w = Weather.instance;
            final f = widget.forecast ?? w.home;
            final now = DateTime.now();
            final today = DateTime(now.year, now.month, now.day);
            final header = Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 4, 0),
              child: Row(
                children: [
                  Expanded(child: Text(widget.title ?? (w.place.isEmpty ? 'Wetter' : w.place), style: theme.textTheme.titleLarge, maxLines: 1, overflow: TextOverflow.ellipsis)),
                  if (widget.forecast == null || widget.onRefresh != null)
                    IconButton(
                      key: const Key('weather-refresh'),
                      tooltip: 'Aktualisieren',
                      icon: const Icon(Icons.refresh),
                      onPressed: widget.forecast != null ? widget.onRefresh : (w.loading ? null : () => w.refreshHome(force: true)),
                    ),
                  IconButton(key: const Key('weather-close'), tooltip: 'Schließen', icon: const Icon(Icons.close), onPressed: () => Navigator.of(context).pop()),
                ],
              ),
            );
            if (f == null) {
              return Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  header,
                  Padding(
                    padding: const EdgeInsets.all(24),
                    child: w.loading ? const CircularProgressIndicator() : Text(w.lastError == null ? 'Noch kein Wetter.' : 'Kein Wetter: ${w.lastError}'),
                  ),
                ],
              );
            }
            // Ab der laufenden Stunde, 24 Stunden lang.
            final startHour = DateTime(now.year, now.month, now.day, now.hour);
            final first = f.times.indexWhere((t) => !t.isBefore(startHour));
            final hours = first < 0 ? const <int>[] : [for (var i = first; i < f.times.length && i < first + 24; i++) i];
            final days = [for (var i = 0; i < 14; i++) f.day(DateTime(today.year, today.month, today.day + i))].whereType<WxDay>().toList();
            final cur = f.now;
            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                header,
                Flexible(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                    shrinkWrap: true,
                    children: [
                      Row(
                        children: [
                          Text(cur.emoji, style: const TextStyle(fontSize: 56)),
                          const SizedBox(width: 12),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(cur.tempText, style: theme.textTheme.displayMedium),
                              Text(WxIcons.label(cur.code), style: theme.textTheme.bodyMedium),
                              Text('Regen heute bis ${cur.rain} %', style: theme.textTheme.bodySmall),
                            ],
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Text('Die nächsten 24 Stunden', style: theme.textTheme.titleSmall),
                      const SizedBox(height: 4),
                      SizedBox(
                        height: 92,
                        child: ListView(
                          key: const Key('weather-hours'),
                          scrollDirection: Axis.horizontal,
                          children: [for (final i in hours) _hour(theme, f, i, withDate: f.times[i].hour == 0)],
                        ),
                      ),
                      const Divider(),
                      Text('Die nächsten ${days.length} Tage', style: theme.textTheme.titleSmall),
                      for (final d in days)
                        ExpansionTile(
                          key: Key('weather-day-${d.day.month}-${d.day.day}'),
                          tilePadding: EdgeInsets.zero,
                          dense: true,
                          leading: Text(d.emoji, style: const TextStyle(fontSize: 26)),
                          title: Text(_dayLabel(d.day, today)),
                          subtitle: Text(WxIcons.label(d.code)),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text('${d.maxText} / ${d.minText}', style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w600)),
                              const SizedBox(width: 8),
                              Icon(Icons.water_drop_outlined, size: 13, color: theme.colorScheme.primary),
                              Text('${d.rain}%', style: theme.textTheme.bodySmall),
                            ],
                          ),
                          children: [
                            SizedBox(
                              height: 92,
                              child: ListView(
                                scrollDirection: Axis.horizontal,
                                children: [
                                  for (var i = 0; i < f.times.length; i++)
                                    if (f.times[i].year == d.day.year && f.times[i].month == d.day.month && f.times[i].day == d.day.day) _hour(theme, f, i),
                                ],
                              ),
                            ),
                          ],
                        ),
                      const SizedBox(height: 8),
                      Text(Weather.attribution, style: theme.textTheme.labelSmall),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
