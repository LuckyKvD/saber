/// Eine Übertragung ist gerade nicht erlaubt (Roaming außerhalb der Länderliste, Datensparmodus,
/// Hintergrund-Schalter). Bewusst keine Netzwerk-Ausnahme: sie darf Feder nicht für „offline“ halten.
class NetBlockedException implements Exception {
  const NetBlockedException(this.message);
  final String message;
  @override
  String toString() => message;
}
