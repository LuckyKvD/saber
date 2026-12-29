import 'package:saber/data/editor/editor_history.dart';
import 'package:saber/data/editor/page.dart';
import 'package:saber/components/canvas/mind_layer.dart';
import 'package:sbn/tool_id.dart';
import 'package:sbn/has_size.dart';
import 'package:saber/data/editor/mind_map.dart';
import 'package:saber/components/canvas/_stroke.dart';
import 'package:perfect_freehand/perfect_freehand.dart';
import 'package:material_ui/material_ui.dart';
import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/tools/shape_recognizer.dart';

/// Zeichnet einen Weg entlang der Ecken mit leichtem, deterministischem Zittern.
List<Offset> path(List<Offset> corners, {bool close = true, double jitter = 2}) {
  final pts = <Offset>[];
  final n = close ? corners.length : corners.length - 1;
  var k = 0;
  for (var i = 0; i < n; i++) {
    final a = corners[i];
    final b = corners[(i + 1) % corners.length];
    for (var s = 0; s < 20; s++) {
      final t = s / 20;
      final j = math.sin(k * 1.7) * jitter;
      k++;
      pts.add(Offset.lerp(a, b, t)! + Offset(j, -j));
    }
  }
  pts.add(close ? corners.first + const Offset(3, 2) : corners.last);
  return pts;
}

void main() {
  test('erkennt Dreieck (rechtwinklig, nicht normiert)', () {
    final r = ShapeRecognizer.recognize(
      path(const [Offset(0, 0), Offset(0, 200), Offset(120, 200)]),
    );
    expect(r?.kind, HeldShapeKind.polygon);
    expect(r!.outline.length, 3);
  });

  test('erkennt Dreieck, wenn Start mitten auf einer Kante liegt', () {
    final pts = path(const [Offset(100, 0), Offset(200, 180), Offset(0, 180)]);
    final shifted = [...pts.sublist(30), ...pts.sublist(0, 30)];
    final r = ShapeRecognizer.recognize(shifted);
    expect(r?.kind, HeldShapeKind.polygon);
    expect(r!.outline.length, 3);
  });

  test('erkennt achsenparalleles Rechteck', () {
    final r = ShapeRecognizer.recognize(
      path(const [Offset(0, 0), Offset(200, 0), Offset(200, 140), Offset(0, 140)]),
    );
    expect(r?.kind, HeldShapeKind.rectangle);
    expect(r!.rect!.width, closeTo(200, 6));
    expect(r.rect!.height, closeTo(140, 6));
  });

  test('erkennt Kreis', () {
    final pts = [
      for (var i = 0; i <= 80; i++)
        Offset(
          100 + 80 * math.cos(2 * math.pi * i / 80) + math.sin(i * 1.3),
          100 + 80 * math.sin(2 * math.pi * i / 80),
        ),
    ];
    final r = ShapeRecognizer.recognize(pts);
    expect(r?.kind, HeldShapeKind.circle);
    expect(r!.radius, closeTo(80, 6));
  });

  test('erkennt gerade Linie', () {
    final r = ShapeRecognizer.recognize(
      path(const [Offset(0, 0), Offset(300, 40)], close: false),
    );
    expect(r?.kind, HeldShapeKind.line);
  });

  test('Kritzeln wird nicht umgewandelt', () {
    final pts = [
      for (var i = 0; i < 60; i++)
        Offset(i * 5.0, 40 * math.sin(i * 0.5) + 30 * math.cos(i * 1.9)),
    ];
    expect(ShapeRecognizer.recognize(pts), isNull);
  });

  test('Mindmap: Vorlage, verbinden, anordnen, speichern, Tinte wandert mit', () {
    const page = Size(1000, 1400);
    final m = MindMap.template(MindTemplate.mindmap, page);
    expect(m.nodes, hasLength(5));
    expect(m.edges, hasLength(4));
    final root = m.nodes.first;
    final child = m.addNext(root, const Offset(0, 1), page);
    expect(m.parent(child.id), same(root));
    expect(m.depth(child.id), 1);
    m.toggleEdge(m.nodes[1].id, child.id);
    expect(m.edges, hasLength(6));
    m.toggleEdge(child.id, m.nodes[1].id);
    expect(m.edges, hasLength(5));
    for (final template in MindTemplate.values) {
      final t = MindMap.template(template, page);
      bool fits() => t.nodes.every((n) => n.rect.left >= -0.1 && n.rect.right <= page.width + 0.1 && n.rect.top >= -0.1 && n.rect.bottom <= page.height + 0.1);
      expect(fits(), isTrue, reason: template.name);
      t.arrange(page);
      expect(fits(), isTrue, reason: '${template.name} angeordnet');
    }
    m.edges.first
      ..arrow = true
      ..back = true
      ..line = MindLine.elbow
      ..width = MindWidth.thin
      ..dash = MindDash.dotted;
    final back = MindMap.fromJson(m.toJson())!;
    expect(back.toJson(), m.toJson());
    m.remove(child.id);
    expect(m.edges, hasLength(4));

    final ink = Stroke(
      color: Colors.black,
      pressureEnabled: true,
      options: StrokeOptions(),
      pageIndex: 0,
      page: const HasSize(page),
      toolId: ToolId.fountainPen,
    )..points.addAll([PointVector(110, 110, 0.5), PointVector(130, 120, 0.5)]);
    const from = Rect.fromLTWH(100, 100, 100, 50), to = Rect.fromLTWH(300, 100, 200, 100);
    expect(MindMap.inkIn([ink], [from]), [ink]);
    expect(MindMap.inkIn([ink], [to]), isEmpty);
    final moved = MindMap.moved(ink, from, to);
    expect(Offset(moved.points.first.x, moved.points.first.y), const Offset(320, 120));
    expect(ink.points.first.x, 110);
  });

  testWidgets('Mindmap bedienen: wählen, Nachbar anlegen, ziehen, Text tippen', (tester) async {
    tester.view.physicalSize = const Size(900, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final page = EditorPage(width: 900, height: 1200);
    var changes = 0;
    final mind = MindController(record: (_, _, _, _, _) => changes++)..editing = true;
    mind.change(page, (m) => m.add(const Rect.fromLTWH(200, 300, 160, 80)));
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Column(children: [
      SizedBox(width: 900, height: 900, child: MindLayer(page: page, controller: mind)),
      Expanded(child: MindBar(controller: mind, currentPage: () => page)),
    ]))));
    await tester.tap(find.byKey(const Key('mind-node-1')));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(find.byKey(const Key('mind-add-right')));
    await tester.pumpAndSettle();
    expect(page.mind!.nodes, hasLength(2));
    expect(page.mind!.edges, hasLength(1));
    final before = page.mind!.node(2)!.rect;
    await tester.drag(find.byKey(const Key('mind-node-2')), const Offset(0, 200));
    await tester.pumpAndSettle();
    expect(page.mind!.node(2)!.rect.top, greaterThan(before.top + 100));
    await tester.tap(find.byKey(const Key('mind-edit-text')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('mind-text')), 'Ziel');
    await tester.tap(find.byKey(const Key('mind-text-ok')));
    await tester.pumpAndSettle();
    expect(page.mind!.node(2)!.text, 'Ziel');
    expect(changes, 4);

    // Verbinden bleibt an, bis das zweite Kästchen angetippt ist.
    await tester.tap(find.byKey(const Key('mind-connect')));
    await tester.pump();
    expect(mind.connecting, isTrue);
    await tester.tap(find.byKey(const Key('mind-node-1')));
    await tester.pump(const Duration(milliseconds: 500));
    expect(page.mind!.edges, isEmpty, reason: 'bestehende Verbindung wird getrennt');

    await tester.tap(find.byKey(const Key('mind-copy')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('mind-paste')));
    await tester.pumpAndSettle();
    expect(page.mind!.nodes, hasLength(3));
  });

  test('Mindmap: Handschrift wandert beim Anordnen und Kopieren mit', () {
    final page = EditorPage(width: 1000, height: 1400);
    final mind = MindController(record: (_, _, _, _, _) {})..editing = true;
    mind.change(page, (m) {
      final root = m.add(const Rect.fromLTWH(100, 100, 200, 100));
      final child = m.add(const Rect.fromLTWH(700, 900, 200, 100));
      m.edges.add(MindEdge(root.id, child.id));
    });
    Stroke ink() => Stroke(
      color: Colors.black,
      pressureEnabled: true,
      options: StrokeOptions(),
      pageIndex: 0,
      page: const HasSize(Size(1000, 1400)),
      toolId: ToolId.fountainPen,
    )..points.addAll([PointVector(720, 920, 0.5), PointVector(740, 940, 0.5)]);
    page.insertStroke(ink());
    Offset inNode() {
      final r = page.mind!.node(2)!.rect;
      return Offset(page.strokes.first.points.first.x - r.left, page.strokes.first.points.first.y - r.top);
    }

    mind.change(page, (m) => m.arrange(page.size));
    expect(page.mind!.node(2)!.rect.topLeft, isNot(const Offset(700, 900)));
    expect((inNode() - const Offset(20, 20)).distance, lessThan(0.01));

    mind.select(page, 2);
    mind.copy();
    mind.paste(page, 0);
    expect(page.strokes, hasLength(2));
    expect(page.mind!.nodes, hasLength(3));
  });

  test('Mindmap zieht als Ganzes mit Handschrift auf die nächste Seite', () {
    final first = EditorPage(width: 1000, height: 1400), second = EditorPage(width: 1000, height: 1400);
    HistoricMind? moved;
    final mind = MindController(record: (_, _, _, _, _) {})
      ..editing = true
      ..pages = (() => [first, second])
      ..onTransfer = (change) => moved = change;
    mind.change(first, (m) {
      final a = m.add(const Rect.fromLTWH(100, 100, 200, 100));
      final b = m.add(const Rect.fromLTWH(500, 400, 200, 100));
      m.edges.add(MindEdge(a.id, b.id));
    });
    first.insertStroke(Stroke(
      color: Colors.black,
      pressureEnabled: true,
      options: StrokeOptions(),
      pageIndex: 0,
      page: const HasSize(Size(1000, 1400)),
      toolId: ToolId.fountainPen,
    )..points.addAll([PointVector(520, 420, 0.5), PointVector(540, 440, 0.5)]));
    mind.select(first, 1);
    mind.toNeighbour(1);
    expect(first.mind!.nodes, isEmpty);
    expect(second.mind!.nodes, hasLength(2));
    expect(second.mind!.edges, hasLength(1));
    expect(first.strokes, isEmpty);
    expect(second.strokes.single.pageIndex, 1);
    expect(moved!.reverse().other!.added, isEmpty);
  });
}
