import 'dart:math';

/// Feder: lustige Namen für Computergegner, passend zur Farbe ihres Sitzes (höchstens 14 Zeichen).
abstract class ComputerNames {
  /// Ludo: Rot, Blau, Gelb, Grün.
  static const ludo = <List<String>>[
    ['Lava-Lotte', 'Tomaten-Toni', 'Glutkopf Gus', 'Rotbart Rudi'],
    ['Eisbär Ede', 'Blaubeer-Bernd', 'Neptun Nils', 'Käpt’n Blau'],
    ['Bananen-Bruno', 'Sonnen-Sven', 'Zitronen-Zoe', 'Küken Kalle'],
    ['Schleim-Gus', 'Frosch-Fritz', 'Gurken-Gerda', 'Alien Alfred'],
  ];

  /// Ein Name für den Sitz [seat] (0 Rot, 1 Blau, 2 Gelb, 3 Grün); [seed] macht ihn reproduzierbar.
  static String ludoName(int seat, [Random? rnd]) {
    final l = ludo[seat.clamp(0, 3)];
    return l[(rnd ?? Random()).nextInt(l.length)];
  }

  /// Ist das ein vom Programm vergebener Computername (oder ein alter „Computer …“-Name)?
  static bool isComputerName(String n) => n.startsWith('Computer') || ludo.any((l) => l.contains(n));
}
