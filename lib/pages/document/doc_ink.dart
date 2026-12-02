import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/documents.dart';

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

  bool active = false;
  DocInkTool tool = DocInkTool.pen;
  int color = 0xFF111827;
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

  static const colors = <int>[0xFF111827, 0xFF1D4ED8, 0xFFDC2626, 0xFF15803D, 0xFFFACC15];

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
  const DocInkBar({super.key, required this.ink});
  final DocInk ink;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    Widget tool(IconData icon, String tip, DocInkTool t) => IconButton(
      tooltip: tip,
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
              const SizedBox(width: 8),
              tool(Icons.edit, 'Stift', DocInkTool.pen),
              tool(Icons.border_color, 'Markierer', DocInkTool.marker),
              tool(Icons.auto_fix_normal, 'Radierer (ganzer Strich)', DocInkTool.eraser),
              const VerticalDivider(width: 16),
              for (final c in DocInk.colors)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: GestureDetector(
                    onTap: () => ink.update(() {
                      ink.color = c;
                      if (ink.tool == DocInkTool.eraser) ink.tool = DocInkTool.pen;
                    }),
                    child: Container(
                      width: 28,
                      height: 28,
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
              const VerticalDivider(width: 16),
              SizedBox(
                width: 150,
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
                tooltip: ink.finger ? 'Finger zeichnet (antippen: nur Stift)' : 'Nur Stift zeichnet (antippen: Finger zeichnet auch)',
                isSelected: ink.finger,
                icon: const Icon(Icons.touch_app),
                onPressed: () => ink.update(() => ink.finger = !ink.finger),
              ),
              IconButton(
                tooltip: 'Rückgängig',
                icon: const Icon(Icons.undo),
                onPressed: ink.canUndo ? ink.undo : null,
              ),
              TextButton(onPressed: () => ink.setActive(false), child: const Text('Fertig')),
              const SizedBox(width: 8),
            ],
          ),
        ),
      ),
    );
  }
}
