import 'package:saber/data/dash/dash_layout.dart';

/// Änderungen am Layout als reine Funktionen (ohne Oberfläche, gut testbar).
abstract final class DashOps {
  /// Fügt ein Widget des Typs [type] in Größe [w]×[h] an der ersten freien Stelle ein.
  static (DashLayout, DashItem) add(DashLayout l, String type, int w, int h) {
    w = w.clamp(1, l.cols);
    final spot = DashGrid.firstFree(l.items, w, h, l.cols);
    final it = DashItem(id: DashGrid.newId(l.items, type), type: type, x: spot.x, y: spot.y, w: w, h: h);
    return (l.withItems([...l.items, it]), it);
  }

  static DashLayout remove(DashLayout l, String id) => l.withItems([for (final i in l.items) if (i.id != id) i]);

  /// Stellt ein entferntes Widget wieder her; was dort inzwischen steht, weicht nach unten aus.
  static DashLayout restore(DashLayout l, DashItem it) {
    if (l.byId(it.id) != null) return l;
    final fixed = it.copyWith(w: it.w.clamp(1, l.cols));
    final withIt = l.withItems([...l.items, fixed.copyWith(x: fixed.x.clamp(0, l.cols - fixed.w))]);
    // Das wiederhergestellte Widget behält seinen Platz, andere rücken ab.
    return l.withItems(DashGrid.place(withIt.items, it.id, fixed.x, fixed.y, fixed.w, fixed.h, l.cols));
  }

  static DashLayout setSettings(DashLayout l, String id, Map<String, dynamic> settings) =>
      l.withItems([for (final i in l.items) i.id == id ? i.copyWith(settings: settings) : i]);
}
