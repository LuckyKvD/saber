import 'package:material_ui/material_ui.dart';
import 'package:saber/data/dash/dash_layout.dart';
import 'package:saber/pages/home/dash/dash_host.dart';

/// Beschreibung eines Widget-Typs: Name, Symbol, Größen, Einstellungen und Builder.
/// Neue Typen werden nur hier angemeldet; Startseite und Raster ändern sich dafür nicht.
class DashWidgetType {
  const DashWidgetType({
    required this.id,
    required this.name,
    required this.description,
    required this.icon,
    required this.minW,
    required this.minH,
    required this.defW,
    required this.defH,
    required this.maxW,
    required this.maxH,
    required this.builder,
    this.settings,
  });

  final String id, name, description;
  final IconData icon;
  final int minW, minH, defW, defH, maxW, maxH;

  /// Baut den Inhalt; [size] ist die aktuelle Größe in Zellen.
  final Widget Function(BuildContext context, DashHost host, DashItem item, DashSize size) builder;

  /// Einstellungsdialog; gibt die neuen Einstellungen zurück (null = abgebrochen). Ohne: kein Zahnrad.
  final Future<Map<String, dynamic>?> Function(BuildContext context, DashHost host, DashItem item)? settings;

  /// Größe auf den erlaubten Bereich begrenzen (und auf die Spaltenzahl). Bei [scale] 2 ist [w] in
  /// halben Zellen angegeben; die kleinste Breite ist dann eine halbe Zelle kleiner als [minW].
  ({int w, int h}) clampSize(int w, int h, int cols, {int scale = 1}) =>
      (w: w.clamp(minW * scale - (scale - 1), maxW * scale).clamp(1, cols), h: h.clamp(minH, maxH));
}

class DashRegistry {
  DashRegistry._();
  static final _types = <String, DashWidgetType>{};
  static final _order = <String>[];

  static void register(DashWidgetType t) {
    if (!_types.containsKey(t.id)) _order.add(t.id);
    _types[t.id] = t;
  }

  static DashWidgetType? byId(String id) => _types[id];
  static bool isKnown(String id) => _types.containsKey(id);
  static List<DashWidgetType> get all => [for (final id in _order) _types[id]!];
}
