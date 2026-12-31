/// Alle Stellschrauben von Tiefenlicht an einer Stelle. Längen in Welteinheiten, Zeiten in Sekunden.
abstract final class TlConfig {
  /// Kantenlänge einer Kachel und sichtbare Bildhöhe.
  static const tile = 32.0;
  static const viewHeight = 360.0;

  /// Fester Zeitschritt der Physik.
  static const step = 1 / 120;

  // Flug: ohne Stick schwebt der Hubschrauber und bremst rasch ab.
  static const thrust = 480.0;
  static const drag = 3.0;

  /// Kollisionskreis, etwas kleiner als die Grafik.
  static const mothRadius = 12.0;

  // Tankstationen: halbe Breite und höchste Aufsetzgeschwindigkeit.
  static const padHalf = 44.0;
  static const landSpeed = 170.0;

  // Treibstoff (0 bis 100) je Sekunde.
  static const drainIdle = 0.5;
  static const drainThrust = 0.7;
  static const charge = 35.0;
  static const repair = 25.0;
  static const lowFuel = 25.0;

  static const respawnAfter = 1.8;

  // Waffen: Bordkanone in Flugrichtung, Bomben fallen.
  static const shotSpeed = 430.0;
  static const shotLife = 0.8;
  static const shotPause = 0.18;
  static const bombPause = 0.5;
  static const bombGravity = 320.0;
  static const bombRadius = 52.0;
  static const bombDamage = 3;

  // Gegner: Reichweite, Vorwarnzeit und Pause in Sekunden, Schussgeschwindigkeit, Schaden an der Hülle.
  static const turretRange = 260.0;
  static const droneRange = 200.0;
  static const warn = 0.7;
  static const turretPause = 2.6;
  static const dronePause = 3.0;
  static const droneSpeed = 45.0;
  static const tankSpeed = 28.0;
  static const enemyShotSpeed = 140.0;
  static const enemyDamage = 20.0;
  static const batWake = 170.0;
  static const batSpeed = 75.0;
  static const batDamage = 10.0;
  static const mineDamage = 50.0;

  // Geisterhubschrauber.
  static const ghostSpeed = 75.0;
  static const ghostLife = 12.0;
  static const ghostFrom = 300.0;
  static const ghostDepth = 20 * tile;

  /// So weit neigt sich der Hubschrauber sichtbar; in diese Richtung schießt die Kanone.
  static const tiltShow = 0.75;

  /// Ohne Bomben rückt aus der Notreserve nach so vielen Sekunden eine nach.
  static const reserveAfter = 8.0;

  // Power-Ups.
  static const powerReach = 30.0;
  static const powerSeconds = 15.0;
  static const powerAhead = 130.0;

  // Retten: langsam dicht darüber fliegen.
  static const personHeight = 16.0;
  static const rescueReach = 52.0;
  static const rescueSpeed = 110.0;

  // Bohranlage und Flucht.
  static const plantRadius = 22.0;
  static const plantHits = 14;
  static const escapeSeconds = 120.0;

  // Endgegner: Größe, Treffer, Reichweite, Vorwarnung und Pause.
  static const bossRadius = 30.0;
  static const bossRange = 320.0;
  static const bossPause = 2.4;

  // Tropfsteine: Zittern vor dem Fall, Fallbeschleunigung, Schaden.
  static const dripShake = 0.35;
  static const dripGravity = 420.0;
  static const dripDamage = 40.0;

  // Windkamine: Beschleunigung, schwächer als der eigene Schub.
  static const wind = 260.0;

  // Hebewerk: ein Takt und wie lange das Tor darin zu ist.
  static const gateCycle = 5.5;
  static const gateClosed = 2.0;
  static const gateWarn = 0.8;

  // Sporenpilze: Wolke, Takt und Schaden je Sekunde.
  static const sporeRadius = 55.0;
  static const sporeCycle = 5.0;
  static const sporeActive = 2.5;
  static const sporeDamage = 16.0;
}
