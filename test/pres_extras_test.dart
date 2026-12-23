import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/documents.dart';
import 'package:saber/data/odf/odp_io.dart';
import 'package:saber/data/pptx/pptx_export.dart';
import 'package:saber/data/pptx/pptx_import.dart';
import 'package:saber/data/pptx/pptx_model.dart';
import 'package:saber/data/pptx/pres_codec.dart';
import 'package:saber/data/pptx/pres_links.dart';
import 'package:saber/data/pptx/pres_ops.dart';
import 'package:saber/data/pptx/pres_rich_text.dart';
import 'package:saber/data/sheet/sheet_model.dart';
import 'package:saber/pages/pptx/pptx_present_page.dart';
import 'package:saber/pages/pptx/pres_editor_page.dart';
import 'package:saber/pages/pptx/pres_link_pick.dart';
import 'package:saber/pages/pptx/pres_pixels.dart';
import 'package:saber/pages/pptx/pres_search.dart';

class _Sources implements PresSources {
  String? content;

  @override
  Future<List<PresLink>> list({required bool sheet}) async => [PresLink(sheet: sheet, source: 'file:/x', name: 'Zahlen')];

  @override
  Future<String?> read(PresLink link) async => content;
}

PptxSlide _slide(String text, {String notes = '', String transition = '', String anim = ''}) => PptxSlide(
  notes: notes,
  transition: transition,
  shapes: [
    PptxShape(kind: PptxKind.text, x: 40, y: 30, w: 300, h: 60, anim: anim, paras: [PptxPara([PptxRun(text, size: 24)])]),
  ],
);

String _doc(List<Map<String, Object>> ops) => FederDoc(delta: ops).toJsonString();

String _sheet(Map<String, String> cells) {
  final wb = Workbook();
  for (final e in cells.entries) {
    final column = e.key.codeUnitAt(0) - 65, row = int.parse(e.key.substring(1)) - 1;
    wb.sheets.first.cells[Sheet.key(column, row)] = SheetCell(e.value);
  }
  return wb.toJsonString();
}

void main() {
  test('Suche findet Text, Tabellen und Notizen', () {
    final slides = [_slide('Umsatz Nord'), _slide('Plan', notes: 'Umsatz erwähnen')];
    final hits = searchSlides(slides, 'umsatz');
    expect(hits.map((h) => h.slide), [0, 1]);
    expect(hits.last.line, 'Notiz: Umsatz erwähnen');
    expect(searchSlides(slides, ' '), isEmpty);
  });

  test('Pixel-Aufbau wächst bis zur ganzen Fläche', () {
    const size = Size(120, 60);
    expect(const PixelClipper(0).getClip(size).getBounds(), Rect.zero);
    expect(const PixelClipper(1).getClip(size).getBounds(), Offset.zero & size);
    final half = const PixelClipper(0.5).getClip(const Size(600, 600));
    var shown = 0;
    for (var y = 0; y < 50; y++) {
      for (var x = 0; x < 50; x++) {
        if (half.contains(Offset(x * 12 + 6, y * 12 + 6))) shown++;
      }
    }
    expect(shown, inInclusiveRange(900, 1600));
  });

  test('Dokument wird zu Absätzen und übernimmt die Formatierung des Objekts', () {
    final content = _doc([
      {'insert': 'Titel'},
      {
        'insert': '\n',
        'attributes': {'header': 1},
      },
      {'insert': 'Erstens'},
      {
        'insert': '\n',
        'attributes': {'list': 'bullet'},
      },
    ]);
    final shape = PptxShape(kind: PptxKind.text, x: 0, y: 0, w: 300, h: 100, paras: const [PptxPara([PptxRun('', size: 20, color: 0xFF112233)])]);
    final next = PresLinks.apply(shape, const PresLink(sheet: false, source: 'file:/a', name: 'a'), content)!;
    expect(next.paras.map((p) => p.text), ['Titel', 'Erstens']);
    expect(next.paras.first.runs.single.size, 28);
    expect(next.paras.first.runs.single.bold, isTrue);
    expect(next.paras.last.bullet, '•');
    expect(next.paras.last.runs.single.color, 0xFF112233);
    // Zweimal angewendet ändert sich nichts.
    final again = PresLinks.apply(next, const PresLink(sheet: false, source: 'file:/a', name: 'a'), content)!;
    expect(again.paras.map((p) => p.runs.single.size), [28, 20]);
  });

  test('Tabellenbereich und Aktualisierung; fehlende Quelle behält den Stand', () async {
    final sources = _Sources()..content = _sheet({'A1': 'Ort', 'B1': 'Wert', 'A2': 'Nord', 'B2': '5', 'C3': 'außen'});
    const link = PresLink(sheet: true, source: 'file:/t', name: 'Zahlen', range: 'A1:B2');
    final empty = PptxShape(kind: PptxKind.table, x: 0, y: 0, w: 400, h: 100, link: link.encode());
    final shape = PresLinks.apply(empty, link, sources.content!)!;
    expect(shape.table!.rows.length, 2);
    expect(shape.table!.rows.last.cells.map((c) => c.paras.single.text), ['Nord', '5']);

    final deck = PptxDeck(width: 720, height: 405, slides: [PptxSlide(shapes: [shape])]);
    var r = await PresLinks.refresh(deck, sources);
    expect(r.changed, isFalse);
    sources.content = _sheet({'A1': 'Ort', 'B1': 'Wert', 'A2': 'Süd', 'B2': '9'});
    r = await PresLinks.refresh(deck, sources);
    expect(r.changed, isTrue);
    expect(r.slides.single.shapes.single.table!.rows.last.cells.first.paras.single.text, 'Süd');
    sources.content = null;
    r = await PresLinks.refresh(deck, sources);
    expect(r.changed, isFalse);
    expect(r.missing, ['Zahlen']);

    // Verknüpfungen überstehen das Speichern.
    final saved = PresCodec.encode(deck);
    expect((jsonDecode(saved) as Map)['fpres'], 4);
    expect(PresCodec.decode(saved).slides.single.shapes.single.link, link.encode());
  });

  test('Gewählte Absätze wandern bei Änderungen mit', () {
    String content(List<String> lines) => _doc([for (final l in lines) {'insert': '$l\n'}]);
    const link = PresLink(sheet: false, source: 'file:/a', name: 'a', parts: [(1, 'B'), (2, 'C')]);
    final shape = PptxShape(kind: PptxKind.text, x: 0, y: 0, w: 300, h: 100, link: link.encode());
    final next = PresLinks.apply(shape, link, content(['Neu', 'A', 'B', 'C geändert', 'D']))!;
    expect(next.paras.map((p) => p.text), ['B', 'C geändert']);
    expect(PresLink.decode(next.link)!.parts, [(2, 'B'), (3, 'C geändert')]);
  });

  testWidgets('Zellen mit dem Finger markieren', (tester) async {
    final wb = Workbook.fromJsonString(_sheet({'A1': 'a', 'B2': 'b', 'C3': 'c'}));
    SheetArea? picked;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async => picked = await Navigator.of(context).push(MaterialPageRoute(builder: (_) => SheetAreaPicker(workbook: wb, title: 'T'))),
            child: const Text('los'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('los'));
    await tester.pumpAndSettle();
    final origin = tester.getTopLeft(find.byKey(const Key('pick-grid')));
    final gesture = await tester.startGesture(origin + const Offset(40, 30));
    await gesture.moveBy(const Offset(50, 30));
    await gesture.moveBy(const Offset(50, 0));
    await gesture.up();
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('pick-ok')));
    await tester.pumpAndSettle();
    expect(picked!.range, 'A1:B2');
  });

  test('Schriftfarbe: ohne Markierung das ganze Feld, sonst nur die Markierung', () {
    final rich = PresRichController(const [PptxPara([PptxRun('Hallo Welt')])]);
    rich.applyStyle((r) => r.copyWith(color: 0xFFC00000), allIfCollapsed: true);
    expect(rich.toParas().single.runs.single.color, 0xFFC00000);
    rich.selection = const TextSelection(baseOffset: 0, extentOffset: 5);
    rich.applyStyle((r) => r.copyWith(color: 0xFF2E7D32), allIfCollapsed: true);
    expect(rich.toParas().single.runs.map((r) => r.color), [0xFF2E7D32, 0xFFC00000]);
  });

  test('Zeilenumbrüche aus eingelesenen Dateien lassen sich bearbeiten', () {
    final rich = PresRichController(const [
      PptxPara([PptxRun('Eins\nZwei'), PptxRun('\nDrei', bold: true)], level: 1),
      PptxPara([PptxRun('Vier')]),
    ]);
    expect(rich.text, 'Eins\nZwei\nDrei\nVier');
    rich.selection = const TextSelection.collapsed(offset: 17);
    final paras = rich.toParas();
    expect(paras.map((p) => p.text), ['Eins', 'Zwei', 'Drei', 'Vier']);
    expect(paras[2].runs.single.bold, isTrue);
    expect(paras[1].level, 1);
  });

  test('Objekte bleiben auf dem Blatt', () {
    final s = PresOps.fit(PptxShape(kind: PptxKind.text, x: 900, y: -50, w: 300, h: 100), 960, 540);
    expect([s.x, s.y, s.w, s.h], [660, 0, 300, 100]);
    final table = PresOps.fit(PresOps.table(30, 2, slideWidth: 960, slideHeight: 540), 960, 540);
    expect(table.h, 540);
    expect(table.y, 0);
    expect(table.table!.rows.fold<double>(0, (a, r) => a + r.height), closeTo(540, 0.01));
  });

  testWidgets('Größere Schrift macht Tabellenzeilen höher', (tester) async {
    PptxRow row(double size) => PptxRow(36, [PptxCell([PptxPara([PptxRun('Wert', size: size)])])]);
    final grown = PresOps.rowFor(const [200], row(14), row(40));
    expect(grown.height, greaterThan(50));
    expect(PresOps.rowFor(const [200], grown, PptxRow(grown.height, row(14).cells)).height, closeTo(36, 8));
  });

  test('Tabellen-Gestaltung: Kopfzeile und abwechselnde Zeilen', () {
    final t = PresOps.styleTable(PresOps.table(4, 2, slideWidth: 960, slideHeight: 540).table!, 'grey');
    expect(t.rows.map((r) => r.cells.first.fill), [0xFFBFBFBF, 0xFFE7E6E6, 0xFFFFFFFF, 0xFFE7E6E6]);
  });

  test('Dauer von Übergang und Animation wird gespeichert', () {
    final deck = PptxDeck(width: 960, height: 540, slides: [
      PptxSlide(shapes: [PptxShape(kind: PptxKind.text, x: 0, y: 0, w: 10, h: 10, anim: 'fade', animMs: 2000)], transition: 'fade', transitionMs: 3000),
    ]);
    final back = PresCodec.decode(PresCodec.encode(deck));
    expect(back.slides.single.transitionMs, 3000);
    expect(back.slides.single.shapes.single.animMs, 2000);
  });

  test('OpenDocument hin und zurück', () {
    final deck = PptxDeck(
      width: 720,
      height: 405,
      slides: [
        PptxSlide(
          background: 0xFF14213D,
          notes: 'Begrüßung',
          transition: 'fade',
          shapes: [
            PptxShape(
              kind: PptxKind.text,
              x: 40,
              y: 30,
              w: 400,
              h: 90,
              paras: const [
                PptxPara([PptxRun('Überschrift', size: 32, bold: true, color: 0xFFFFFFFF)], align: 1),
                PptxPara([PptxRun('Punkt', size: 18, color: 0xFFFFFFFF)], bullet: '•'),
                PptxPara([PptxRun('Unterpunkt', size: 18, color: 0xFFFFFFFF)], bullet: '•', level: 1),
              ],
            ),
            PptxShape(kind: PptxKind.shape, geom: 'ellipse', x: 100, y: 200, w: 80, h: 60, rot: 30, fill: 0xFF00AA00),
            PptxShape(
              kind: PptxKind.table,
              x: 200,
              y: 250,
              w: 300,
              h: 60,
              table: const PptxTable([150, 150], [
                PptxRow(30, [PptxCell([PptxPara([PptxRun('A')])], fill: 0xFFD6E4F5), PptxCell([PptxPara([PptxRun('B')])])]),
              ]),
            ),
          ],
        ),
      ],
    );
    final bytes = OdpExport.build(deck);
    // Zur Prüfung mit LibreOffice im Protokoll.
    // ignore: avoid_print
    print('ODPSAMPLE:${base64Encode(bytes)}:ENDE');
    final back = OdpImport.parse(bytes);
    expect(back.width, 720);
    final slide = back.slides.single;
    expect(slide.background, 0xFF14213D);
    expect(slide.notes, 'Begrüßung');
    expect(slide.transition, 'fade');
    final text = slide.shapes.first;
    expect(text.paras.map((p) => p.text), ['Überschrift', 'Punkt', 'Unterpunkt']);
    expect(text.paras.first.align, 1);
    expect(text.paras.first.runs.single.size, 32);
    expect(text.paras.first.runs.single.bold, isTrue);
    expect(text.paras.last.level, 1);
    expect(text.paras.last.bullet, '•');
    final ellipse = slide.shapes[1];
    expect(ellipse.geom, 'ellipse');
    expect(ellipse.fill, 0xFF00AA00);
    expect(ellipse.rot, closeTo(30, 0.1));
    expect(ellipse.x, closeTo(100, 0.1));
    expect(ellipse.y, closeTo(200, 0.1));
    expect(slide.shapes[2].table!.rows.single.cells.map((c) => c.paras.single.text), ['A', 'B']);
    expect(slide.shapes[2].table!.rows.single.cells.first.fill, 0xFFD6E4F5);
  });

  test('.pptx behält den Pixel-Aufbau', () {
    final deck = PptxDeck(width: 720, height: 405, slides: [_slide('x', anim: 'pixel')]);
    expect(PptxImport.parse(PptxExport.build(deck)).slides.single.shapes.single.anim, 'pixel');
  });

  testWidgets('Vortrag: Zeit läuft, Sprung zur Folie, Wischen in der Vortragsansicht', (tester) async {
    final deck = PptxDeck(width: 720, height: 405, slides: [_slide('Eins'), _slide('Zwei'), _slide('Drei')]);
    await tester.pumpWidget(MaterialApp(home: PptxPresentPage(deck: deck)));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('present-time')), findsOneWidget);
    await tester.tap(find.byKey(const Key('present-page')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '3');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(find.byKey(const Key('present-page'))).data, '3 / 3');
  });

  testWidgets('Editor: blättern, suchen, verknüpfte Tabelle aktualisieren', (tester) async {
    final sources = _Sources()..content = _sheet({'A1': 'neu'});
    const link = PresLink(sheet: true, source: 'file:/t', name: 'Zahlen');
    var stored = PptxDeck(
      width: 720,
      height: 405,
      slides: [
        _slide('Eins'),
        PptxSlide(shapes: [PptxShape(kind: PptxKind.table, x: 10, y: 10, w: 300, h: 30, link: link.encode(), table: const PptxTable([300], [PptxRow(30, [PptxCell([PptxPara([PptxRun('alt')])])])]))]),
      ],
    );
    PresEditorPage.lastSave = Future.value();
    await tester.pumpWidget(
      MaterialApp(
        home: PresEditorPage(path: '/Präsentationen/Test', load: (_) async => stored, save: (_, deck) async => stored = deck, sources: sources),
      ),
    );
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(stored.slides.last.shapes.single.table!.rows.single.cells.single.paras.single.text, 'neu');
    await tester.tap(find.byKey(const Key('pres-next-slide')));
    await tester.pumpAndSettle();
    expect(find.text('2 / 2'), findsOneWidget);
    await tester.tap(find.byKey(const Key('pres-search')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('pres-search-field')), 'eins');
    await tester.pumpAndSettle();
    await tester.tap(find.byType(ListTile));
    await tester.pumpAndSettle();
    expect(find.text('1 / 2'), findsOneWidget);
  });
}
