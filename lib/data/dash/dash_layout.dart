import 'dart:convert';
import 'dart:math' as math;

/// Ein Widget auf der Startseite: Typ, Platz im Raster (in Zellen) und Einstellungen.
class DashItem {
  const DashItem({
    required this.id,
    required this.type,
    required this.x,
    required this.y,
    required this.w,
    required this.h,
    this.settings = const {},
  });

  final String id;
  final String type;
  final int x, y, w, h;
  final Map<String, dynamic> settings;

  int get right => x + w;
  int get bottom => y + h;

  DashItem copyWith({int? x, int? y, int? w, int? h, Map<String, dynamic>? settings}) => DashItem(
    id: id,
    type: type,
    x: x ?? this.x,
    y: y ?? this.y,
    w: w ?? this.w,
    h: h ?? this.h,
    settings: settings ?? this.settings,
  );

  bool overlaps(DashItem o) => x < o.right && o.x < right && y < o.bottom && o.y < bottom;

  Map<String, dynamic> toJson() => {'id': id, 'typ': type, 'x': x, 'y': y, 'breite': w, 'hoehe': h, 'einstellungen': settings};

  /// null bei defekten Einträgen (fehlende oder unsinnige Felder).
  static DashItem? tryParse(Object? raw) {
    try {
      if (raw is! Map) return null;
      final id = raw['id'];
      final type = raw['typ'];
      final x = raw['x'];
      final y = raw['y'];
      final w = raw['breite'];
      final h = raw['hoehe'];
      if (id is! String || id.isEmpty || type is! String || type.isEmpty) return null;
      if (x is! int || y is! int || w is! int || h is! int) return null;
      if (x < 0 || y < 0 || w < 1 || h < 1 || x > 1000 || y > 10000 || w > 1000 || h > 1000) return null;
      final s = raw['einstellungen'];
      return DashItem(id: id, type: type, x: x, y: y, w: w, h: h, settings: s is Map ? Map<String, dynamic>.from(s) : const {});
    } on Object {
      return null;
    }
  }
}

/// Das ganze Layout einer Startseite für eine Spaltenzahl.
class DashLayout {
  const DashLayout({required this.cols, required this.items, this.schemaVersion = currentSchema});

  /// Version des gespeicherten Formats. Neuere (unbekannte) Versionen werden nicht gelesen.
  static const currentSchema = 1;

  final int schemaVersion;
  final int cols;
  final List<DashItem> items;

  DashItem? byId(String id) {
    for (final i in items) {
      if (i.id == id) return i;
    }
    return null;
  }

  int get rows => items.fold(0, (m, i) => math.max(m, i.bottom));

  DashLayout withItems(List<DashItem> l) => DashLayout(cols: cols, items: l);

  Map<String, dynamic> toJson() => {'schemaVersion': schemaVersion, 'spalten': cols, 'widgets': [for (final i in items) i.toJson()]};

  String encode() => jsonEncode(toJson());

  /// Liest ein Layout. Defekte oder unbekannte Einträge ([known] sagt, welche Typen es gibt)
  /// werden übersprungen. Gibt null zurück, wenn gar nichts Brauchbares da ist.
  static DashLayout? tryDecode(String? raw, {bool Function(String type)? known}) {
    if (raw == null || raw.isEmpty) return null;
    try {
      final j = jsonDecode(raw);
      if (j is! Map) return null;
      final v = j['schemaVersion'];
      if (v is! int || v < 1 || v > currentSchema) return null;
      final cols = j['spalten'];
      if (cols is! int || cols < 1 || cols > 48) return null;
      final list = j['widgets'];
      if (list is! List) return null;
      final seen = <String>{};
      final items = <DashItem>[];
      for (final e in list) {
        final it = DashItem.tryParse(e);
        if (it == null || !seen.add(it.id)) continue;
        if (known != null && !known(it.type)) continue;
        items.add(it);
      }
      return DashLayout(cols: cols, items: items);
    } on Object {
      return null;
    }
  }
}

/// Raster: Spaltenzahl nach Breite, Kollisionen, freie Plätze.
abstract final class DashGrid {
  /// ≥ 1200 dp → 12 Spalten, 600–1199 dp → 8, darunter 4.
  static int colsFor(double width) => width >= 1200 ? 12 : (width >= 600 ? 8 : 4);

  /// Zellen je „alter“ Spalte: auf schmalen Bildschirmen (Handy hochkant) ist jede Zelle halb so
  /// breit, damit sich Widgets in feineren Schritten verbreitern lassen. Sonst 1.
  static int scaleFor(double width) => width < 600 ? 2 : 1;

  /// Spaltenzahl einschließlich der feineren Einteilung ([scaleFor]).
  static int fineColsFor(double width) => colsFor(width) * scaleFor(width);

  /// Feste Zeilenhöhe in dp.
  static const rowHeight = 80.0;

  /// Abstand zwischen den Widgets in dp.
  static const gap = 8.0;

  /// Legt [moved] auf den Platz ([x],[y],[w],[h]) und schiebt alle überlappenden anderen
  /// Widgets nach unten, bis nichts mehr überlappt. Ausgang ist immer [items] (ein Zug
  /// beginnt also stets vom unveränderten Stand, dann kehren Widgets beim Zurückziehen an
  /// ihren Platz zurück).
  static List<DashItem> place(List<DashItem> items, String id, int x, int y, int w, int h, int cols) {
    w = w.clamp(1, cols);
    x = x.clamp(0, cols - w);
    y = math.max(0, y);
    final moved = items.firstWhere((i) => i.id == id).copyWith(x: x, y: y, w: w, h: h);
    final byId = _settle(moved, [for (final i in items) if (i.id != id) i]);
    return [for (final i in items) byId[i.id]!];
  }

  /// Wie [place], aber der Platz des verschobenen Widgets bleibt unangetastet; alle anderen
  /// werden der Reihe nach (oben links zuerst) so weit nach unten gesetzt, wie nötig.
  static Map<String, DashItem> _settle(DashItem moved, List<DashItem> others) {
    final order = [...others]..sort((a, b) => a.y != b.y ? a.y.compareTo(b.y) : a.x.compareTo(b.x));
    final fixed = <DashItem>[moved];
    for (var it in order) {
      var guard = 0;
      while (guard++ < 10000) {
        DashItem? hit;
        for (final f in fixed) {
          if (f.overlaps(it)) {
            hit = f;
            break;
          }
        }
        if (hit == null) break;
        it = it.copyWith(y: hit.bottom);
      }
      fixed.add(it);
    }
    return {for (final f in fixed) f.id: f};
  }

  /// Bringt ein Layout ohne Überlappung auf [cols] Spalten (Breite und Lage begrenzen, dann auflösen).
  static DashLayout normalize(DashLayout l, int cols) {
    final clamped = [
      for (final i in l.items)
        () {
          final w = i.w.clamp(1, cols);
          return i.copyWith(w: w, x: i.x.clamp(0, cols - w));
        }(),
    ];
    final order = [...clamped]..sort((a, b) => a.y != b.y ? a.y.compareTo(b.y) : a.x.compareTo(b.x));
    final fixed = <DashItem>[];
    for (var it in order) {
      var guard = 0;
      while (guard++ < 10000) {
        final hit = fixed.where((f) => f.overlaps(it)).firstOrNull;
        if (hit == null) break;
        it = it.copyWith(y: hit.bottom);
      }
      fixed.add(it);
    }
    final byId = {for (final f in fixed) f.id: f};
    return DashLayout(cols: cols, items: [for (final i in clamped) byId[i.id]!]);
  }

  /// Erste freie Stelle (zeilenweise von oben links) für ein Widget der Größe [w]×[h].
  static ({int x, int y}) firstFree(List<DashItem> items, int w, int h, int cols) {
    w = w.clamp(1, cols);
    for (var y = 0; y < 100000; y++) {
      for (var x = 0; x + w <= cols; x++) {
        final probe = DashItem(id: '_', type: '_', x: x, y: y, w: w, h: h);
        if (!items.any((i) => i.overlaps(probe))) return (x: x, y: y);
      }
    }
    return (x: 0, y: items.fold(0, (m, i) => math.max(m, i.bottom)));
  }

  /// Neue, eindeutige Kennung.
  static String newId(Iterable<DashItem> items, String type) {
    final ids = {for (final i in items) i.id};
    var n = 1;
    while (ids.contains('$type-$n')) {
      n++;
    }
    return '$type-$n';
  }
}
