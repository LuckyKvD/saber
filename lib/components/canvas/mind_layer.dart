import 'dart:async';
import 'dart:math';

import 'package:flex_color_picker/flex_color_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/canvas/_stroke.dart';
import 'package:saber/components/theming/feder_context_menu.dart';
import 'package:saber/data/editor/mind_map.dart';
import 'package:saber/data/editor/page.dart';

/// Zustand beim Bearbeiten der Mindmap; der Editor trägt Rückgängig und Speichern ein.
class MindController extends ChangeNotifier {
  MindController({required this.record});

  /// Nach jeder abgeschlossenen Änderung.
  final void Function(EditorPage page, Map<String, dynamic>? before, List<Stroke> removed, List<Stroke> added) record;

  var _editing = false;
  bool get editing => _editing;
  set editing(bool v) {
    _editing = v;
    if (!v) {
      selected = null;
      page = null;
      connecting = false;
    }
    notifyListeners();
  }

  EditorPage? page;
  int? selected;
  var connecting = false;

  MindNode? get node => selected == null ? null : page?.mind?.node(selected!);

  void select(EditorPage p, int? id) {
    final m = p.mind;
    if (connecting && id != null && selected != null && identical(p, page) && m != null) {
      final from = selected!;
      connecting = false;
      change(p, (m) => m.toggleEdge(from, id));
    }
    // Wird dasselbe Kästchen erneut gewählt, bleibt das Verbinden an.
    if (id != selected || !identical(p, page)) connecting = false;
    page = p;
    selected = id;
    notifyListeners();
  }

  Map<String, dynamic>? _before;
  Map<int, Rect> _rects = const {};
  List<Stroke> _ink = const [], _now = const [];
  List<Rect> _inkFrom = const [];

  /// Beginn eines Ziehens: merkt sich die Lage und die Tinte der Kästchen [ids].
  void start(EditorPage p, Iterable<int> ids) {
    final m = p.mind!;
    _before = m.toJson();
    _rects = {for (final id in ids) id: m.node(id)!.rect};
    _ink = MindMap.inkIn(p.strokes, _rects.values);
    _now = _ink;
    // Zu jedem Strich das Kästchen, in dem er liegt.
    _inkFrom = [for (final s in _ink) _rects.values.firstWhere((r) => MindMap.inkIn([s], [r]).isNotEmpty)];
    page = p;
  }

  /// Während des Ziehens: [change] bildet die alte Lage eines Kästchens auf die neue ab.
  void drag(Rect Function(Rect old) change) {
    final p = page, m = p?.mind;
    if (p == null || m == null || _before == null) return;
    for (final e in _rects.entries) {
      m.node(e.key)?.rect = change(e.value);
    }
    final next = <Stroke>[];
    for (var i = 0; i < _ink.length; i++) {
      final copy = MindMap.moved(_ink[i], _inkFrom[i], change(_inkFrom[i]));
      final at = p.strokes.indexOf(_now[i]);
      if (at >= 0) p.strokes[at] = copy;
      next.add(copy);
    }
    _now = next;
    p.redrawStrokes();
    notifyListeners();
  }

  void end() {
    final p = page, before = _before;
    _before = null;
    if (p == null || before == null) return;
    record(p, before, _ink, identical(_now, _ink) ? _ink : _now);
    notifyListeners();
  }

  /// Eine Änderung in einem Schritt.
  void change(EditorPage p, void Function(MindMap m) edit) {
    final before = p.mind?.toJson();
    edit(p.mind ??= MindMap());
    record(p, before, const [], const []);
    notifyListeners();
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
        final selected = editing && identical(c.page, page) ? c.node : null;
        if (m == null || m.isEmpty) return const SizedBox.expand();
        return Stack(
          children: [
            Positioned.fill(child: IgnorePointer(child: CustomPaint(painter: MindPainter(m.toJson(), selected?.id)))),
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
                      c.start(page, [n.id]);
                      _travel = Offset.zero;
                    },
                    onPanUpdate: (d) {
                      _travel += d.delta;
                      c.drag((r) => r.shift(_travel));
                    },
                    onPanEnd: (_) => c.end(),
                  ),
                ),
              if (selected != null) ...[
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

class MindPainter extends CustomPainter {
  MindPainter(this.json, this.selected) : map = MindMap.fromJson(json)!;
  final Map<String, dynamic> json;
  final MindMap map;
  final int? selected;

  @override
  void paint(Canvas canvas, Size size) {
    for (final e in map.edges) {
      final a = map.node(e.from), b = map.node(e.to);
      if (a != null && b != null) _edge(canvas, a, b, e.arrow);
    }
    for (final n in map.nodes) {
      final path = shapePath(n);
      if (n.fill != 0) canvas.drawPath(path, Paint()..color = Color(n.fill));
      canvas.drawPath(
        path,
        Paint()
          ..color = Color(n.border)
          ..style = PaintingStyle.stroke
          ..strokeWidth = n.id == selected ? 6 : 3,
      );
      if (n.text.isEmpty) continue;
      final r = n.shape == MindShape.triangle ? Rect.fromLTRB(n.rect.left + n.rect.width * 0.2, n.rect.center.dy, n.rect.right - n.rect.width * 0.2, n.rect.bottom) : n.rect.deflate(n.rect.shortestSide * 0.08);
      final dark = n.fill != 0 && Color(n.fill).computeLuminance() < 0.4;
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

  /// Verbindung, am Anfang dick und zum Ende dünn; weiter außen insgesamt schmaler.
  void _edge(Canvas canvas, MindNode a, MindNode b, bool arrow) {
    final level = map.depth(a.id);
    final w0 = max(4.0, 18.0 - 6 * level), w1 = max(2.0, w0 * 0.3);
    final Offset p0 = a.rect.center, p3 = b.rect.center;
    Offset p1 = p0, p2 = p3;
    var end = p3;
    final d = p3 - p0;
    switch (map.kind) {
      case MindKind.mindmap:
        final across = d.dx.abs() >= d.dy.abs();
        p1 = p0 + (across ? Offset(d.dx * 0.5, 0) : Offset(0, d.dy * 0.5));
        p2 = p3 - (across ? Offset(d.dx * 0.5, 0) : Offset(0, d.dy * 0.5));
      case MindKind.fish when map.parent(a.id) == null:
        // Gräte: schräg auf die Mittellinie, die am Kopf endet.
        final foot = Offset(min(a.rect.left, b.rect.center.dx + d.dy.abs() * 0.5), a.rect.center.dy);
        canvas.drawLine(a.rect.center, foot, Paint()..color = Color(a.border)..strokeWidth = 8);
        _taper(canvas, foot, foot, p3, p3, 9, 3, Color(b.border));
        return;
      case _:
        p1 = Offset.lerp(p0, p3, 1 / 3)!;
        p2 = Offset.lerp(p0, p3, 2 / 3)!;
    }
    // Die Linie endet am Rand des Ziels, damit die Pfeilspitze sichtbar bleibt.
    var t = 1.0;
    while (t > 0.05 && b.rect.inflate(2).contains(end)) {
      t -= 0.02;
      end = _bezier(p0, p1, p2, p3, t);
    }
    _taper(canvas, p0, p1, p2, p3, w0, w1, Color(b.border), until: t);
    if (arrow) {
      final before = _bezier(p0, p1, p2, p3, max(0, t - 0.05));
      final angle = (end - before).direction;
      canvas.drawPath(
        Path()..addPolygon([end, end - Offset.fromDirection(angle - 0.45, 22), end - Offset.fromDirection(angle + 0.45, 22)], true),
        Paint()..color = Color(b.border),
      );
    }
  }

  static Offset _bezier(Offset a, Offset b, Offset c, Offset d, double t) {
    final u = 1 - t;
    return a * (u * u * u) + b * (3 * u * u * t) + c * (3 * u * t * t) + d * (t * t * t);
  }

  static void _taper(Canvas canvas, Offset p0, Offset p1, Offset p2, Offset p3, double w0, double w1, Color color, {double until = 1}) {
    const steps = 24;
    final left = <Offset>[], right = <Offset>[];
    for (var i = 0; i <= steps; i++) {
      final t = until * i / steps;
      final here = _bezier(p0, p1, p2, p3, t);
      var dir = _bezier(p0, p1, p2, p3, min(1, t + 0.01)) - _bezier(p0, p1, p2, p3, max(0, t - 0.01));
      if (dir.distance == 0) dir = p3 - p0;
      if (dir.distance == 0) return;
      final n = Offset(-dir.dy, dir.dx) / dir.distance * ((w0 + (w1 - w0) * i / steps) / 2);
      left.add(here + n);
      right.add(here - n);
    }
    canvas.drawPath(Path()..addPolygon([...left, ...right.reversed], true), Paint()..color = color);
  }

  @override
  bool shouldRepaint(MindPainter old) => old.selected != selected || old.json.toString() != json.toString();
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
  const MindBar({super.key, required this.controller, required this.currentPage});
  final MindController controller;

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
    final id = node.id;
    controller.change(page, (m) => fill ? m.node(id)?.fill = chosen : m.node(id)?.border = chosen);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: controller,
    builder: (context, _) {
      final node = controller.node, page = controller.page;
      Widget button(String key, IconData icon, String label, VoidCallback onPressed) => TextButton.icon(key: Key(key), onPressed: onPressed, icon: Icon(icon, size: 18), label: Text(label));
      return Material(
        color: Theme.of(context).colorScheme.secondaryContainer,
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              button('mind-done', Icons.check, 'Fertig', () => controller.editing = false),
              PopupMenuButton<MindKind>(
                key: const Key('mind-new'),
                tooltip: 'Vorlage',
                onSelected: (kind) {
                  final p = currentPage();
                  controller.change(p, (m) {
                    final t = MindMap.template(kind, p.size);
                    if (m.isEmpty) m.kind = kind;
                    // Neben Vorhandenem bekommen die neuen Kästchen eigene Nummern.
                    final base = m.nodes.fold(0, (a, n) => max(a, n.id));
                    m.nodes.addAll([for (final n in t.nodes) MindNode(id: base + n.id, rect: n.rect, shape: n.shape, fill: n.fill, border: n.border)]);
                    m.edges.addAll([for (final e in t.edges) MindEdge(base + e.from, base + e.to)]);
                  });
                },
                itemBuilder: (_) => [for (final k in MindKind.values) PopupMenuItem(value: k, child: Text(k.label))],
                child: const Padding(padding: EdgeInsets.all(10), child: Text('＋ Vorlage')),
              ),
              if (page?.mind != null) button('mind-arrange', Icons.auto_fix_high, 'Neu anordnen', () => controller.change(page!, (m) => m.arrange(page.size))),
              if (node != null && page != null) ...[
                button('mind-edit-text', Icons.text_fields, 'Text', () => unawaited(editMindText(context, controller, page, node.id))),
                PopupMenuButton<MindShape>(
                  key: const Key('mind-shape'),
                  tooltip: 'Form',
                  onSelected: (shape) {
                    final id = node.id;
                    controller.change(page, (m) {
                      final n = m.node(id)!;
                      n.shape = shape;
                      if (shape == MindShape.square) n.rect = Rect.fromCenter(center: n.rect.center, width: n.rect.height, height: n.rect.height);
                    });
                  },
                  itemBuilder: (_) => [for (final s in MindShape.values) PopupMenuItem(value: s, child: Text(s.label))],
                  child: const Padding(padding: EdgeInsets.all(10), child: Text('Form')),
                ),
                button('mind-fill', Icons.format_color_fill, 'Füllung', () => unawaited(_color(context, fill: true))),
                button('mind-border', Icons.border_color, 'Rand', () => unawaited(_color(context, fill: false))),
                button('mind-connect', Icons.timeline, controller.connecting ? 'Zweites Kästchen antippen' : 'Verbinden', () {
                  controller.connecting = !controller.connecting;
                  controller.select(page, node.id);
                }),
                button('mind-arrow', Icons.arrow_right_alt, 'Pfeil', () {
                  final id = node.id;
                  controller.change(page, (m) {
                    final own = m.edges.where((e) => e.to == id).toList();
                    final edges = own.isEmpty ? m.edges.where((e) => e.from == id).toList() : own;
                    final on = !edges.every((e) => e.arrow);
                    for (final e in edges) {
                      e.arrow = on;
                    }
                  });
                }),
                button('mind-delete', Icons.delete_outline, 'Löschen', () {
                  final id = node.id;
                  controller.selected = null;
                  controller.change(page, (m) => m.remove(id));
                }),
              ],
            ],
          ),
        ),
      );
    },
  );
}
