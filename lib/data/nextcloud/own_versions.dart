import 'package:crypto/crypto.dart' show sha256;
import 'package:flutter/foundation.dart' show visibleForTesting;

/// Feder: Prüfsummen der Inhalte, die dieses Gerät zum Hochladen gelesen oder
/// vom Server geholt hat (pro Datei die letzten acht, nur im Speicher). Eine
/// Server- oder Lokalfassung mit gleichem Inhalt ist keine fremde Änderung.
/// Hintergrund: Beim langen Schreiben wird die Datei oft gespeichert. Läuft ein
/// Upload noch, während der nächste prüft, sah der Abgleich den eigenen
/// Zwischenstand auf dem Server als „fremde“ Änderung und legte eine Konfliktkopie an.
class OwnVersions {
  OwnVersions._();

  static final _m = <String, List<String>>{};

  static String hash(List<int> bytes) => sha256.convert(bytes).toString();

  static void add(String rel, List<int> plain) {
    final h = hash(plain);
    final l = _m.putIfAbsent(rel, () => <String>[]);
    if (l.contains(h)) return;
    l.add(h);
    if (l.length > 8) l.removeAt(0);
  }

  static bool has(String rel, List<int> plain) => _m[rel]?.contains(hash(plain)) ?? false;

  @visibleForTesting
  static void clear() => _m.clear();
}
