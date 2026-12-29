import 'package:saber/data/sheet/sheet_formula.dart';
import 'package:saber/data/sheet/sheet_model.dart';

/// Ein Diagramm auf einem Blatt. Lage und Größe in Pixeln des Blatts (Zoom 1).
class SheetChart {
  SheetChart({
    required this.type,
    required this.c1,
    required this.r1,
    required this.c2,
    required this.r2,
    this.title = '',
    this.header = true,
    this.labels = true,
    this.byRows = false,
    this.legend = true,
    this.x = 24,
    this.y = 24,
    this.w = 360,
    this.h = 240,
    this.colors = const [],
    this.xTitle = '',
    this.yTitle = '',
    this.src,
    this.lc,
    this.hole = false,
  });

  /// Blatt mit den Daten, falls das Diagramm auf einem anderen Blatt liegt.
  String? src;

  /// Eigene Spalte (bei Reihen in Zeilen: Zeile) der Rubriken, wenn sie nicht
  /// direkt neben den Werten steht.
  int? lc;

  /// Kreis mit Loch (Ring).
  bool hole;

  /// Nummer des Blatts, aus dem die Zahlen kommen.
  int dataSheet(Workbook wb, int si) =>
      src == null ? si : (wb.sheetIndexByName(src!) ?? -1);

  /// Erste Zeile und Spalte der Werte.
  int get top => r1 + (header && !(byRows && lc != null) ? 1 : 0);
  int get left => c1 + (labels && !(!byRows && lc != null) ? 1 : 0);

  /// Freiwillig: Farbe je Reihe (ARGB) und Titel der Achsen.
  List<int> colors;
  String xTitle, yTitle;

  /// column (Säulen), bar (Balken), line (Linie), pie (Kreis), scatter (Punkte),
  /// radar (Netz), waterfall (Wasserfall: erste Reihe als Veränderungen)
  String type;
  int c1, r1, c2, r2;
  String title;

  /// Erste Zeile enthält die Namen der Reihen, erste Spalte die Rubriken.
  bool header, labels;

  /// Reihen stehen in Zeilen statt in Spalten.
  bool byRows;
  bool legend;
  double x, y, w, h;

  static const typeNames = {
    'column': 'Säulen',
    'bar': 'Balken',
    'line': 'Linie',
    'pie': 'Kreis',
    'scatter': 'Streudiagramm (Punkte)',
    'radar': 'Netz',
    'waterfall': 'Wasserfall',
  };

  SheetChart copy() => SheetChart(
    type: type,
    c1: c1,
    r1: r1,
    c2: c2,
    r2: r2,
    title: title,
    header: header,
    labels: labels,
    byRows: byRows,
    legend: legend,
    x: x,
    y: y,
    w: w,
    h: h,
    colors: [...colors],
    xTitle: xTitle,
    yTitle: yTitle,
    src: src,
    lc: lc,
    hole: hole,
  );

  Map<String, dynamic> toJson() => {
    't': type,
    'r': [c1, r1, c2, r2],
    if (title.isNotEmpty) 'n': title,
    if (!header) 'h': 0,
    if (!labels) 'l': 0,
    if (byRows) 'z': 1,
    if (!legend) 'g': 0,
    'p': [x, y, w, h],
    if (colors.isNotEmpty) 'c': colors,
    if (xTitle.isNotEmpty) 'xt': xTitle,
    if (yTitle.isNotEmpty) 'yt': yTitle,
    if (src != null) 'src': src,
    if (lc != null) 'lc': lc,
    if (hole) 'o': 1,
  };

  static SheetChart? fromJson(Map<String, dynamic> j) {
    final r = (j['r'] as List?)?.map((e) => (e as num).toInt()).toList();
    final p = (j['p'] as List?)?.map((e) => (e as num).toDouble()).toList();
    final t = j['t'] as String?;
    if (r == null || r.length != 4 || p == null || p.length != 4 || t == null || !typeNames.containsKey(t)) {
      return null;
    }
    if (r[0] < 0 || r[1] < 0 || r[2] < r[0] || r[3] < r[1] || r[2] >= maxSheetCols || r[3] >= maxSheetRows) return null;
    return SheetChart(
      type: t,
      c1: r[0],
      r1: r[1],
      c2: r[2],
      r2: r[3],
      title: (j['n'] as String?) ?? '',
      header: j['h'] != 0,
      labels: j['l'] != 0,
      byRows: j['z'] == 1,
      legend: j['g'] != 0,
      x: p[0],
      y: p[1],
      w: p[2].clamp(80, 4000).toDouble(),
      h: p[3].clamp(60, 4000).toDouble(),
      colors: [for (final v in (j['c'] as List?) ?? const []) if (v is num) v.toInt()],
      xTitle: (j['xt'] as String?) ?? '',
      yTitle: (j['yt'] as String?) ?? '',
      src: j['src'] is String ? j['src'] as String : null,
      lc: j['lc'] is num ? (j['lc'] as num).toInt() : null,
      hole: j['o'] == 1,
    );
  }
}

/// Zahlen eines Diagramms, aus dem Blatt gelesen.
class ChartData {
  ChartData(this.cats, this.names, this.series, [this.xs = const []]);

  /// Zahlen der Rubriken (für Streudiagramme); null, wo keine Zahl steht.
  final List<double?> xs;
  final List<String> cats;
  final List<String> names;

  /// Je Reihe ein Wert pro Rubrik (null = leer).
  final List<List<double?>> series;

  bool get isEmpty => series.isEmpty || cats.isEmpty;
}

/// Liest die Daten des Diagramms aus der Arbeitsmappe (immer aktuell).
///
/// Normal stehen die Reihen in Spalten: Kopfzeile = Namen der Reihen, erste
/// Spalte = Rubriken. Bei „Reihen in Zeilen“ ist es umgekehrt.
ChartData buildChartData(Workbook wb, int si, SheetChart ch) {
  // Höchstens 400 Zeilen/Spalten, damit riesige Bereiche nichts ausbremsen.
  final r2 = ch.r2 < ch.r1 + 400 ? ch.r2 : ch.r1 + 400;
  final c2 = ch.c2 < ch.c1 + 400 ? ch.c2 : ch.c1 + 400;
  final top = ch.top;
  final left = ch.left;
  final di = ch.dataSheet(wb, si);
  if (di < 0) return ChartData(const [], const [], const []);
  String show(int c, int r) => wb.displayAt(di, c, r);
  double? num(int c, int r) {
    final v = wb.valueAt(di, c, r);
    return v is double ? v : null;
  }

  final cats = <String>[];
  final names = <String>[];
  final series = <List<double?>>[];
  if (top > r2 || left > c2) return ChartData(cats, names, series);
  if (!ch.byRows) {
    for (var r = top; r <= r2; r++) {
      cats.add(ch.labels ? show(ch.lc ?? ch.c1, r) : '${r - top + 1}');
    }
    for (var c = left; c <= c2 && series.length < 24; c++) {
      names.add(ch.header ? show(c, ch.r1) : 'Reihe ${c - left + 1}');
      series.add([for (var r = top; r <= r2; r++) num(c, r)]);
    }
  } else {
    for (var c = left; c <= c2; c++) {
      cats.add(ch.header ? show(c, ch.lc ?? ch.r1) : '${c - left + 1}');
    }
    for (var r = top; r <= r2 && series.length < 24; r++) {
      names.add(ch.labels ? show(ch.c1, r) : 'Reihe ${r - top + 1}');
      series.add([for (var c = left; c <= c2; c++) num(c, r)]);
    }
  }
  final xs = <double?>[
    if (ch.labels && !ch.byRows)
      for (var r = top; r <= r2; r++) num(ch.lc ?? ch.c1, r)
    else if (ch.header && ch.byRows)
      for (var c = left; c <= c2; c++) num(c, ch.lc ?? ch.r1),
  ];
  return ChartData(cats, names, series, xs);
}
