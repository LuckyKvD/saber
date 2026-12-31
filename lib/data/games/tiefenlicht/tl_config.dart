/// Alle Stellschrauben von Tiefenlicht an einer Stelle. Längen in Welteinheiten, Zeiten in Sekunden.
abstract final class TlConfig {
  /// Kantenlänge einer Kachel und sichtbare Bildhöhe (die Motte ist rund ein Neuntel davon).
  static const tile = 32.0;
  static const viewHeight = 360.0;

  /// Fester Zeitschritt der Physik.
  static const step = 1 / 120;

  // Flug: Schub, sanftes Absinken ohne Schub, Trägheit (kleiner = träger).
  static const thrust = 520.0;
  static const gravity = 110.0;
  static const drag = 1.7;

  /// Kollisionskreis, etwas kleiner als die Grafik.
  static const mothRadius = 14.0;

  // Wände: Rückprall, freie Aufprallgeschwindigkeit, Schaden je Einheit darüber.
  static const bounce = 0.45;
  static const softImpact = 70.0;
  static const hardImpact = 250.0;
  static const damagePerSpeed = 0.14;

  // Seil und Last.
  static const ropeMin = 26.0;
  static const ropeMax = 110.0;
  static const ropeGrab = 90.0;
  static const ropeSpeed = 60.0;
  static const coreRadius = 9.0;
  static const coreMass = 0.35;
  static const coreGravity = 260.0;
  static const coreDrag = 0.45;

  /// Schub mit Last.
  static const loadedThrust = 0.85;

  /// Ab diesem Aufprall leidet der Glutkern, und so stark.
  static const coreSoftImpact = 130.0;
  static const coreDamagePerSpeed = 0.004;

  // Energie (0 bis 100) je Sekunde.
  static const drainIdle = 0.15;
  static const drainThrust = 0.9;
  static const drainLightBright = 0.5;
  static const drainLightDim = 0.15;
  static const charge = 28.0;
  static const repair = 9.0;

  /// Schub ohne Energie: es geht noch langsam zur nächsten Ladestelle.
  static const emptyThrust = 0.4;
  static const lowEnergy = 20.0;

  /// Abstand zum Turm beim Abliefern und zum Laden.
  static const towerReach = 46.0;

  static const respawnAfter = 1.8;
  static const lives = 3;

  // Waffen: Bordkanone in Blickrichtung, Bomben fallen.
  static const shotSpeed = 430.0;
  static const shotLife = 0.8;
  static const shotPause = 0.18;
  static const shotEnergy = 0.25;
  static const bombPause = 0.7;
  static const bombEnergy = 1.0;
  static const bombGravity = 320.0;
  static const bombRadius = 48.0;
  static const bombDamage = 3;

  // Gegner: Reichweite, Vorwarnzeit und Pause in Sekunden, Schussgeschwindigkeit, Schaden an der Hülle.
  static const turretRange = 270.0;
  static const droneRange = 210.0;
  static const warn = 0.7;
  static const turretPause = 2.4;
  static const dronePause = 2.8;
  static const droneSpeed = 45.0;
  static const enemyShotSpeed = 150.0;
  static const enemyDamage = 10.0;
  static const batWake = 170.0;
  static const batSpeed = 85.0;
  static const batDamage = 8.0;

  /// Schaden je Sekunde im Wasser.
  static const waterDamage = 5.0;

  // Retten.
  static const personHeight = 16.0;
  static const personSpeed = 45.0;
  static const landReach = 80.0;
  static const boardAt = 18.0;

  // Bohranlage und Flucht.
  static const plantRadius = 22.0;
  static const plantHits = 14;
  static const escapeSeconds = 60.0;
}
