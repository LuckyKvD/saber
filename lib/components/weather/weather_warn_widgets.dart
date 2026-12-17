import 'package:material_ui/material_ui.dart';
import 'package:saber/components/pip_windows.dart';
import 'package:saber/data/weather/weather_service.dart';
import 'package:saber/data/weather/weather_warnings.dart';

/// Aktuelle Warnung für den Standort aus der geladenen Vorhersage; null, wenn nichts zu warnen ist.
WxWarn? currentHomeWarn([DateTime? now]) {
  final f = Weather.instance.home;
  if (f == null) return null;
  final w = assessWarn(f, now ?? DateTime.now());
  return w.frost || w.rain ? w : null;
}

/// Kurzform mit Symbolen, z. B. „❄️ ☔“.
String warnSymbols(WxWarn w) => [if (w.frost) '❄️', if (w.rain) '☔'].join(' ');

/// Hinweiszeilen mit Zahlen, z. B. „Frost -1° gegen 4 Uhr“.
List<String> warnTexts(WxWarn w) => [
  if (w.frost) 'Frost ${w.frostLow!.round()}° gegen ${w.frostAt!.hour} Uhr',
  if (w.rain) 'Regen ${w.rainPct} % gegen ${w.rainAt!.hour} Uhr',
];

/// Streifen „Frost/Regen am Standort“ (z. B. oben in den Erinnerungen); Antippen öffnet das Wetter-Fenster.
class WeatherWarnBanner extends StatelessWidget {
  const WeatherWarnBanner({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Weather.instance,
      builder: (context, _) {
        final w = currentHomeWarn();
        if (w == null) return const SizedBox.shrink();
        final place = Weather.instance.place;
        return Card(
          key: const Key('weather-warn-banner'),
          margin: const EdgeInsets.fromLTRB(12, 4, 12, 4),
          color: Theme.of(context).colorScheme.tertiaryContainer,
          child: ListTile(
            dense: true,
            leading: Text(warnSymbols(w), style: const TextStyle(fontSize: 22)),
            title: Text(place.isEmpty ? 'Wetterwarnung am Standort' : 'Wetterwarnung: $place'),
            subtitle: Text(warnTexts(w).join(' · ')),
            onTap: () => FederPip.open(PipKind.weather),
          ),
        );
      },
    );
  }
}
