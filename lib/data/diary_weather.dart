import 'package:logging/logging.dart';
import 'package:saber/data/diary.dart';
import 'package:saber/data/weather/weather_service.dart';

/// Tagebuch: Ortsname und Tageswetter fest zu einem Eintrag speichern, Ort von Hand nachtragen.
/// Gesendet werden nur gerundete Koordinaten bzw. der eingegebene Ortsname (Open-Meteo).
abstract final class DiaryPlaces {
  static final _log = Logger('DiaryPlaces');

  /// Anzeige: „☀️ 8° bis 14° · Regen bis 40 %“.
  static String weatherText(DiaryWeather w) {
    String t(double v) => '${v.round()}°';
    final temp = w.tmin.round() == w.tmax.round() ? t(w.tmax) : '${t(w.tmin)} bis ${t(w.tmax)}';
    // Aus einem Import sind nur Temperaturen bekannt (Code unter 0).
    if (w.code < 0) return '🌡 $temp';
    return '${WxIcons.emoji(w.code)} ${WxIcons.label(w.code)}, $temp${w.rain == null ? '' : ' · Regen bis ${w.rain} %'}';
  }

  /// Ergänzt Ortsname (falls noch keiner) und Wetter des Tages [day]. Fehlschläge lassen den Ort unverändert.
  static Future<DiaryLocation> enrich(DiaryLocation loc, DateTime day, {bool force = false}) async {
    var out = loc;
    try {
      if (out.place == null) {
        final name = await Weather.instance.placeNameOf(out.lat, out.lon);
        if (name != null && name.isNotEmpty) out = out.copyWith(place: name);
      }
      if (force || out.weather == null) {
        final w = await Weather.instance.dayWeather(out.lat, out.lon, day);
        if (w != null) out = out.copyWith(weather: w);
      }
    } on Object catch (e) {
      _log.warning('Ort/Wetter nicht ergänzt: $e');
    }
    return out;
  }

  /// Ort aus eingegebenem Namen; null, wenn die Ortssuche nichts findet (oder kein Netz da ist).
  static Future<DiaryLocation?> byName(String name) async {
    final text = name.trim();
    if (text.isEmpty) return null;
    final xy = await Weather.instance.geocode(text);
    if (xy == null) return null;
    return DiaryLocation(lat: xy.$1, lon: xy.$2, place: text);
  }
}
