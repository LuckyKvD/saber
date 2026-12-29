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

/// Wie „Neu anordnen“ die Kästchen legt.
enum MindKind { mindmap, tree, fish, free, right, radial, row, cycle }

enum MindTemplate {
  mindmap('Mindmap', MindKind.mindmap),
  deep('Mindmap mit Unterästen', MindKind.mindmap),
  star('Stern / Spinne', MindKind.radial),
  concept('Begriffsnetz', MindKind.free),
  tree('Baumdiagramm', MindKind.tree),
  org('Organigramm', MindKind.tree),
  logic('Logikbaum (nach rechts)', MindKind.right),
  decision('Entscheidungsbaum', MindKind.right),
  flow('Flussdiagramm', MindKind.tree),
  timeline('Zeitstrahl', MindKind.row),
  cycle('Kreislauf', MindKind.cycle),
  fish('Fischgräte', MindKind.fish),
  causes('Ursache und Wirkung (6 M)', MindKind.fish),
  swot('SWOT', MindKind.free),
  eisenhower('Eisenhower-Matrix', MindKind.free),
  proCon('Pro und Contra', MindKind.tree),
  venn('Venn-Diagramm', MindKind.free),
  pyramid('Pyramide', MindKind.free),
  free('Freies Diagramm', MindKind.free);

  const MindTemplate(this.label, this.kind);
  final String label;
  final MindKind kind;
}

/// Verlauf einer Verbindung; [auto] richtet sich nach der Art der Vorlage.
enum MindLine {
  auto('Automatisch'),
  curve('Geschwungen'),
  straight('Gerade'),
  elbow('Rechtwinklig'),
  arc('Bogen');

  const MindLine(this.label);
  final String label;
}

enum MindWidth {
  taper('Dick nach dünn'),
  thick('Gleichmäßig dick'),
  thin('Dünn');

  const MindWidth(this.label);
  final String label;
}

enum MindDash {
  solid('Durchgezogen'),
  dashed('Gestrichelt'),
  dotted('Gepunktet');

  const MindDash(this.label);
  final String label;
}

const mindBranchColors = <int>[0xFF4472C4, 0xFFED7D31, 0xFF70AD47, 0xFFC00000, 0xFF7030A0, 0xFF00897B, 0xFFBF8F00, 0xFF5D4037];

class MindNode {
  MindNode({required this.id, required this.rect, this.shape = MindShape.rect, this.fill = 0xFFFFFFFF, this.border = 0xFF4472C4, this.text = ''});
  final int id;
  Rect rect;
  MindShape shape;

  MindNode copy(int id) => MindNode(id: id, rect: rect, shape: shape, fill: fill, border: border, text: text);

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
  MindEdge(this.from, this.to, {this.arrow = false, this.back = false, this.line = MindLine.auto, this.width = MindWidth.taper, this.dash = MindDash.solid});
  final int from, to;

  /// Pfeilspitze am Ziel bzw. am Anfang.
  bool arrow, back;
  MindLine line;
  MindWidth width;
  MindDash dash;

  MindEdge between(int a, int b) => MindEdge(a, b, arrow: arrow, back: back, line: line, width: width, dash: dash);

  List<Object> toJson() {
    final style = <String, Object>{
      if (back) 'a': 1,
      if (line != MindLine.auto) 'l': line.name,
      if (width != MindWidth.taper) 'w': width.name,
      if (dash != MindDash.solid) 'd': dash.name,
    };
    return [from, to, if (arrow || style.isNotEmpty) arrow ? 1 : 0, if (style.isNotEmpty) style];
  }

  static MindEdge? fromJson(Object? e) {
    if (e is! List || e.length < 2) return null;
    final style = e.length > 3 && e[3] is Map ? e[3] as Map : const {};
    return MindEdge(
      (e[0] as num).toInt(),
      (e[1] as num).toInt(),
      arrow: e.length > 2 && e[2] == 1,
      back: style['a'] == 1,
      line: MindLine.values.where((v) => v.name == style['l']).firstOrNull ?? MindLine.auto,
      width: MindWidth.values.where((v) => v.name == style['w']).firstOrNull ?? MindWidth.taper,
      dash: MindDash.values.where((v) => v.name == style['d']).firstOrNull ?? MindDash.solid,
    );
  }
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
    final like = edges.where((e) => e.from == from.id).firstOrNull ?? edges.where((e) => e.to == from.id).firstOrNull;
    edges.add(like?.between(from.id, n.id) ?? MindEdge(from.id, n.id));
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

  /// Die Verbindungen der Kästchen [ids]: die eingehenden, sonst die ausgehenden; ohne Auswahl alle.
  List<MindEdge> edgesOf(Set<int> ids) => ids.isEmpty
      ? edges
      : [
          for (final id in ids)
            ...(edges.any((e) => e.to == id) ? edges.where((e) => e.to == id) : edges.where((e) => e.from == id)),
        ];

  /// Kästchen [ids] mit den Verbindungen dazwischen, zum Kopieren.
  MindMap part(Set<int> ids) => MindMap(
    kind: kind,
    nodes: [for (final n in nodes) if (ids.contains(n.id)) n.copy(n.id)],
    edges: [for (final e in edges) if (ids.contains(e.from) && ids.contains(e.to)) e.between(e.from, e.to)],
  );

  /// Alle Kästchen, die mit [ids] direkt oder über andere verbunden sind, samt [ids].
  Set<int> connected(Iterable<int> ids) {
    final seen = <int>{...ids}, open = [...ids];
    while (open.isNotEmpty) {
      final at = open.removeLast();
      for (final e in edges) {
        if (e.from == at && seen.add(e.to)) open.add(e.to);
        if (e.to == at && seen.add(e.from)) open.add(e.from);
      }
    }
    return seen;
  }

  /// Ein Kästchen samt allem, was darunter hängt.
  Set<int> branch(int id) {
    final seen = <int>{id}, open = [id];
    while (open.isNotEmpty) {
      for (final c in children(open.removeLast())) {
        if (seen.add(c.id)) open.add(c.id);
      }
    }
    return seen;
  }

  /// Fügt [other] mit neuen Nummern ein, um [shift] versetzt. Gibt alte → neue Nummer zurück.
  Map<int, int> insert(MindMap other, Offset shift, Size page) {
    var next = _nextId;
    final ids = <int, int>{};
    var bounds = other.bounds.shift(shift);
    final into = _inside(bounds, page).topLeft - bounds.topLeft + shift;
    for (final n in other.nodes) {
      ids[n.id] = next;
      nodes.add(n.copy(next++)..rect = n.rect.shift(into));
    }
    edges.addAll([for (final e in other.edges) e.between(ids[e.from]!, ids[e.to]!)]);
    return ids;
  }

  /// Vorlage in der Mitte der Seite.
  static MindMap template(MindTemplate t, Size page) {
    final m = MindMap(kind: t.kind);
    final w = page.width * 0.18, h = w * 0.5;
    Offset at(double x, double y) => Offset(page.width * x, page.height * y);
    MindNode box(double x, double y, {double sw = 1, double sh = 1, MindShape shape = MindShape.rect, int color = 0xFF264478, int? fill, String text = ''}) =>
        m.add(Rect.fromCenter(center: at(x, y), width: w * sw, height: h * sh), shape: shape, border: color, fill: fill)..text = text;
    void link(MindNode a, MindNode b, {bool arrow = false, MindLine line = MindLine.auto, MindWidth width = MindWidth.taper}) =>
        m.edges.add(MindEdge(a.id, b.id, arrow: arrow, line: line, width: width));
    int color(int i) => mindBranchColors[i % mindBranchColors.length];

    switch (t) {
      case MindTemplate.mindmap:
        final root = box(0.5, 0.3, sw: 1.2, sh: 2.2, shape: MindShape.circle);
        var i = 0;
        for (final (x, y) in const [(0.18, 0.18), (0.82, 0.18), (0.18, 0.42), (0.82, 0.42)]) {
          link(root, box(x, y, color: color(i++)));
        }
      case MindTemplate.deep:
        final root = box(0.5, 0.36, sw: 1.2, sh: 2.2, shape: MindShape.circle);
        for (var i = 0; i < 4; i++) {
          final x = i.isEven ? 0.28 : 0.72, y = i < 2 ? 0.2 : 0.52;
          final main = box(x, y, sw: 0.9, color: color(i));
          link(root, main);
          for (var k = 0; k < 2; k++) {
            link(main, box(i.isEven ? 0.09 : 0.91, y + (k == 0 ? -0.055 : 0.055), sw: 0.8, sh: 0.8, color: color(i)));
          }
        }
      case MindTemplate.star:
        final root = box(0.5, 0.34, sw: 1.3, sh: 2.4, shape: MindShape.circle);
        for (var i = 0; i < 6; i++) {
          final a = -pi / 2 + i * pi / 3;
          link(root, box(0.5 + 0.36 * cos(a), 0.34 + 0.26 * sin(a), color: color(i), shape: MindShape.circle, sh: 1.6), line: MindLine.straight);
        }
      case MindTemplate.concept:
        final n = [
          for (final (i, (x, y)) in const [(0.5, 0.1), (0.2, 0.27), (0.8, 0.27), (0.35, 0.46), (0.65, 0.46)].indexed) box(x, y, color: color(i)),
        ];
        for (final (a, b) in const [(0, 1), (0, 2), (1, 3), (2, 4), (3, 4), (1, 2)]) {
          link(n[a], n[b], arrow: true, width: MindWidth.thin);
        }
      case MindTemplate.tree:
        final root = box(0.5, 0.1);
        for (var i = 0; i < 3; i++) {
          link(root, box(0.2 + 0.3 * i, 0.28, color: color(i)));
        }
      case MindTemplate.org:
        final root = box(0.5, 0.09, text: 'Leitung');
        for (var i = 0; i < 3; i++) {
          final lead = box(0.18 + 0.32 * i, 0.24, color: color(i));
          link(root, lead, line: MindLine.elbow, width: MindWidth.thin);
          for (var k = 0; k < 2; k++) {
            link(lead, box(0.105 + 0.32 * i + 0.15 * k, 0.39, sw: 0.78, color: color(i)), line: MindLine.elbow, width: MindWidth.thin);
          }
        }
      case MindTemplate.logic:
        final root = box(0.13, 0.34, sh: 1.4);
        for (var i = 0; i < 3; i++) {
          final mid = box(0.45, 0.16 + 0.18 * i, color: color(i));
          link(root, mid, line: MindLine.elbow);
          for (var k = 0; k < 2; k++) {
            link(mid, box(0.8, 0.12 + 0.18 * i + 0.08 * k, color: color(i)), line: MindLine.elbow);
          }
        }
      case MindTemplate.decision:
        final root = box(0.13, 0.3, sw: 1.1, sh: 2, shape: MindShape.triangle, text: '?');
        for (var i = 0; i < 2; i++) {
          final c = i == 0 ? 0xFF70AD47 : 0xFFC00000;
          final mid = box(0.45, 0.18 + 0.24 * i, color: c, text: i == 0 ? 'Ja' : 'Nein');
          link(root, mid, arrow: true, line: MindLine.straight);
          for (var k = 0; k < 2; k++) {
            link(mid, box(0.8, 0.13 + 0.24 * i + 0.1 * k, color: c), arrow: true, line: MindLine.straight, width: MindWidth.thin);
          }
        }
      case MindTemplate.flow:
        final start = box(0.5, 0.07, shape: MindShape.circle, text: 'Start', color: 0xFF70AD47);
        final step = box(0.5, 0.19);
        final ask = box(0.5, 0.33, sw: 1.3, sh: 1.8, shape: MindShape.triangle, text: '?', color: 0xFFED7D31);
        final yes = box(0.28, 0.48, text: 'Ja');
        final no = box(0.72, 0.48, text: 'Nein');
        for (final (a, b) in [(start, step), (step, ask), (ask, yes), (ask, no)]) {
          link(a, b, arrow: true, line: MindLine.elbow, width: MindWidth.thin);
        }
      case MindTemplate.timeline:
        MindNode? last;
        for (var i = 0; i < 5; i++) {
          final n = box(0.12 + 0.19 * i, 0.25, sw: 0.8, color: color(i));
          if (last != null) link(last, n, arrow: true, line: MindLine.straight, width: MindWidth.thick);
          last = n;
        }
      case MindTemplate.cycle:
        final n = [
          for (var i = 0; i < 4; i++) box(0.5 + 0.3 * cos(-pi / 2 + i * pi / 2), 0.33 + 0.2 * sin(-pi / 2 + i * pi / 2), color: color(i), shape: MindShape.circle, sh: 1.8),
        ];
        for (var i = 0; i < 4; i++) {
          link(n[i], n[(i + 1) % 4], arrow: true, line: MindLine.arc, width: MindWidth.thick);
        }
      case MindTemplate.fish:
        final head = box(0.86, 0.3, sh: 1.4);
        for (var i = 0; i < 4; i++) {
          link(head, box(0.18 + 0.28 * (i ~/ 2), i.isEven ? 0.14 : 0.46, color: color(i)));
        }
      case MindTemplate.causes:
        final head = box(0.89, 0.3, sh: 1.6, text: 'Wirkung');
        const names = ['Mensch', 'Maschine', 'Material', 'Methode', 'Messung', 'Mitwelt'];
        for (var i = 0; i < 6; i++) {
          link(head, box(0.12 + 0.24 * (i ~/ 2), i.isEven ? 0.12 : 0.48, color: color(i), text: names[i]));
        }
      case MindTemplate.swot:
      case MindTemplate.eisenhower:
        final names = t == MindTemplate.swot
            ? const ['Stärken', 'Schwächen', 'Chancen', 'Risiken']
            : const ['Wichtig und dringend', 'Wichtig, nicht dringend', 'Dringend, nicht wichtig', 'Weder noch'];
        const fills = [0xFFE2F0D9, 0xFFFBE5D6, 0xFFDEEAF6, 0xFFEDEDED];
        for (var i = 0; i < 4; i++) {
          box(i.isEven ? 0.27 : 0.73, i < 2 ? 0.17 : 0.45, sw: 2.4, sh: 4, color: color(const [2, 3, 0, 7][i]), fill: fills[i], text: names[i]);
        }
      case MindTemplate.proCon:
        final root = box(0.5, 0.1, sw: 1.4);
        link(root, box(0.27, 0.3, sw: 2, sh: 3, color: 0xFF70AD47, fill: 0xFFE2F0D9, text: 'Pro'));
        link(root, box(0.73, 0.3, sw: 2, sh: 3, color: 0xFFC00000, fill: 0xFFFBE5D6, text: 'Contra'));
      case MindTemplate.venn:
        final d = page.width * 0.46 / w, dh = page.width * 0.46 / h;
        box(0.36, 0.2, sw: d, sh: dh, shape: MindShape.circle, color: 0xFF4472C4, fill: 0x334472C4);
        box(0.64, 0.2, sw: d, sh: dh, shape: MindShape.circle, color: 0xFFC00000, fill: 0x33C00000);
        box(0.5, 0.36, sw: d, sh: dh, shape: MindShape.circle, color: 0xFF70AD47, fill: 0x3370AD47);
      case MindTemplate.pyramid:
        for (var i = 0; i < 4; i++) {
          box(0.5, 0.14 + 0.075 * i, sw: 1.2 + 1.1 * i, sh: 1.1, color: color(i), fill: 0xFFFFFFFF);
        }
      case MindTemplate.free:
        box(0.5, 0.3);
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
    MindNode put(MindNode n, Offset c) => n..rect = _inside(Rect.fromCenter(center: c, width: n.rect.width, height: n.rect.height), page);
    if (kind == MindKind.radial || kind == MindKind.cycle) {
      final ring = <MindNode>[];
      void walk(MindNode n) {
        ring.add(n);
        tree[n.id]!.forEach(walk);
      }

      walk(root);
      if (kind == MindKind.radial) ring.removeAt(0);
      if (ring.isEmpty) return;
      final rx = page.width * 0.34, ry = min(rx, page.height * 0.26);
      final center = kind == MindKind.radial ? root.rect.center : Offset(page.width / 2, ry + ring.first.rect.height);
      for (var i = 0; i < ring.length; i++) {
        final a = -pi / 2 + i * 2 * pi / ring.length;
        put(ring[i], center + Offset(rx * cos(a), ry * sin(a)));
      }
      return;
    }
    if (kind == MindKind.row) {
      final chain = <MindNode>[];
      void walk(MindNode n) {
        chain.add(n);
        tree[n.id]!.forEach(walk);
      }

      walk(root);
      final y = root.rect.center.dy;
      var x = 16.0, line = 0;
      for (final n in chain) {
        if (x + n.rect.width > page.width && x > 16) {
          x = 16;
          line++;
        }
        put(n, Offset(x + n.rect.width / 2, y + line * (n.rect.height + level)));
        x += n.rect.width + level;
      }
      return;
    }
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
    if (down || kind == MindKind.right) {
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
    'e': [for (final e in edges) e.toJson()],
  };

  static MindMap? fromJson(Object? j) {
    if (j is! Map) return null;
    return MindMap(
      kind: MindKind.values.where((k) => k.name == j['k']).firstOrNull ?? MindKind.free,
      nodes: [for (final n in (j['n'] as List?) ?? const []) ?MindNode.fromJson(n)],
      edges: [for (final e in (j['e'] as List?) ?? const []) ?MindEdge.fromJson(e)],
    );
  }

  /// Striche, die mindestens zur Hälfte in einem der Kästchen liegen.
  static List<Stroke> inkIn(List<Stroke> strokes, Iterable<Rect> rects) => [
    for (final s in strokes)
      if (rects.any((r) => share(s, r) >= 0.5)) s,
  ];

  /// Anteil des Strichs, der in [r] liegt.
  static double share(Stroke s, Rect r) {
    if (s.runtimeType != Stroke) return r.contains(s.highQualityPath.getBounds().center) ? 1 : 0;
    if (s.points.isEmpty) return 0;
    return s.points.where((p) => r.contains(Offset(p.x, p.y))).length / s.points.length;
  }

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
