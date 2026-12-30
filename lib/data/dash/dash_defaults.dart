import 'package:saber/data/dash/dash_layout.dart';

/// Kennungen der Widget-Typen (Phase 1).
abstract final class DashTypes {
  static const zuletzt = 'zuletzt';
  static const favoriten = 'favoriten';
  static const termine = 'termine';
  static const aufgaben = 'aufgaben';
  static const monat = 'monat';
  static const kontakte = 'kontakte';
  static const anrufe = 'anrufe';
  // Phase 2
  static const news = 'news';
  static const tag = 'tagesuebersicht';
  // Phase 3
  static const kino = 'kino';
  // Phase 4c
  static const notizErinnerungen = 'notiz_erinnerungen';
  // Phase 7
  static const agenda = 'agenda';
  static const mail = 'mail';
  static const wetter = 'wetter';
  static const wechsel = 'wechsel';
  static const androidWidget = 'android_widget';
  static const gesundheit = 'gesundheit';
  static const bewegung = 'bewegung';
  static const gesundheitVerlauf = 'gesundheit_verlauf';
  static const geburtstage = 'geburtstage';
  static const countdown = 'countdown';
  static const kurse = 'kurse';
}

/// Standard-Layouts, wenn für Gerät, Ausrichtung und Spaltenzahl noch nichts gespeichert ist.
abstract final class DashDefaults {
  /// Standard-Layout in feinerer Einteilung: das Layout für [coarseCols] Spalten, Lage und Breite mal [scale].
  static DashLayout scaled(int coarseCols, int scale) {
    final l = forCols(coarseCols);
    return DashLayout(cols: coarseCols * scale, items: [for (final i in l.items) i.copyWith(x: i.x * scale, w: i.w * scale)]);
  }

  static DashLayout forCols(int cols) {
    DashItem i(String t, int x, int y, int w, int h) => DashItem(id: '$t-1', type: t, x: x, y: y, w: w, h: h);
    final List<DashItem> items;
    if (cols >= 12) {
      // Breites Querformat: Band oben (zuletzt geöffnet, Favoriten), darunter Termine breit,
      // Aufgaben in der Mitte, rechts Monat, Kontakte, Anrufe.
      items = [
        i(DashTypes.zuletzt, 0, 0, 6, 2),
        i(DashTypes.favoriten, 6, 0, 6, 2),
        i(DashTypes.termine, 0, 2, 4, 8),
        i(DashTypes.aufgaben, 4, 2, 3, 8),
        i(DashTypes.monat, 7, 2, 5, 4),
        i(DashTypes.kontakte, 7, 6, 3, 4),
        i(DashTypes.anrufe, 10, 6, 2, 4),
      ];
    } else if (cols >= 8) {
      items = [
        i(DashTypes.zuletzt, 0, 0, 4, 2),
        i(DashTypes.favoriten, 4, 0, 4, 2),
        i(DashTypes.termine, 0, 2, 4, 5),
        i(DashTypes.aufgaben, 4, 2, 4, 5),
        i(DashTypes.monat, 0, 7, 4, 4),
        i(DashTypes.kontakte, 4, 7, 4, 4),
        i(DashTypes.anrufe, 0, 11, 8, 3),
      ];
    } else {
      items = [
        i(DashTypes.zuletzt, 0, 0, cols, 2),
        i(DashTypes.favoriten, 0, 2, cols, 2),
        i(DashTypes.termine, 0, 4, cols, 5),
        i(DashTypes.aufgaben, 0, 9, cols, 5),
        i(DashTypes.monat, 0, 14, cols, 4),
        i(DashTypes.kontakte, 0, 18, cols, 3),
        i(DashTypes.anrufe, 0, 21, cols, 4),
      ];
    }
    return DashLayout(cols: cols, items: items);
  }
}
