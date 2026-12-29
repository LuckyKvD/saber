import 'dart:math';
import 'dart:ui';

import 'package:perfect_freehand/perfect_freehand.dart';
import 'package:saber/components/canvas/_stroke.dart';

/// Mindmap einer Seite: Kästchen und Verbindungen. Die Handschrift darin sind ganz
/// normale Striche der Seite; sie wandern beim Verschieben und Vergrößern mit.
enum MindShape {
  rect('Rechteck'),
  square('Quadrat'),
  circle('Kreis'),
  triangle('Dreieck');

  const MindShape(this.label);
  final String label;
}

enum MindKind {
  mindmap('Mindmap'),
  tree('Baumdiagramm'),
  fish('Fischgräte'),
  free('Freies Diagramm');

  const MindKind(this.label);
  final String label;
}

const mindBranchColors = <int>[0xFF4472C4, 0xFFED7D31, 0xFF70AD47, 0xFFC00000, 0xFF7030A0, 0xFF00897B, 0xFFBF8F00, 0xFF5D4037];

class MindNode {
  MindNode({required this.id, required this.rect, this.shape = MindShape.rect, this.fill = 0xFFFFFFFF, this.border = 0xFF4472C4, this.text = ''});
  final int id;
  Rect rect;
  MindShape shape;

  /// Füllung und Rand als ARGB; 0 = ohne Füllung.
  int fill, border;
  String text;

  Map<String, dynamic> toJson() => {
    'i': id,
    'r': [rect.left, rect.top, rect.width, rect.height],
    's': shape.name,
    'f': fill,
    'b': border,
    if (text.isNotEmpty) 't': text,
  };

  static MindNode? fromJson(Object? j) {
    if (j is! Map) return null;
    final r = j['r'];
    if (j['i'] is! num || r is! List || r.length != 4) return null;
    final v = [for (final e in r) (e as num).toDouble()];
    return MindNode(
      id: (j['i'] as num).toInt(),
      rect: Rect.fromLTWH(v[0], v[1], v[2], v[3]),
      shape: MindShape.values.where((s) => s.name == j['s']).firstOrNull ?? MindShape.rect,
      fill: (j['f'] as num?)?.toInt() ?? 0xFFFFFFFF,
      border: (j['b'] as num?)?.toInt() ?? 0xFF4472C4,
      text: j['t'] is String ? j['t'] as String : '',
    );
  }
}

class MindEdge {
  MindEdge(this.from, this.to, {this.arrow = false});
  final int from, to;
  bool arrow;
}

class MindMap {
  MindMap({this.kind = MindKind.mindmap, List<MindNode>? nodes, List<MindEdge>? edges}) : nodes = nodes ?? [], edges = edges ?? [];
  MindKind kind;
  final List<MindNode> nodes;
  final List<MindEdge> edges;

  static const minSize = 40.0;

  bool get isEmpty => nodes.isEmpty;
  MindNode? node(int id) => nodes.where((n) => n.id == id).firstOrNull;
  int get _nextId => nodes.fold(0, (a, n) => max(a, n.id)) + 1;
  Rect get bounds => nodes.isEmpty ? Rect.zero : nodes.skip(1).fold(nodes.first.rect, (a, n) => a.expandToInclude(n.rect));
  List<MindNode> children(int id) => [for (final e in edges) if (e.from == id) ?node(e.to)];
  MindNode? parent(int id) => node(edges.where((e) => e.to == id).firstOrNull?.from ?? -1);

  /// Abstand zur Wurzel (auch bei Ringen endlich).
  int depth(int id) {
    var d = 0;
    final seen = <int>{id};
    for (var p = parent(id); p != null && seen.add(p.id); p = parent(p.id)) {
      d++;
    }
    return d;
  }

  MindNode add(Rect rect, {MindShape shape = MindShape.rect, int? fill, int border = 0xFF4472C4}) {
    final n = MindNode(id: _nextId, rect: rect, shape: shape, fill: fill ?? 0xFFFFFFFF, border: border);
    nodes.add(n);
    return n;
  }

  /// Neuer Nachbar in Richtung [dir] (Einheitsvektor), gleich verbunden.
  MindNode addNext(MindNode from, Offset dir, Size page) {
    final root = parent(from.id) == null;
    final border = root ? mindBranchColors[children(from.id).length % mindBranchColors.length] : from.border;
    final size = Size(from.shape == MindShape.circle && root ? from.rect.width * 0.8 : from.rect.width, from.rect.height * (root ? 0.75 : 1));
    final step = Offset(dir.dx * (from.rect.width + size.width / 2 + 30), dir.dy * (from.rect.height + size.height / 2 + 20));
    var rect = Rect.fromCenter(center: from.rect.center + step, width: size.width, height: size.height);
    // Nicht auf ein vorhandenes Kästchen legen.
    final aside = dir.dx != 0 ? Offset(0, size.height + 16) : Offset(size.width + 16, 0);
    for (var i = 1; i < 12 && nodes.any((n) => n.rect.overlaps(rect)); i++) {
      rect = Rect.fromCenter(center: from.rect.center + step + aside * (i.isOdd ? (i + 1) / 2 : -i / 2), width: size.width, height: size.height);
    }
    final n = add(_inside(rect, page), shape: from.shape == MindShape.circle && root ? MindShape.rect : from.shape, border: border);
    edges.add(MindEdge(from.id, n.id));
    return n;
  }

  static Rect _inside(Rect r, Size page) => r.shift(Offset(
    r.left < 0 ? -r.left : min(0, page.width - r.right).toDouble(),
    r.top < 0 ? -r.top : min(0, page.height - r.bottom).toDouble(),
  ));

  /// Verbindet zwei Kästchen; ist schon eine Verbindung da, wird sie gelöst.
  void toggleEdge(int a, int b) {
    if (a == b) return;
    final before = edges.length;
    edges.removeWhere((e) => (e.from == a && e.to == b) || (e.from == b && e.to == a));
    if (edges.length == before) edges.add(MindEdge(a, b));
  }

  void remove(int id) {
    nodes.removeWhere((n) => n.id == id);
    edges.removeWhere((e) => e.from == id || e.to == id);
  }

  /// Vorlage in der Mitte der Seite.
  static MindMap template(MindKind kind, Size page) {
    final m = MindMap(kind: kind);
    final w = page.width * 0.2, h = w * 0.5;
    Offset at(double x, double y) => Offset(page.width * x, page.height * y);
    Rect box(Offset c, [double sw = 1, double sh = 1]) => Rect.fromCenter(center: c, width: w * sw, height: h * sh);
    switch (kind) {
      case MindKind.mindmap:
        final root = m.add(box(at(0.5, 0.3), 1.2, 2.2), shape: MindShape.circle, border: 0xFF264478);
        var i = 0;
        for (final c in [at(0.18, 0.18), at(0.82, 0.18), at(0.18, 0.42), at(0.82, 0.42)]) {
          m.edges.add(MindEdge(root.id, m.add(box(c), border: mindBranchColors[i++]).id));
        }
      case MindKind.tree:
        final root = m.add(box(at(0.5, 0.12)), border: 0xFF264478);
        for (var i = 0; i < 3; i++) {
          m.edges.add(MindEdge(root.id, m.add(box(at(0.2 + 0.3 * i, 0.3)), border: mindBranchColors[i]).id));
        }
      case MindKind.fish:
        final head = m.add(box(at(0.86, 0.3), 1, 1.4), border: 0xFF264478);
        for (var i = 0; i < 4; i++) {
          final c = at(0.18 + 0.28 * (i ~/ 2), i.isEven ? 0.14 : 0.46);
          m.edges.add(MindEdge(head.id, m.add(box(c), border: mindBranchColors[i]).id));
        }
      case MindKind.free:
        m.add(box(at(0.5, 0.3)));
    }
    return m;
  }

  /// Ordnet neu, nur auf Knopfdruck. Freie Diagramme bleiben, wie sie sind.
  void arrange(Size page) {
    if (kind == MindKind.free || nodes.isEmpty) return;
    final roots = [for (final n in nodes) if (parent(n.id) == null) n];
    final root = roots.isEmpty ? nodes.first : roots.first;
    const gap = 24.0, level = 60.0;
    final seen = <int>{root.id};
    final tree = <int, List<MindNode>>{};
    void collect(MindNode n) {
      tree[n.id] = [for (final c in children(n.id)) if (seen.add(c.id)) c];
      tree[n.id]!.forEach(collect);
    }

    collect(root);
    if (kind == MindKind.fish) {
      final branches = tree[root.id]!;
      for (var i = 0; i < branches.length; i++) {
        final n = branches[i];
        final x = root.rect.left - (i ~/ 2 + 1) * (n.rect.width + level);
        final y = root.rect.center.dy + (i.isEven ? -1 : 1) * (n.rect.height + level * 2);
        n.rect = _inside(Rect.fromCenter(center: Offset(x, y), width: n.rect.width, height: n.rect.height), page);
        final subs = tree[n.id]!;
        for (var k = 0; k < subs.length; k++) {
          final s = subs[k];
          final away = i.isEven ? -1 : 1;
          s.rect = _inside(Rect.fromCenter(center: n.rect.center + Offset(0, away * (k + 1) * (s.rect.height + gap)), width: s.rect.width, height: s.rect.height), page);
        }
      }
      return;
    }
    final down = kind == MindKind.tree;
    double extent(MindNode n) => down ? n.rect.width : n.rect.height;
    double span(MindNode n) {
      final c = tree[n.id]!;
      return c.isEmpty ? extent(n) : max(extent(n), c.fold(0.0, (a, x) => a + span(x)) + gap * (c.length - 1));
    }

    void place(MindNode n, List<MindNode> kids, int side) {
      final total = kids.fold(0.0, (a, x) => a + span(x)) + gap * max(0, kids.length - 1);
      var at = (down ? n.rect.center.dx : n.rect.center.dy) - total / 2;
      for (final c in kids) {
        final mid = at + span(c) / 2;
        final center = down
            ? Offset(mid, n.rect.bottom + level + c.rect.height / 2)
            : Offset(side > 0 ? n.rect.right + level + c.rect.width / 2 : n.rect.left - level - c.rect.width / 2, mid);
        c.rect = _inside(Rect.fromCenter(center: center, width: c.rect.width, height: c.rect.height), page);
        place(c, tree[c.id]!, side);
        at += span(c) + gap;
      }
    }

    final kids = tree[root.id]!;
    if (down) {
      place(root, kids, 1);
    } else {
      // Die Hauptäste je zur Hälfte nach rechts und links.
      final half = (kids.length + 1) ~/ 2;
      place(root, kids.sublist(0, half), 1);
      place(root, kids.sublist(half), -1);
    }
  }

  Map<String, dynamic> toJson() => {
    'k': kind.name,
    'n': [for (final n in nodes) n.toJson()],
    'e': [for (final e in edges) [e.from, e.to, if (e.arrow) 1]],
  };

  static MindMap? fromJson(Object? j) {
    if (j is! Map) return null;
    return MindMap(
      kind: MindKind.values.where((k) => k.name == j['k']).firstOrNull ?? MindKind.free,
      nodes: [for (final n in (j['n'] as List?) ?? const []) ?MindNode.fromJson(n)],
      edges: [
        for (final e in (j['e'] as List?) ?? const [])
          if (e is List && e.length >= 2) MindEdge((e[0] as num).toInt(), (e[1] as num).toInt(), arrow: e.length > 2 && e[2] == 1),
      ],
    );
  }

  /// Striche, die (zu mindestens vier Fünfteln) in einem der Kästchen liegen.
  static List<Stroke> inkIn(List<Stroke> strokes, Iterable<Rect> rects) => [
    for (final s in strokes)
      if (rects.any((r) {
        if (s.runtimeType != Stroke) return r.contains(s.highQualityPath.getBounds().center);
        if (s.points.isEmpty) return false;
        return s.points.where((p) => r.contains(Offset(p.x, p.y))).length >= s.points.length * 0.8;
      })) s,
  ];

  /// Kopie eines Strichs, mit dem Kästchen von [from] nach [to] gebracht.
  static Stroke moved(Stroke s, Rect from, Rect to) {
    Offset map(Offset p) => Offset(to.left + (p.dx - from.left) * to.width / from.width, to.top + (p.dy - from.top) * to.height / from.height);
    final copy = s.copy();
    // Gezeichnete Kreise und Rechtecke werden nur verschoben.
    if (s.runtimeType != Stroke) {
      final c = s.highQualityPath.getBounds().center;
      return copy..shift(map(c) - c);
    }
    final points = [
      for (final p in s.points)
        () {
          final o = map(Offset(p.x, p.y));
          return PointVector(o.dx, o.dy, p.pressure);
        }(),
    ];
    copy.points
      ..clear()
      ..addAll(points);
    return copy;
  }
}
