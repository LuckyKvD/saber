import 'package:material_ui/material_ui.dart';
import 'package:saber/components/settings/settings_subtitle.dart';
import 'package:saber/components/settings/settings_switch.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/data/weather/weather_service.dart';

/// Einstellungen für das Wetter (Startseite und Termine mit Ort).
class WeatherSettingsTile extends StatelessWidget {
  const WeatherSettingsTile({super.key});

  @override
  Widget build(BuildContext context) {
    if (!Weather.supported) return const SizedBox.shrink();
    return Column(
      children: [
        const SettingsSubtitle(subtitle: 'Wetter'),
        SettingsSwitch(
          title: 'Wetter in der Kopfzeile',
          subtitle:
              'Zeigt Ort, Symbol, Temperatur und Regenwahrscheinlichkeit. Der Ort kommt vom Handy-GPS '
              '(Feder fragt nach der Erlaubnis). Abgefragt werden nur auf etwa 1 km gerundete Koordinaten bei Open-Meteo.',
          icon: Icons.wb_sunny_outlined,
          pref: stows.weatherOn,
        ),
        SettingsSwitch(
          title: 'Wetter bei Terminen mit Ort',
          subtitle:
              'Zeigt Symbol und Temperatur am Terminort (bis 15 Tage voraus). Dafür geht nur der Ortsname '
              'aus dem Termin (nicht Titel oder Notizen) an Open-Meteo.',
          icon: Icons.thunderstorm_outlined,
          pref: stows.weatherEvents,
        ),
        const Padding(
          padding: EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: Text(Weather.attribution, style: TextStyle(fontSize: 12)),
        ),
      ],
    );
  }
}
