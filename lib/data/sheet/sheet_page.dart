import 'package:saber/data/sheet/sheet_model.dart';

/// Seitenlayout eines Blatts, wie es aus Excel- oder OpenDocument-Dateien stammt.
/// Alle Maße in Punkt; [top]/[bottom] reichen vom Blattrand bis zum Tabellenbereich,
/// [headerDist]/[footerDist] vom Blattrand bis zur Kopf- bzw. Fußzeile.
class SheetPage {
  SheetPage({
    this.paper = 'A4',
    this.landscape = false,
    this.left = 50.4,
    this.right = 50.4,
    this.top = 54,
    this.bottom = 54,
    this.headerDist = 21.6,
    this.footerDist = 21.6,
    this.scale = 100,
    this.fit = false,
    this.fitW = 1,
    this.fitH = 1,
    this.header = '',
    this.footer = '',
    this.gridlines = false,
    this.headings = false,
    this.centerH = false,
    this.centerV = false,
    this.area,
    this.repeatRows,
    this.repeatCols,
  });

  /// Papierformate (Breite, Höhe im Hochformat) und ihre Nummern in Excel.
  static const papers = <String, (double, double)>{
    'A3': (841.89, 1190.55),
    'A4': (595.28, 841.89),
    'A5': (419.53, 595.28),
    'Letter': (612, 792),
    'Legal': (612, 1008),
  };
  static const excelPaper = <String, int>{'Letter': 1, 'Legal': 5, 'A3': 8, 'A4': 9, 'A5': 11};

  /// Name des Formats mit der nächstliegenden Größe.
  static String paperFor(double w, double h) {
    final a = w < h ? w : h, b = w < h ? h : w;
    var best = 'A4';
    var diff = double.infinity;
    for (final e in papers.entries) {
      final d = (e.value.$1 - a).abs() + (e.value.$2 - b).abs();
      if (d < diff) {
        diff = d;
        best = e.key;
      }
    }
    return best;
  }

  String paper;
  bool landscape;
  double left, right, top, bottom, headerDist, footerDist;

  /// Maßstab in Prozent, wenn nicht [fit].
  int scale;

  /// Auf [fitW] Seiten breit und [fitH] Seiten hoch anpassen; 0 = beliebig viele.
  bool fit;
  int fitW, fitH;

  /// „links|mitte|rechts“ oder nur ein Text (mittig), Platzhalter wie beim Drucken.
  String header, footer;
  bool gridlines, headings, centerH, centerV;

  /// Druckbereich und auf jeder Seite wiederholte Zeilen/Spalten (0-basiert, einschließlich).
  MergeRange? area;
  (int, int)? repeatRows, repeatCols;

  Map<String, dynamic> toJson() => {
    'p': paper,
    if (landscape) 'q': 1,
    'm': [left, right, top, bottom, headerDist, footerDist],
    if (scale != 100) 's': scale,
    if (fit) 'f': [fitW, fitH],
    if (header.isNotEmpty) 'h': header,
    if (footer.isNotEmpty) 'u': footer,
    if (gridlines) 'g': 1,
    if (headings) 'k': 1,
    if (centerH) 'ch': 1,
    if (centerV) 'cv': 1,
    if (area != null) 'a': [area!.c1, area!.r1, area!.c2, area!.r2],
    if (repeatRows != null) 'rr': [repeatRows!.$1, repeatRows!.$2],
    if (repeatCols != null) 'rc': [repeatCols!.$1, repeatCols!.$2],
  };

  static SheetPage fromJson(Map<String, dynamic> j) {
    final p = SheetPage(
      paper: papers.containsKey(j['p']) ? j['p'] as String : 'A4',
      landscape: j['q'] == 1,
      scale: j['s'] is num ? (j['s'] as num).toInt() : 100,
      header: j['h'] is String ? j['h'] as String : '',
      footer: j['u'] is String ? j['u'] as String : '',
      gridlines: j['g'] == 1,
      headings: j['k'] == 1,
      centerH: j['ch'] == 1,
      centerV: j['cv'] == 1,
    );
    List<int>? ints(Object? v, int n) => v is List && v.length == n && v.every((e) => e is num) ? [for (final e in v) (e as num).toInt()] : null;
    final m = j['m'];
    if (m is List && m.length == 6 && m.every((e) => e is num)) {
      final v = [for (final e in m) (e as num).toDouble()];
      p
        ..left = v[0]
        ..right = v[1]
        ..top = v[2]
        ..bottom = v[3]
        ..headerDist = v[4]
        ..footerDist = v[5];
    }
    final f = ints(j['f'], 2);
    if (f != null) {
      p
        ..fit = true
        ..fitW = f[0]
        ..fitH = f[1];
    }
    final a = ints(j['a'], 4);
    if (a != null) p.area = MergeRange(a[0], a[1], a[2], a[3]);
    final rr = ints(j['rr'], 2), rc = ints(j['rc'], 2);
    if (rr != null) p.repeatRows = (rr[0], rr[1]);
    if (rc != null) p.repeatCols = (rc[0], rc[1]);
    return p;
  }

  /// Verschiebt Druckbereich und Wiederholungen, wenn Zeilen/Spalten eingefügt oder gelöscht werden.
  void shift(bool rows, int at, int delta) {
    (int, int)? move(int a, int b) {
      if (delta > 0) return (a >= at ? a + delta : a, b >= at ? b + delta : b);
      final k = -delta;
      final na = a < at ? a : (a >= at + k ? a - k : at);
      final nb = b < at ? b : (b >= at + k ? b - k : at - 1);
      return nb < na ? null : (na, nb);
    }

    final r = area;
    if (r != null) {
      final m = rows ? move(r.r1, r.r2) : move(r.c1, r.c2);
      area = m == null ? null : (rows ? MergeRange(r.c1, m.$1, r.c2, m.$2) : MergeRange(m.$1, r.r1, m.$2, r.r2));
    }
    final rep = rows ? repeatRows : repeatCols;
    if (rep != null) {
      final m = move(rep.$1, rep.$2);
      if (rows) {
        repeatRows = m;
      } else {
        repeatCols = m;
      }
    }
  }

  // ------------------------------------------------ Kopf- und Fußzeile (Excel)

  static const _codes = {'P': '{Seite}', 'N': '{Seiten}', 'A': '{Blatt}', 'D': '{Datum}', 'T': '{Zeit}'};

  /// Excel-Schreibweise (`&L…&C…&R…`) in „links|mitte|rechts“; Schriftangaben entfallen.
  static String fromExcelText(String t) {
    final parts = [StringBuffer(), StringBuffer(), StringBuffer()];
    var at = 1;
    for (var i = 0; i < t.length; i++) {
      final ch = t[i];
      if (ch != '&' || i + 1 >= t.length) {
        parts[at].write(ch == '|' ? '/' : ch);
        continue;
      }
      final n = t[++i];
      if (n == '&') {
        parts[at].write('&');
      } else if (n == 'L') {
        at = 0;
      } else if (n == 'C') {
        at = 1;
      } else if (n == 'R') {
        at = 2;
      } else if (_codes.containsKey(n)) {
        parts[at].write(_codes[n]);
      } else if (n == '"') {
        final end = t.indexOf('"', i + 1);
        if (end > 0) i = end;
      } else if (n == 'K') {
        i += 6;
      } else if (RegExp(r'\d').hasMatch(n)) {
        while (i + 1 < t.length && RegExp(r'\d').hasMatch(t[i + 1])) {
          i++;
        }
      }
    }
    return join(parts[0].toString(), parts[1].toString(), parts[2].toString());
  }

  static String join(String l, String m, String r) => l.isEmpty && r.isEmpty ? m : '$l|$m|$r';

  static (String, String, String) split(String s) {
    final p = s.split('|');
    if (p.length == 1) return ('', p[0], '');
    return (p[0], p[1], p.length > 2 ? p[2] : '');
  }

  static String toExcelText(String s) {
    String esc(String x) {
      var o = x.replaceAll('&', '&&');
      for (final e in _codes.entries) {
        o = o.replaceAll(e.value, '&${e.key}');
      }
      return o;
    }

    final (l, m, r) = split(s);
    return [if (l.isNotEmpty) '&L${esc(l)}', if (m.isNotEmpty) '&C${esc(m)}', if (r.isNotEmpty) '&R${esc(r)}'].join();
  }
}
