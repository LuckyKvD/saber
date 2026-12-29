import 'dart:async';
import 'dart:math';

import 'package:flex_color_picker/flex_color_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/canvas/_stroke.dart';
import 'package:saber/components/theming/feder_context_menu.dart';
import 'package:saber/data/editor/editor_history.dart';
import 'package:saber/data/editor/mind_map.dart';
import 'package:saber/data/editor/page.dart';
import 'package:saber/data/tools/select.dart';

/// Mitgewandertes Textfeld: Lage vorher und nachher.
typedef MindBox = (FreeTextBox box, Rect before, Rect after);

/// Zustand beim Bearbeiten der Mindmap; der Editor trägt Rückgängig und Speichern ein.
class MindController extends ChangeNotifier {
  MindController({required this.record});

  /// Nach jeder abgeschlossenen Änderung.
  final void Function(EditorPage page, Map<String, dynamic>? before, List<Stroke> removed, List<Stroke> added, List<MindBox> boxes) record;

  var _editing = false;
  bool get editing => _editing;
  set editing(bool v) {
    _editing = v;
    if (!v) {
      clear();
      page = null;
    }
    notifyListeners();
  }

  EditorPage? page;

  /// Alle Seiten der Notiz, für den Wechsel auf eine andere.
  List<EditorPage> Function()? pages;

  /// Ein Seitenwechsel wurde ausgeführt (beide Seiten in einem Schritt).
  void Function(HistoricMind change)? onTransfer;

  /// Das zuletzt gewählte Kästchen; [marked] enthält es und alle weiteren.
  int? selected;
  final marked = <int>{};
  var connecting = false;

  /// Mit dem Finger oder Stift mehrere Kästchen umfahren.
  var lasso = false;

  MindNode? get node => selected == null ? null : page?.mind?.node(selected!);

  void clear() {
    selected = null;
    marked.clear();
    connecting = false;
    lasso = false;
  }

  void toggleConnect() {
    connecting = !connecting;
    notifyListeners();
  }

  void toggleLasso() {
    lasso = !lasso;
    connecting = false;
    notifyListeners();
  }

  void select(EditorPage p, int? id) {
    final same = identical(p, page);
    final from = selected;
    if (connecting && same && id != null && from != null && id != from && p.mind != null) {
      connecting = false;
      change(p, (m) => m.toggleEdge(from, id));
    }
    if (!same || id != from) connecting = false;
    if (!same || !marked.contains(id)) {
      marked
        ..clear()
        ..addAll([?id]);
    }
    page = p;
    selected = id;
    notifyListeners();
  }

  /// Mehrere Kästchen auf einmal wählen (Lasso).
  void mark(EditorPage p, Set<int> ids) {
    page = p;
    marked
      ..clear()
      ..addAll(ids);
    selected = ids.firstOrNull;
    connecting = false;
    notifyListeners();
  }

  /// Kästchen, deren Fläche mindestens zur Hälfte im Umriss liegt.
  static Set<int> inside(EditorPage p, Path outline) => {
    for (final n in p.mind?.nodes ?? const <MindNode>[])
      if (Select.rectPercentInside(outline, n.rect) >= 0.5) n.id,
  };

  Map<String, dynamic>? _before;
  Map<int, Rect> _rects = const {};
  List<Stroke> _ink = const [], _now = const [];
  List<Rect> _inkFrom = const [];
  List<(FreeTextBox, Rect)> _boxes = const [];

  /// Merkt sich Lage, Tinte und Textfelder der Kästchen [ids].
  void start(EditorPage p, Iterable<int> ids) {
    final m = p.mind!;
    _before = m.toJson();
    _rects = {for (final id in ids) id: m.node(id)!.rect};
    _ink = [];
    _inkFrom = [];
    // Jeder Strich gehört zu dem Kästchen, in dem sein größter Teil liegt.
    for (final s in p.strokes) {
      Rect? best;
      var share = 0.5;
      for (final n in m.nodes) {
        final v = MindMap.share(s, n.rect);
        if (v >= share) {
          best = n.rect;
          share = v;
        }
      }
      if (best != null && _rects.values.contains(best)) {
        _ink.add(s);
        _inkFrom.add(best);
      }
    }
    _now = _ink;
    _boxes = [for (final b in p.textBoxes) if (_rects.values.any((r) => r.contains(b.rect.center))) (b, b.rect)];
    page = p;
  }

  /// [change] bildet die alte Lage eines Kästchens auf die neue ab.
  void drag(Rect Function(Rect old) change) {
    final p = page, m = p?.mind;
    if (p == null || m == null || _before == null) return;
    for (final e in _rects.entries) {
      m.node(e.key)?.rect = change(e.value);
    }
    _follow(p, change);
    notifyListeners();
  }

  /// Zieht Tinte und Textfelder mit.
  void _follow(EditorPage p, Rect Function(Rect old) change) {
    final next = <Stroke>[];
    for (var i = 0; i < _ink.length; i++) {
      final from = _inkFrom[i], to = change(from);
      final copy = to == from ? _ink[i] : MindMap.moved(_ink[i], from, to);
      final at = p.strokes.indexOf(_now[i]);
      if (at >= 0) p.strokes[at] = copy;
      next.add(copy);
    }
    _now = next;
    for (final (box, rect) in _boxes) {
      final from = _rects.values.firstWhere((r) => r.contains(rect.center));
      box.rect = rect.shift(change(from).center - from.center);
    }
    p.redrawStrokes();
  }

  /// Mitte der gerade gezogenen Kästchen.
  Offset? get dragCenter {
    final m = page?.mind;
    if (m == null || _before == null || _rects.isEmpty) return null;
    final rects = [for (final id in _rects.keys) ?m.node(id)?.rect];
    return rects.skip(1).fold(rects.first, (a, r) => a.expandToInclude(r)).center;
  }

  /// Liegt [point] (auf der Seite [from]) auf einer anderen Seite? Dann diese und der Punkt darauf.
  (EditorPage, Offset)? _pageAt(EditorPage from, Offset point) {
    final box = from.renderBox;
    if (box == null || !box.attached || (Offset.zero & from.size).contains(point)) return null;
    final global = box.localToGlobal(point);
    for (final other in pages?.call() ?? const <EditorPage>[]) {
      final to = other.renderBox;
      if (identical(other, from) || to == null || !to.attached) continue;
      final local = to.globalToLocal(global);
      if ((Offset.zero & other.size).contains(local)) return (other, local);
    }
    return null;
  }

  /// Ende eines Verschiebens: Wurde auf eine andere Seite gezogen, zieht die ganze Mindmap um.
  void endMove() {
    final p = page, center = dragCenter;
    if (p == null || center == null) return end();
    final target = _pageAt(p, center);
    if (target == null) return end();
    final ids = _rects.keys.toSet();
    final start = _rects.values.skip(1).fold(_rects.values.first, (a, r) => a.expandToInclude(r)).center;
    drag((r) => r);
    _before = null;
    transfer(p, target.$1, ids, target.$2 - start);
  }

  /// Verschiebt die gewählte Mindmap eine Seite zurück (-1) oder weiter (1).
  void toNeighbour(int step) {
    final p = page, all = pages?.call();
    if (p == null || all == null || marked.isEmpty) return;
    final at = all.indexOf(p) + step;
    if (at < 0 || at >= all.length) return;
    transfer(p, all[at], {...marked}, Offset.zero);
  }

  /// Zieht alles, was mit [ids] verbunden ist, samt Handschrift und Textfeldern von [from] nach [to].
  void transfer(EditorPage from, EditorPage to, Set<int> ids, Offset shift) {
    final m = from.mind, index = pages?.call().indexOf(to) ?? -1;
    if (m == null || index < 0 || identical(from, to)) return;
    final all = m.connected(ids);
    start(from, all);
    _before = null;
    final ink = _ink, inkFrom = _inkFrom, boxes = _boxes;
    final part = m.part(all);
    final sourceBefore = m.toJson(), targetBefore = to.mind?.toJson();
    all.forEach(m.remove);
    final target = to.mind ??= MindMap(kind: part.kind);
    if (target.isEmpty) target.kind = part.kind;
    final numbers = target.insert(part, shift, to.size);
    final first = part.nodes.first;
    final offset = target.node(numbers[first.id]!)!.rect.topLeft - first.rect.topLeft;

    final added = <Stroke>[];
    for (var i = 0; i < ink.length; i++) {
      from.strokes.remove(ink[i]);
      final copy = MindMap.moved(ink[i], inkFrom[i], inkFrom[i].shift(offset))..pageIndex = index;
      to.insertStroke(copy);
      added.add(copy);
    }
    final put = <(FreeTextBox, Rect)>[];
    for (final (box, rect) in boxes) {
      from.textBoxes.remove(box);
      box.rect = rect.shift(offset);
      to.textBoxes.add(box);
      put.add((box, box.rect));
    }
    onTransfer?.call(
      HistoricMind(
        page: from,
        before: sourceBefore,
        after: m.toJson(),
        removed: ink,
        added: const [],
        taken: boxes,
        other: HistoricMind(page: to, before: targetBefore, after: target.toJson(), removed: const [], added: added, put: put),
      ),
    );
    from.redrawStrokes();
    to.redrawStrokes();
    mark(to, numbers.values.toSet());
  }

  void end() {
    final p = page, before = _before;
    _before = null;
    if (p == null || before == null) return;
    final removed = <Stroke>[], added = <Stroke>[];
    for (var i = 0; i < _ink.length; i++) {
      if (identical(_ink[i], _now[i])) continue;
      removed.add(_ink[i]);
      added.add(_now[i]);
    }
    record(p, before, removed, added, [for (final (box, rect) in _boxes) if (box.rect != rect) (box, rect, box.rect)]);
    notifyListeners();
  }

  /// Eine Änderung in einem Schritt; verschobene Kästchen nehmen ihren Inhalt mit.
  void change(EditorPage p, void Function(MindMap m) edit) {
    final existed = p.mind != null;
    final m = p.mind ??= MindMap();
    start(p, [for (final n in m.nodes) n.id]);
    if (!existed) _before = null;
    edit(m);
    final moves = {for (final e in _rects.entries) e.value: m.node(e.key)?.rect ?? e.value};
    _follow(p, (old) => moves[old] ?? old);
    if (existed) {
      end();
    } else {
      record(p, null, const [], const [], const []);
      notifyListeners();
    }
  }

  static ({MindMap part, List<Stroke> ink})? clipboard;

  /// Kopiert die gewählten Kästchen (mit [branch] samt Unterästen) und ihre Handschrift.
  void copy({bool branch = false}) {
    final p = page, m = p?.mind;
    if (p == null || m == null || marked.isEmpty) return;
    final ids = {for (final id in marked) ...branch ? m.branch(id) : {id}};
    final part = m.part(ids);
    final rects = [for (final n in part.nodes) n.rect];
    clipboard = (part: part, ink: [for (final s in MindMap.inkIn(p.strokes, rects)) s.copy()]);
    notifyListeners();
  }

  /// Fügt das Kopierte auf [p] (Seite [index]) ein, leicht versetzt.
  void paste(EditorPage p, int index) {
    final held = clipboard;
    if (held == null || held.part.isEmpty) return;
    final existed = p.mind != null;
    final before = p.mind?.toJson();
    final m = p.mind ??= MindMap(kind: held.part.kind);
    final ids = m.insert(held.part, const Offset(40, 40), p.size);
    final added = <Stroke>[];
    for (final s in held.ink) {
      final old = held.part.nodes.reduce((a, b) => MindMap.share(s, a.rect) >= MindMap.share(s, b.rect) ? a : b);
      final copy = MindMap.moved(s, old.rect, m.node(ids[old.id]!)!.rect)..pageIndex = index;
      p.insertStroke(copy);
      added.add(copy);
    }
    record(p, existed ? before : null, const [], added, const []);
    p.redrawStrokes();
    mark(p, ids.values.toSet());
  }

  void delete() {
    final p = page;
    if (p == null || marked.isEmpty) return;
    final ids = {...marked};
    clear();
    change(p, (m) => ids.forEach(m.remove));
  }
}

/// Zeichnet die Mindmap einer Seite und, im Bearbeiten-Modus, ihre Griffe.
class MindLayer extends StatelessWidget {
  const MindLayer({super.key, required this.page, required this.controller});
  final EditorPage page;
  final MindController? controller;

  static const _handle = 44.0;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    return ListenableBuilder(
      listenable: c ?? const AlwaysStoppedAnimation(0),
      builder: (context, _) {
        final m = page.mind;
        final editing = c != null && c.editing;
        final here = editing && identical(c.page, page);
        final selected = here && !c.connecting ? c.node : null;
        final marked = here ? {...c.marked} : <int>{};
        if (m == null || m.isEmpty) return const SizedBox.expand();
        return Stack(
          children: [
            Positioned.fill(child: IgnorePointer(child: CustomPaint(painter: MindPainter(m.toJson(), marked)))),
            if (editing && c.lasso) Positioned.fill(child: _MindLasso(page: page, controller: c)),
            if (editing) ...[
              for (final n in m.nodes)
                Positioned.fromRect(
                  rect: n.rect,
                  child: GestureDetector(
                    key: Key('mind-node-${n.id}'),
                    behavior: HitTestBehavior.opaque,
                    onTap: () => c.select(page, n.id),
                    onDoubleTap: () => unawaited(editMindText(context, c, page, n.id)),
                    onPanStart: (_) {
                      c.select(page, n.id);
                      c.start(page, c.marked);
                      _travel = Offset.zero;
                    },
                    onPanUpdate: (d) {
                      _travel += d.delta;
                      c.drag((r) => r.shift(_travel));
                      _showGhost(context, c);
                    },
                    onPanEnd: (_) {
                      _hideGhost();
                      c.endMove();
                    },
                    onPanCancel: _hideGhost,
                  ),
                ),
              if (selected != null && c.marked.length == 1) ...[
                for (final (name, dir) in const [('right', Offset(1, 0)), ('left', Offset(-1, 0)), ('down', Offset(0, 1)), ('up', Offset(0, -1))])
                  _knob(
                    'mind-add-$name',
                    selected.rect.center + Offset(dir.dx * (selected.rect.width / 2 + 26), dir.dy * (selected.rect.height / 2 + 26)),
                    Icons.add,
                    onTap: () {
                      late MindNode next;
                      final id = selected.id;
                      c.change(page, (m) => next = m.addNext(m.node(id)!, dir, page.size));
                      c.select(page, next.id);
                    },
                  ),
                _knob(
                  'mind-resize',
                  selected.rect.bottomRight + const Offset(12, 12),
                  Icons.open_in_full,
                  onStart: () {
                    c.start(page, [selected.id]);
                    _travel = Offset.zero;
                  },
                  onUpdate: (delta) {
                    _travel += delta;
                    c.drag((r) {
                      final w = max(MindMap.minSize, r.width + _travel.dx);
                      var h = max(MindMap.minSize, r.height + _travel.dy);
                      if (selected.shape == MindShape.square || selected.shape == MindShape.circle && r.width == r.height) h = w;
                      return Rect.fromLTWH(r.left, r.top, w, h);
                    });
                  },
                  onEnd: c.end,
                ),
              ],
              // Das ganze Gebilde verschieben, auch auf eine andere Seite.
              _knob(
                'mind-move-all',
                m.bounds.topLeft - const Offset(36, 36),
                Icons.open_with,
                onStart: () {
                  c.mark(page, {for (final n in m.nodes) n.id});
                  c.start(page, c.marked);
                  _travel = Offset.zero;
                },
                onUpdate: (delta) {
                  _travel += delta;
                  c.drag((r) => r.shift(_travel));
                  _showGhost(context, c);
                },
                onEnd: () {
                  _hideGhost();
                  c.endMove();
                },
              ),
              // Das ganze Gebilde größer oder kleiner ziehen.
              _knob(
                'mind-resize-all',
                m.bounds.bottomRight + const Offset(36, 36),
                Icons.zoom_out_map,
                onStart: () {
                  c.start(page, [for (final n in m.nodes) n.id]);
                  _travel = Offset.zero;
                  _all = m.bounds;
                },
                onUpdate: (delta) {
                  _travel += delta;
                  final b = _all;
                  final k = ((b.width + _travel.dx + b.height + _travel.dy) / (b.width + b.height)).clamp(0.3, 4.0);
                  c.drag((r) => Rect.fromLTWH(b.left + (r.left - b.left) * k, b.top + (r.top - b.top) * k, r.width * k, r.height * k));
                },
                onEnd: c.end,
              ),
            ],
          ],
        );
      },
    );
  }

  static OverlayEntry? _ghost;

  static void _hideGhost() {
    _ghost?.remove();
    _ghost?.dispose();
    _ghost = null;
  }

  /// Außerhalb der Seite läge das Gezogene hinter dem Nachbarblatt: dann ein Abbild obenauf zeigen.
  void _showGhost(BuildContext context, MindController c) {
    _hideGhost();
    final center = c.dragCenter, m = page.mind;
    final box = context.findRenderObject();
    if (center == null || m == null || box is! RenderBox || (Offset.zero & page.size).contains(center)) return;
    final overlay = Overlay.maybeOf(context);
    final over = overlay?.context.findRenderObject();
    if (overlay == null || over is! RenderBox) return;
    final part = m.part(c.marked);
    if (part.isEmpty) return;
    final bounds = part.bounds;
    for (final n in part.nodes) {
      n.rect = n.rect.shift(-bounds.topLeft);
    }
    final at = over.globalToLocal(box.localToGlobal(bounds.topLeft));
    final scale = (box.localToGlobal(const Offset(1, 0)) - box.localToGlobal(Offset.zero)).distance;
    _ghost = OverlayEntry(
      builder: (_) => Positioned(
        left: at.dx,
        top: at.dy,
        width: bounds.width * scale,
        height: bounds.height * scale,
        child: IgnorePointer(
          child: FittedBox(
            fit: BoxFit.fill,
            child: SizedBox(width: bounds.width, height: bounds.height, child: CustomPaint(painter: MindPainter(part.toJson(), const {}))),
          ),
        ),
      ),
    );
    overlay.insert(_ghost!);
  }

  static Offset _travel = Offset.zero;
  static Rect _all = Rect.zero;

  Widget _knob(String key, Offset center, IconData icon, {VoidCallback? onTap, VoidCallback? onStart, void Function(Offset)? onUpdate, VoidCallback? onEnd}) => Positioned(
    left: (center.dx - _handle / 2).clamp(0.0, max(0.0, page.size.width - _handle)),
    top: (center.dy - _handle / 2).clamp(0.0, max(0.0, page.size.height - _handle)),
    width: _handle,
    height: _handle,
    child: GestureDetector(
      key: Key(key),
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      onPanStart: onStart == null ? null : (_) => onStart(),
      onPanUpdate: onUpdate == null ? null : (d) => onUpdate(d.delta),
      onPanEnd: onEnd == null ? null : (_) => onEnd(),
      child: DecoratedBox(
        decoration: const BoxDecoration(color: Color(0xFF1E88E5), shape: BoxShape.circle),
        child: Icon(icon, color: Colors.white, size: 26),
      ),
    ),
  );
}

class _MindLasso extends StatefulWidget {
  const _MindLasso({required this.page, required this.controller});
  final EditorPage page;
  final MindController controller;

  @override
  State<_MindLasso> createState() => _MindLassoState();
}

class _MindLassoState extends State<_MindLasso> {
  final _points = <Offset>[];

  @override
  Widget build(BuildContext context) => GestureDetector(
    key: const Key('mind-lasso-area'),
    behavior: HitTestBehavior.opaque,
    dragStartBehavior: DragStartBehavior.down,
    onPanStart: (d) => setState(() {
      _points
        ..clear()
        ..add(d.localPosition);
    }),
    onPanUpdate: (d) => setState(() => _points.add(d.localPosition)),
    onPanEnd: (_) {
      final outline = Path()..addPolygon(_points, true);
      setState(_points.clear);
      widget.controller.mark(widget.page, MindController.inside(widget.page, outline));
    },
    child: CustomPaint(painter: _LassoPainter(List.of(_points))),
  );
}

class _LassoPainter extends CustomPainter {
  _LassoPainter(this.points);
  final List<Offset> points;

  @override
  void paint(Canvas canvas, Size size) {
    if (points.length < 2) return;
    canvas.drawPath(
      Path()..addPolygon(points, false),
      Paint()
        ..color = const Color(0xFF1E88E5)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4,
    );
  }

  @override
  bool shouldRepaint(_LassoPainter old) => old.points.length != points.length;
}

class MindPainter extends CustomPainter {
  MindPainter(this.json, this.marked) : map = MindMap.fromJson(json)!;
  final Map<String, dynamic> json;
  final MindMap map;
  final Set<int> marked;

  @override
  void paint(Canvas canvas, Size size) {
    for (final e in map.edges) {
      final a = map.node(e.from), b = map.node(e.to);
      if (a != null && b != null) _edge(canvas, a, b, e);
    }
    for (final n in map.nodes) {
      final path = shapePath(n);
      if (n.fill != 0) canvas.drawPath(path, Paint()..color = Color(n.fill));
      canvas.drawPath(
        path,
        Paint()
          ..color = Color(n.border)
          ..style = PaintingStyle.stroke
          ..strokeWidth = marked.contains(n.id) ? 7 : 3,
      );
      if (n.text.isEmpty) continue;
      final r = n.shape == MindShape.triangle ? Rect.fromLTRB(n.rect.left + n.rect.width * 0.2, n.rect.center.dy, n.rect.right - n.rect.width * 0.2, n.rect.bottom) : n.rect.deflate(n.rect.shortestSide * 0.08);
      final dark = (n.fill >>> 24) > 0x80 && Color(n.fill).computeLuminance() < 0.4;
      final text = TextPainter(
        text: TextSpan(text: n.text, style: TextStyle(color: dark ? Colors.white : Colors.black, fontSize: (map.depth(n.id) == 0 ? 0.26 : 0.3) * min(n.rect.height, 110))),
        textAlign: TextAlign.center,
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: max(1, r.width));
      canvas.save();
      canvas.clipPath(path);
      text.paint(canvas, Offset(r.left + (r.width - text.width) / 2, r.center.dy - text.height / 2));
      canvas.restore();
    }
  }

  static Path shapePath(MindNode n) => switch (n.shape) {
    MindShape.circle => Path()..addOval(n.rect),
    MindShape.triangle => Path()..addPolygon([n.rect.topCenter, n.rect.bottomRight, n.rect.bottomLeft], true),
    _ => Path()..addRRect(RRect.fromRectAndRadius(n.rect, const Radius.circular(10))),
  };

  /// Verbindung nach ihrem Stil; „dick nach dünn“ wird weiter außen insgesamt schmaler.
  void _edge(Canvas canvas, MindNode a, MindNode b, MindEdge e) {
    final level = map.depth(a.id);
    final thick = max(4.0, 18.0 - 6 * level);
    final (w0, w1) = switch (e.width) {
      MindWidth.taper => (thick, max(2.0, thick * 0.3)),
      MindWidth.thick => (9.0, 9.0),
      MindWidth.thin => (3.0, 3.0),
    };
    var p0 = a.rect.center;
    final p3 = b.rect.center;
    final d = p3 - p0;
    final across = d.dx.abs() >= d.dy.abs();
    var line = e.line;
    if (line == MindLine.auto) {
      line = map.kind == MindKind.mindmap ? MindLine.curve : MindLine.straight;
      if (map.kind == MindKind.fish && map.parent(a.id) == null) {
        // Gräte: schräg auf die Mittellinie, die am Kopf endet.
        final foot = Offset(min(a.rect.left, b.rect.center.dx + d.dy.abs() * 0.5), a.rect.center.dy);
        canvas.drawLine(p0, foot, Paint()..color = Color(a.border)..strokeWidth = 8);
        p0 = foot;
      }
    }
    final List<Offset> corners;
    switch (line) {
      case MindLine.curve:
        final half = across ? Offset(d.dx * 0.5, 0) : Offset(0, d.dy * 0.5);
        corners = [for (var i = 0; i <= 40; i++) _bezier(p0, p0 + half, p3 - half, p3, i / 40)];
      case MindLine.arc:
        final side = Offset(-d.dy, d.dx) * -0.3;
        corners = [for (var i = 0; i <= 40; i++) _bezier(p0, p0 + d / 3 + side, p0 + d * 2 / 3 + side, p3, i / 40)];
      case MindLine.elbow:
        final mid = p0 + d / 2;
        corners = across ? [p0, Offset(mid.dx, p0.dy), Offset(mid.dx, p3.dy), p3] : [p0, Offset(p0.dx, mid.dy), Offset(p3.dx, mid.dy), p3];
      case _:
        corners = [p0, p3];
    }
    // In gleiche Schritte teilen und an den Rändern der Kästchen beenden, damit Pfeile sichtbar bleiben.
    final points = <Offset>[];
    for (var i = 1; i < corners.length; i++) {
      final from = corners[i - 1], to = corners[i];
      final n = max(1, ((to - from).distance / 4).ceil());
      for (var k = 0; k < n; k++) {
        points.add(Offset.lerp(from, to, k / n)!);
      }
    }
    points.add(corners.last);
    var first = 0, last = points.length - 1;
    while (first < last && a.rect.inflate(2).contains(points[first])) {
      first++;
    }
    while (last > first && b.rect.inflate(2).contains(points[last])) {
      last--;
    }
    if (last - first < 1) return;
    final shown = points.sublist(first, last + 1);
    final color = Color(b.border);
    final paint = Paint()
      ..color = color
      ..strokeCap = StrokeCap.round;
    var run = 0.0;
    var nextDot = 0.0;
    for (var i = 1; i < shown.length; i++) {
      final width = w0 + (w1 - w0) * i / (shown.length - 1);
      run += (shown[i] - shown[i - 1]).distance;
      switch (e.dash) {
        case MindDash.solid:
          canvas.drawLine(shown[i - 1], shown[i], paint..strokeWidth = width);
        case MindDash.dashed:
          if (run % (width + 24) < 18) canvas.drawLine(shown[i - 1], shown[i], paint..strokeWidth = width);
        case MindDash.dotted:
          if (run >= nextDot) {
            canvas.drawCircle(shown[i], max(2.0, width / 2), paint);
            nextDot = run + width + 9;
          }
      }
    }
    void head(Offset tip, Offset before) {
      final angle = (tip - before).direction;
      canvas.drawPath(
        Path()..addPolygon([tip, tip - Offset.fromDirection(angle - 0.45, 24), tip - Offset.fromDirection(angle + 0.45, 24)], true),
        Paint()..color = color,
      );
    }

    final back = min(4, shown.length - 1);
    if (e.arrow) head(shown.last, shown[shown.length - 1 - back]);
    if (e.back) head(shown.first, shown[back]);
  }

  static Offset _bezier(Offset a, Offset b, Offset c, Offset d, double t) {
    final u = 1 - t;
    return a * (u * u * u) + b * (3 * u * u * t) + c * (3 * u * t * t) + d * (t * t * t);
  }

  @override
  bool shouldRepaint(MindPainter old) => !setEquals(old.marked, marked) || old.json.toString() != json.toString();
}

/// Text eines Kästchens tippen.
Future<void> editMindText(BuildContext context, MindController c, EditorPage page, int id) async {
  final node = page.mind?.node(id);
  if (node == null) return;
  final field = TextEditingController(text: node.text);
  final text = await showDialog<String>(
    context: context,
    useRootNavigator: false,
    builder: (d) => AlertDialog(
      title: const Text('Text im Kästchen'),
      content: TextField(key: const Key('mind-text'), contextMenuBuilder: federContextMenu, controller: field, autofocus: true, minLines: 1, maxLines: 4),
      actions: [
        TextButton(onPressed: () => Navigator.pop(d), child: const Text('Abbrechen')),
        FilledButton(key: const Key('mind-text-ok'), onPressed: () => Navigator.pop(d, field.text.trim()), child: const Text('Übernehmen')),
      ],
    ),
  );
  if (text == null || text == node.text) return;
  c.change(page, (m) => m.node(id)?.text = text);
}

/// Die Leiste über dem Blatt, solange die Mindmap bearbeitet wird.
class MindBar extends StatelessWidget {
  const MindBar({super.key, required this.controller, required this.currentPage, this.pageIndex});
  final MindController controller;

  /// Nummer einer Seite (für das Einfügen von Handschrift).
  final int Function(EditorPage page)? pageIndex;

  /// Die gerade sichtbare Seite (für Vorlagen).
  final EditorPage Function() currentPage;

  Future<void> _color(BuildContext context, {required bool fill}) async {
    final node = controller.node, page = controller.page;
    if (node == null || page == null) return;
    var color = Color(fill ? (node.fill == 0 ? 0xFFFFFFFF : node.fill) : node.border);
    final chosen = await showDialog<int>(
      context: context,
      useRootNavigator: false,
      builder: (d) => AlertDialog(
        title: Text(fill ? 'Füllfarbe' : 'Farbe von Rand und Verbindung'),
        content: SingleChildScrollView(
          child: ColorPicker(color: color, pickersEnabled: const {ColorPickerType.wheel: true}, onColorChanged: (v) => color = v),
        ),
        actions: [
          if (fill) TextButton(onPressed: () => Navigator.pop(d, 0), child: const Text('Ohne')),
          TextButton(onPressed: () => Navigator.pop(d), child: const Text('Abbrechen')),
          FilledButton(onPressed: () => Navigator.pop(d, color.toARGB32()), child: const Text('Übernehmen')),
        ],
      ),
    );
    if (chosen == null) return;
    final ids = {...controller.marked};
    controller.change(page, (m) {
      for (final id in ids) {
        fill ? m.node(id)?.fill = chosen : m.node(id)?.border = chosen;
      }
    });
  }

  /// Linienart der gewählten Kästchen, ohne Auswahl aller Verbindungen.
  Widget _lines(EditorPage page) {
    void apply(void Function(MindEdge e) set) {
      final ids = {...controller.marked};
      controller.change(page, (m) => m.edgesOf(ids).forEach(set));
    }

    PopupMenuItem<VoidCallback> item(String label, void Function(MindEdge e) set) => PopupMenuItem(value: () => apply(set), height: 40, child: Text(label));
    PopupMenuItem<VoidCallback> title(String label) => PopupMenuItem(enabled: false, height: 32, child: Text(label));
    return PopupMenuButton<VoidCallback>(
      key: const Key('mind-line'),
      tooltip: 'Verbindungslinien',
      onSelected: (run) => run(),
      itemBuilder: (_) => [
        title('Verlauf'),
        for (final v in MindLine.values) item(v.label, (e) => e.line = v),
        title('Stärke'),
        for (final v in MindWidth.values) item(v.label, (e) => e.width = v),
        title('Strich'),
        for (final v in MindDash.values) item(v.label, (e) => e.dash = v),
        title('Pfeile'),
        item('Ohne', (e) => e.arrow = e.back = false),
        item('Am Ziel', (e) {
          e.arrow = true;
          e.back = false;
        }),
        item('Am Anfang', (e) {
          e.arrow = false;
          e.back = true;
        }),
        item('Beidseitig', (e) => e.arrow = e.back = true),
      ],
      child: const Padding(padding: EdgeInsets.all(10), child: Text('Linien ▾')),
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: controller,
    builder: (context, _) {
      final node = controller.node, page = controller.page;
      Widget button(String key, IconData icon, String label, VoidCallback onPressed) => TextButton.icon(key: Key(key), onPressed: onPressed, icon: Icon(icon, size: 18), label: Text(label));
      return Material(
        color: Theme.of(context).colorScheme.secondaryContainer,
        child: Align(
          alignment: Alignment.centerLeft,
          child: Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              button('mind-done', Icons.check, 'Fertig', () => controller.editing = false),
              PopupMenuButton<MindTemplate>(
                key: const Key('mind-new'),
                tooltip: 'Vorlage',
                onSelected: (template) {
                  final p = currentPage();
                  controller.change(p, (m) {
                    final t = MindMap.template(template, p.size);
                    if (m.isEmpty) m.kind = t.kind;
                    m.insert(t, Offset.zero, p.size);
                  });
                },
                itemBuilder: (_) => [for (final t in MindTemplate.values) PopupMenuItem(value: t, height: 40, child: Text(t.label))],
                child: const Padding(padding: EdgeInsets.all(10), child: Text('＋ Vorlage ▾')),
              ),
              button('mind-lasso', Icons.gesture, controller.lasso ? 'Lasso an' : 'Lasso', controller.toggleLasso),
              if (MindController.clipboard != null)
                button('mind-paste', Icons.paste, 'Einfügen', () {
                  final p = currentPage();
                  controller.paste(p, pageIndex?.call(p) ?? 0);
                }),
              if (page?.mind != null) ...[
                button('mind-arrange', Icons.auto_fix_high, 'Neu anordnen', () => controller.change(page!, (m) => m.arrange(page.size))),
                _lines(page!),
              ],
              if (node != null && page != null) ...[
                button('mind-page-up', Icons.arrow_upward, 'Seite davor', () => controller.toNeighbour(-1)),
                button('mind-page-down', Icons.arrow_downward, 'Seite danach', () => controller.toNeighbour(1)),
                button('mind-copy', Icons.copy, 'Kopieren', controller.copy),
                button('mind-copy-branch', Icons.account_tree_outlined, 'Ast kopieren', () => controller.copy(branch: true)),
                button('mind-edit-text', Icons.text_fields, 'Text', () => unawaited(editMindText(context, controller, page, node.id))),
                PopupMenuButton<MindShape>(
                  key: const Key('mind-shape'),
                  tooltip: 'Form',
                  onSelected: (shape) {
                    final ids = {...controller.marked};
                    controller.change(page, (m) {
                      for (final id in ids) {
                        final n = m.node(id);
                        if (n == null) continue;
                        n.shape = shape;
                        if (shape == MindShape.square) n.rect = Rect.fromCenter(center: n.rect.center, width: n.rect.height, height: n.rect.height);
                      }
                    });
                  },
                  itemBuilder: (_) => [for (final s in MindShape.values) PopupMenuItem(value: s, child: Text(s.label))],
                  child: const Padding(padding: EdgeInsets.all(10), child: Text('Form ▾')),
                ),
                button('mind-fill', Icons.format_color_fill, 'Füllung', () => unawaited(_color(context, fill: true))),
                button('mind-border', Icons.border_color, 'Rand', () => unawaited(_color(context, fill: false))),
                button('mind-connect', Icons.timeline, controller.connecting ? 'Jetzt zweites Kästchen antippen' : 'Verbinden / Trennen', controller.toggleConnect),
                button('mind-delete', Icons.delete_outline, 'Löschen', controller.delete),
              ],
            ],
          ),
        ),
      );
    },
  );
}
