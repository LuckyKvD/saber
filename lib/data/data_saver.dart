import 'package:flutter/foundation.dart';
import 'package:saber/data/net/net_policy.dart';
import 'package:saber/data/prefs.dart';

/// Datensparmodus: Solange die Verbindung Mobilfunk oder Roaming ist, bleiben die großen Dinge
/// (Filme und Live-TV, Speichern aus der Mediathek, Browser-Downloads, Modell-Downloads) zurück,
/// bis WLAN da ist oder der Modus für eine Stunde ausgesetzt wird. Kleines (Mail-Kopfzeilen,
/// Kalender, Aufgaben, Wetter) läuft weiter. Ein Netz-Sperrschalter ist das ausdrücklich nicht.
abstract class DataSaver {
  const DataSaver._();

  /// Für Tests austauschbar.
  static DateTime Function() clock = DateTime.now;

  static DateTime? _allowUntil;

  /// Zählt hoch, wenn die Aussetzung sich ändert (für die Anzeige).
  static final changed = ValueNotifier<int>(0);

  /// Reine Entscheidung: gespart wird nur bei eingeschaltetem Modus und Mobilfunk oder Roaming.
  static bool decide({required bool on, required String kind}) => on && (kind == 'cell' || kind == 'roaming');

  static bool get tempAllowed => _allowUntil != null && clock().isBefore(_allowUntil!);

  /// `true`, wenn große Zugriffe gerade zurückgehalten werden.
  static bool get active {
    if (tempAllowed) return false;
    // Zuerst die Verbindungsart: im WLAN (und in Tests) wird die Einstellung gar nicht erst gelesen.
    final (kind, metered, _) = NetPolicy.observed();
    // Getaktetes WLAN (Hotspot) zählt wie Mobilfunk.
    final k = kind == 'wifi' && metered ? 'cell' : kind;
    if (k != 'cell' && k != 'roaming') return false;
    return decide(on: stows.dataSaver.value, kind: k);
  }

  /// Hinweistext für [what] (zum Beispiel „Der Film“), oder `null`, wenn es erlaubt ist.
  static String? blockMessage(String what) => active
      ? '$what wartet auf WLAN, denn der Datensparmodus ist an. '
            'In den Einstellungen unter „Netzwerk“ lässt er sich für eine Stunde aussetzen.'
      : null;

  /// Setzt den Modus für eine begrenzte Zeit aus.
  static void allowFor(Duration d) {
    _allowUntil = clock().add(d);
    NetPolicy.saverPaused = () => tempAllowed;
    changed.value++;
  }

  static void reset() {
    _allowUntil = null;
    changed.value++;
  }
}
