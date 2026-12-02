import 'dart:typed_data';
import 'dart:ui' as ui;

import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/documents.dart';

/// Eine zusammenhängende Gruppe von Strichen (z. B. eine Unterschrift) auf einer
/// Seite, als transparentes Bild gerendert.
class InkImage {
  const InkImage({required this.page, required this.rect, required this.png});
  final int page;

  /// Lage auf der Seite in Punkt.
  final Rect rect;
  final Uint8List png;
}

enum DocInkTool { pen, marker, eraser }

class _InkOp {
  _InkOp(this.page, this.strokes, {required this.added});
  final int page;
  final List<DocStroke> strokes;

  /// true = Striche wurden hinzugefügt, false = entfernt (Radierer).
  final bool added;
}

/// Zustand der Zeichenebene eines Dokuments: Werkzeug, Farbe, Strichstärke,
/// laufender Strich und Rückgängig-Liste. Die Striche selbst liegen im
/// [FederDoc] (Seite für Seite) und werden mit dem Dokument gespeichert.
class DocInk extends ChangeNotifier {
  FederDoc? _doc;
  VoidCallback? _changed;

  void attach(FederDoc doc, VoidCallback changed) {
    _doc = doc;
    _changed = changed;
    _undo.clear();
  }

  /// Vom Editor gesetzt: Textposition (Zeichenversatz) an einem Seitenpunkt in Punkt.
  int Function(int page, Offset pt)? offsetAt;

  bool active = false;
  DocInkTool tool = DocInkTool.pen;
  int color = 0xFF1D4ED8;
  double penWidth = 1.6;
  double markerWidth = 12;

  /// Auch mit dem Finger zeichnen (sonst nur Stift/Maus; der Finger scrollt).
  bool finger = false;

  final _undo = <_InkOp>[];
  bool get canUndo => _undo.isNotEmpty;

  /// Ein Strich oder Radieren läuft gerade (dann scrollt die Seite nicht mit).
  bool get drawing => _live != null || _erased != null;

  int? _livePage;
  List<double>? _live;
  _InkOp? _erased;

  static const colors = <int>[0xFF1D4ED8, 0xFF111827, 0xFFDC2626, 0xFF15803D, 0xFFFACC15];

  void setActive(bool v) {
    active = v;
    notifyListeners();
  }

  void update(void Function() f) {
    f();
    notifyListeners();
  }

  double get width => tool == DocInkTool.marker ? markerWidth : penWidth;

  /// Ob [kind] zeichnen darf.
  bool accepts(PointerDeviceKind kind) =>
      kind == PointerDeviceKind.stylus ||
      kind == PointerDeviceKind.invertedStylus ||
      kind == PointerDeviceKind.mouse ||
      (finger && kind == PointerDeviceKind.touch);

  // ------------------------------------------------------------- Eingabe

  void down(int page, Offset pt, {bool inverted = false}) {
    if (_doc == null) return;
    if (inverted || tool == DocInkTool.eraser) {
      _erased = _InkOp(page, [], added: false);
      _eraseAt(page, pt);
      notifyListeners();
      return;
    }
    _livePage = page;
    _live = [pt.dx, pt.dy];
    notifyListeners();
  }

  void move(int page, Offset pt) {
    if (_erased != null) {
      _eraseAt(page, pt);
      return;
    }
    final l = _live;
    if (l == null || page != _livePage) return;
    final dx = pt.dx - l[l.length - 2], dy = pt.dy - l[l.length - 1];
    if (dx * dx + dy * dy < 0.25) return;
    l
      ..add(pt.dx)
      ..add(pt.dy);
    notifyListeners();
  }

  void up() {
    final e = _erased;
    if (e != null) {
      _erased = null;
      if (e.strokes.isNotEmpty) {
        _undo.add(e);
        _changed?.call();
      }
      notifyListeners();
      return;
    }
    final l = _live, page = _livePage;
    _live = null;
    _livePage = null;
    if (l == null || page == null || _doc == null) return;
    final marker = tool == DocInkTool.marker;
    final stroke = DocStroke(color: color, w: width, marker: marker, pts: l);
    _doc!.ink.putIfAbsent(page, () => []).add(stroke);
    _undo.add(_InkOp(page, [stroke], added: true));
    _changed?.call();
    notifyListeners();
  }

  void cancel() {
    _live = null;
    _livePage = null;
    final e = _erased;
    _erased = null;
    if (e != null && e.strokes.isNotEmpty) {
      _undo.add(e);
      _changed?.call();
    }
    notifyListeners();
  }

  void _eraseAt(int page, Offset pt) {
    final list = _doc!.ink[page];
    if (list == null || list.isEmpty) return;
    const reach = 9.0;
    final hit = <DocStroke>[
      for (final s in list)
        if (_near(s, pt, reach + s.w / 2)) s,
    ];
    if (hit.isEmpty) return;
    list.removeWhere(hit.contains);
    _erased!.strokes.addAll(hit);
    notifyListeners();
  }

  static bool _near(DocStroke s, Offset p, double r) {
    final v = s.pts;
    if (v.length < 4) {
      return (Offset(v[0], v[1]) - p).distance <= r;
    }
    for (var i = 0; i + 3 < v.length; i += 2) {
      if (_segDist(p, Offset(v[i], v[i + 1]), Offset(v[i + 2], v[i + 3])) <= r) return true;
    }
    return false;
  }

  static double _segDist(Offset p, Offset a, Offset b) {
    final ab = b - a;
    final len2 = ab.dx * ab.dx + ab.dy * ab.dy;
    if (len2 == 0) return (p - a).distance;
    final t = (((p - a).dx * ab.dx + (p - a).dy * ab.dy) / len2).clamp(0.0, 1.0);
    return (p - (a + ab * t)).distance;
  }

  void undo() {
    if (_undo.isEmpty || _doc == null) return;
    final op = _undo.removeLast();
    final list = _doc!.ink.putIfAbsent(op.page, () => []);
    if (op.added) {
      list.removeWhere(op.strokes.contains);
    } else {
      list.addAll(op.strokes);
    }
    _changed?.call();
    notifyListeners();
  }

  // ------------------------------------------------- In Bilder umwandeln

  static Rect _bounds(DocStroke s) {
    var l = double.infinity, t = double.infinity, r = -double.infinity, b = -double.infinity;
    for (var i = 0; i + 1 < s.pts.length; i += 2) {
      l = math.min(l, s.pts[i]);
      r = math.max(r, s.pts[i]);
      t = math.min(t, s.pts[i + 1]);
      b = math.max(b, s.pts[i + 1]);
    }
    return Rect.fromLTRB(l, t, r, b).inflate(s.w / 2 + 1);
  }

  /// Fasst alle Striche des Dokuments nach Seite und Nähe zu Gruppen zusammen,
  /// rendert jede Gruppe als transparentes PNG und entfernt die Striche aus der
  /// Zeichenebene. Gibt die Bilder zurück (leer, wenn nichts zu tun war).
  Future<List<InkImage>> takeImages() async {
    final doc = _doc;
    if (doc == null) return const [];
    final out = <InkImage>[];
    for (final page in doc.ink.keys.toList()) {
      final strokes = doc.ink[page]!;
      if (strokes.isEmpty) continue;
      // Gruppen über sich (leicht vergrößert) berührende Umrisse bilden
      final rects = [for (final s in strokes) _bounds(s)];
      final group = List<int>.generate(strokes.length, (i) => i);
      int find(int i) => group[i] == i ? i : group[i] = find(group[i]);
      for (var i = 0; i < strokes.length; i++) {
        for (var j = i + 1; j < strokes.length; j++) {
          if (rects[i].inflate(18).overlaps(rects[j])) group[find(j)] = find(i);
        }
      }
      final byRoot = <int, List<int>>{};
      for (var i = 0; i < strokes.length; i++) {
        byRoot.putIfAbsent(find(i), () => []).add(i);
      }
      for (final idx in byRoot.values) {
        var box = rects[idx.first];
        for (final i in idx.skip(1)) {
          box = box.expandToInclude(rects[i]);
        }
        box = box.inflate(3);
        final scale = math.min(4.0, 2400 / math.max(box.width, box.height));
        final rec = ui.PictureRecorder();
        final canvas = Canvas(rec)
          ..scale(scale)
          ..translate(-box.left, -box.top);
        for (final i in idx) {
          final s = strokes[i];
          paintStroke(canvas, s.pts, s.color, s.w, s.marker);
        }
        final image = await rec.endRecording().toImage(
          math.max(1, (box.width * scale).ceil()),
          math.max(1, (box.height * scale).ceil()),
        );
        final data = await image.toByteData(format: ui.ImageByteFormat.png);
        image.dispose();
        if (data == null) continue;
        out.add(InkImage(page: page, rect: box, png: data.buffer.asUint8List()));
      }
    }
    if (out.isNotEmpty) {
      doc.ink.clear();
      _undo.clear();
      _changed?.call();
      notifyListeners();
    }
    return out;
  }

  // -------------------------------------------------------------- Zeichnen

  /// Malt die Striche der Seite [page] (Koordinaten in Punkt).
  void paintPage(ui.Canvas canvas, int page) {
    final list = _doc?.ink[page];
    if (list != null) {
      for (final s in list) {
        paintStroke(canvas, s.pts, s.color, s.w, s.marker);
      }
    }
    final l = _live;
    if (l != null && _livePage == page) {
      paintStroke(canvas, l, color, width, tool == DocInkTool.marker);
    }
  }

  static void paintStroke(ui.Canvas canvas, List<double> v, int color, double w, bool marker) {
    if (v.length < 2) return;
    final paint = Paint()
      ..color = Color(color).withValues(alpha: marker ? 0.38 : 1)
      ..style = PaintingStyle.stroke
      ..strokeWidth = w
      ..strokeCap = marker ? StrokeCap.butt : StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..isAntiAlias = true;
    if (v.length < 4) {
      canvas.drawCircle(Offset(v[0], v[1]), w / 2, paint..style = PaintingStyle.fill);
      return;
    }
    final path = Path()..moveTo(v[0], v[1]);
    // weiche Linie: Quadratkurven durch die Mittelpunkte
    for (var i = 2; i + 3 < v.length; i += 2) {
      final mx = (v[i] + v[i + 2]) / 2, my = (v[i + 1] + v[i + 3]) / 2;
      path.quadraticBezierTo(v[i], v[i + 1], mx, my);
    }
    path.lineTo(v[v.length - 2], v[v.length - 1]);
    canvas.drawPath(path, paint);
  }
}

/// Werkzeugleiste der Zeichenebene (ersetzt die Textleiste, solange aktiv).
class DocInkBar extends StatelessWidget {
  const DocInkBar({super.key, required this.ink, required this.onDone});
  final DocInk ink;

  /// „Fertig“: Zeichnung als Bilder übernehmen und die Zeichenleiste schließen.
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    Widget tool(IconData icon, String tip, DocInkTool t) => IconButton(
      tooltip: tip,
      visualDensity: VisualDensity.compact,
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
      isSelected: ink.tool == t,
      icon: Icon(icon),
      onPressed: () => ink.update(() {
        ink.tool = t;
        if (t == DocInkTool.marker && ink.color == DocInk.colors.first) ink.color = DocInk.colors.last;
        if (t == DocInkTool.pen && ink.color == DocInk.colors.last) ink.color = DocInk.colors.first;
      }),
    );
    return ListenableBuilder(
      listenable: ink,
      builder: (context, _) => Material(
        color: cs.surfaceContainer,
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              const SizedBox(width: 2),
              tool(Icons.edit, 'Stift', DocInkTool.pen),
              tool(Icons.border_color, 'Markierer', DocInkTool.marker),
              tool(Icons.auto_fix_normal, 'Radierer (ganzer Strich)', DocInkTool.eraser),
              const VerticalDivider(width: 8),
              for (final c in DocInk.colors)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 3),
                  child: GestureDetector(
                    onTap: () => ink.update(() {
                      ink.color = c;
                      if (ink.tool == DocInkTool.eraser) ink.tool = DocInkTool.pen;
                    }),
                    child: Container(
                      width: 26,
                      height: 26,
                      decoration: BoxDecoration(
                        color: Color(c),
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: ink.color == c ? cs.primary : cs.outlineVariant,
                          width: ink.color == c ? 3 : 1,
                        ),
                      ),
                    ),
                  ),
                ),
              const VerticalDivider(width: 8),
              SizedBox(
                width: 96,
                child: Slider(
                  min: ink.tool == DocInkTool.marker ? 6 : 0.8,
                  max: ink.tool == DocInkTool.marker ? 24 : 6,
                  value: ink.width.clamp(
                    ink.tool == DocInkTool.marker ? 6.0 : 0.8,
                    ink.tool == DocInkTool.marker ? 24.0 : 6.0,
                  ),
                  onChanged: ink.tool == DocInkTool.eraser
                      ? null
                      : (v) => ink.update(() {
                          if (ink.tool == DocInkTool.marker) {
                            ink.markerWidth = v;
                          } else {
                            ink.penWidth = v;
                          }
                        }),
                ),
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
                tooltip: ink.finger ? 'Finger zeichnet (antippen: nur Stift)' : 'Nur Stift zeichnet (antippen: Finger zeichnet auch)',
                isSelected: ink.finger,
                icon: const Icon(Icons.touch_app),
                onPressed: () => ink.update(() => ink.finger = !ink.finger),
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
                tooltip: 'Rückgängig',
                icon: const Icon(Icons.undo),
                onPressed: ink.canUndo ? ink.undo : null,
              ),
              TextButton(
                style: TextButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 8), minimumSize: const Size(0, 40)),
                onPressed: onDone,
                child: const Text('Fertig'),
              ),
              const SizedBox(width: 12),
            ],
          ),
        ),
      ),
    );
  }
}
