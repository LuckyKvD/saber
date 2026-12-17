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
        SettingsSwitch(
          title: 'Frost- und Regenwarnung',
          subtitle:
              'Meldet für den letzten Standort und alle gemerkten Orte aus dem Wetter-Fenster: Frost, wenn die Luft in den nächsten 24 Stunden '
              '2 °C erreicht (ab 14 Uhr, einmal am Tag), und Regen ab 40 % in den nächsten 3 Stunden (höchstens alle 6 Stunden je Ort). '
              'Nachts von 22 bis 7 Uhr bleibt es still. Geprüft wird etwa alle 3 Stunden im Hintergrund.',
          icon: Icons.ac_unit,
          pref: stows.weatherWarn,
        ),
        const Padding(
          padding: EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: Text(Weather.attribution, style: TextStyle(fontSize: 12)),
        ),
      ],
    );
  }
}
