import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/pptx/pptx_export.dart';
import 'package:saber/data/pptx/pptx_import.dart';
import 'package:saber/data/pptx/pptx_model.dart';
import 'package:saber/data/pptx/pres_codec.dart';
import 'package:saber/data/pptx/pres_ops.dart';
import 'package:saber/data/pptx/pres_rich_text.dart';
import 'package:saber/pages/pptx/pres_editor_page.dart';

// Ein gültiges PNG mit 1 × 1 Bildpunkt.
final _png = base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8DwHwAFBQIAX8jx0gAAAABJRU5ErkJggg==');

PptxDeck _sample() {
  final image = Uint8List.fromList(_png);
  return PptxDeck(
    width: 960,
    height: 540,
    slides: [
      PptxSlide(
        background: 0xFFFFFFFF,
        notes: 'Erste Notiz\nzweite Zeile',
        shapes: [
          PresCodec.textBox(50, 30, 860, 80, size: 36, bold: true).copyWith(
            paras: const [
              PptxPara([PptxRun('Überschrift <A & B>', size: 36, bold: true, color: 0xFF1F4E99)], align: 1),
            ],
          ),
          PptxShape(
            kind: PptxKind.text,
            x: 50,
            y: 130,
            w: 400,
            h: 200,
            fill: 0xFFEEECE1,
            paras: const [
              PptxPara([PptxRun('Punkt', size: 24)], bullet: '•'),
              PptxPara([PptxRun('Nummer', size: 24, italic: true, underline: true)], bullet: '1.'),
            ],
          ),
          PptxShape(kind: PptxKind.image, x: 500, y: 130, w: 100, h: 100, image: image),
          PptxShape(
            kind: PptxKind.table,
            x: 50,
            y: 360,
            w: 400,
            h: 60,
            table: const PptxTable(
              [200, 200],
              [
                PptxRow(30, [
                  PptxCell([PptxPara([PptxRun('Zelle A')])]),
                  PptxCell([PptxPara([PptxRun('Zelle B')])], fill: 0xFFFFC000),
                ]),
              ],
            ),
          ),
        ],
      ),
      PptxSlide(background: 0xFF14213D, shapes: [PptxShape(kind: PptxKind.image, x: 0, y: 0, w: 960, h: 540, image: image)]),
    ],
  );
}

void main() {
  test('Eigenes Format: speichern und lesen, Bilder nur einmal', () {
    final text = PresCodec.encode(_sample());
    expect((jsonDecode(text) as Map)['media'], hasLength(1));
    final back = PresCodec.decode(text);
    expect(back.slides, hasLength(2));
    expect(back.slides.first.notes, 'Erste Notiz\nzweite Zeile');
    expect(back.slides.first.shapes[1].paras[1].bullet, '1.');
    expect(back.slides.first.shapes[3].table!.rows.first.cells[1].fill, 0xFFFFC000);
    expect(PresCodec.encode(back), text);
  });

  test('Neuere oder beschädigte Dateien werden nicht geöffnet', () {
    expect(() => PresCodec.decode('{"fpres":99}'), throwsA(isA<PptxException>()));
    expect(() => PresCodec.decode('kaputt'), throwsA(isA<PptxException>()));
  });

  test('pptx-Kopie lässt sich wieder einlesen', () {
    final bytes = PptxExport.build(_sample());
    final back = PptxImport.parse(bytes);
    expect(back.width, 960);
    expect(back.slides, hasLength(2));
    final first = back.slides.first;
    expect(first.title, 'Überschrift <A & B>');
    expect(first.notes, contains('zweite Zeile'));
    expect(first.shapes.map((s) => s.kind), [PptxKind.text, PptxKind.shape, PptxKind.image, PptxKind.table]);
    expect(first.shapes[1].paras.map((p) => p.bullet), ['•', '1.']);
    expect(back.slides[1].background, 0xFF14213D);
    // Zur Prüfung mit anderen Programmen (aus dem Protokoll zu entnehmen).
    // ignore: avoid_print
    print('PPTXSAMPLE:${base64Encode(bytes)}:ENDE');
  });

  void type(PresRichController c, String text, int cursor) => c.value = TextEditingValue(text: text, selection: TextSelection.collapsed(offset: cursor));

  test('Textfeld: Nummerierung zählt je Ebene, Ein- und Ausrücken', () {
    final c = PresRichController(const [PptxPara([PptxRun('eins')])]);
    c.changeLines(PresOps.toggleNumbers);
    type(c, 'eins\n', 5);
    type(c, 'eins\nzwei', 9);
    expect(c.toParas().map((p) => p.bullet), ['1.', '2.']);
    type(c, 'eins\nzwei\nunter', 15);
    c.indent(1);
    expect(c.toParas().map((p) => p.level), [0, 0, 1]);
    expect(c.toParas().map((p) => p.bullet), ['1.', '2.', '1.']);
    c.selection = const TextSelection(baseOffset: 0, extentOffset: 15);
    c.changeLines(PresOps.toggleBullets);
    expect(c.toParas().map((p) => p.bullet), ['•', '•', '•']);
    c.dispose();
  });

  test('Textfeld: Schrift gilt für die Markierung, Getipptes erbt sie', () {
    final c = PresRichController(const [PptxPara([PptxRun('Hallo Welt', size: 20)], align: 1)]);
    c.selection = const TextSelection(baseOffset: 6, extentOffset: 10);
    c.applyStyle((r) => r.copyWith(bold: true, size: 40));
    var runs = c.toParas().single.runs;
    expect(runs.map((r) => (r.text, r.bold, r.size)), [('Hallo ', false, 20.0), ('Welt', true, 40.0)]);
    type(c, 'Hallo Welten', 12);
    runs = c.toParas().single.runs;
    expect(runs.last.text, 'Welten');
    // Ohne Markierung gilt die Wahl erst für das nächste Getippte.
    c.applyStyle((r) => r.copyWith(italic: true));
    expect(c.toParas().single.runs.any((r) => r.italic), isFalse);
    type(c, 'Hallo Welten!', 13);
    expect(c.toParas().single.runs.last.italic, isTrue);
    expect(c.toParas().single.align, 1);
    // Zeile löschen und gleiche Zeichen nebeneinander.
    type(c, 'Hallo\nHallo Welten!', 6);
    expect(c.toParas().map((p) => p.text), ['Hallo', 'Hallo Welten!']);
    expect(c.toParas().last.runs[1].bold, isTrue);
    c.dispose();
  });

  test('Animationen und neue Übergänge: Format und .pptx-Kopie', () {
    const anims = ['appear', 'fade', 'fly', 'rise', 'zoom'];
    const transitions = ['cube', 'page', 'fallin', 'fallout'];
    final deck = PptxDeck(
      width: 960,
      height: 540,
      slides: [
        for (final t in transitions)
          PptxSlide(
            transition: t,
            shapes: [
              PresCodec.textBox(10, 10, 100, 40).copyWith(paras: const [PptxPara([PptxRun('fest')])]),
              for (final a in anims) PresCodec.textBox(10, 60, 100, 40).copyWith(anim: a, paras: [PptxPara([PptxRun(a)])]),
            ],
          ),
      ],
    );
    final text = PresCodec.encode(deck);
    expect(jsonDecode(text)['fpres'], 3);
    expect(PresCodec.decode(text).slides.first.shapes.map((s) => s.anim), ['', ...anims]);
    final back = PptxImport.parse(PptxExport.build(deck));
    expect(back.slides.map((s) => s.transition), transitions);
    expect(back.slides.first.shapes.map((s) => s.anim), ['', ...anims]);
  });

  test('Übergänge und Startnummer bleiben in Format und .pptx-Kopie', () {
    final deck = PptxDeck(
      width: 960,
      height: 540,
      slides: [
        for (final t in ['', 'fade', 'push', 'wipe'])
          PptxSlide(
            transition: t,
            shapes: [
              PresCodec.textBox(10, 10, 300, 100).copyWith(
                paras: const [
                  PptxPara([PptxRun('a')], bullet: '4.'),
                  PptxPara([PptxRun('b')], bullet: '5.'),
                ],
              ),
            ],
          ),
      ],
    );
    expect(PresCodec.decode(PresCodec.encode(deck)).slides.map((s) => s.transition), ['', 'fade', 'push', 'wipe']);
    final back = PptxImport.parse(PptxExport.build(deck));
    expect(back.slides.map((s) => s.transition), ['', 'fade', 'push', 'wipe']);
    expect(back.slides.first.shapes.single.paras.map((p) => p.bullet), ['4.', '5.']);
  });

  test('Masterfolie und Schriftart bleiben in Format und .pptx-Kopie', () {
    final deck = PptxDeck(
      width: 960,
      height: 540,
      master: PptxSlide(
        background: 0xFF14213D,
        shapes: [
          PresCodec.textBox(10, 500, 300, 30).copyWith(
            paras: const [
              PptxPara([PptxRun('Fusszeile', font: 'LiberationSerif')]),
            ],
          ),
        ],
      ),
      slides: [PptxSlide(shapes: const []), PptxSlide(background: 0xFFFFFFFF, shapes: const [])],
    );
    final text = PresCodec.encode(deck);
    expect((jsonDecode(text) as Map)['fpres'], 2);
    expect((jsonDecode(PresCodec.encode(_sample())) as Map)['fpres'], 1);
    final back = PresCodec.decode(text);
    expect(back.master!.shapes.single.paras.single.runs.single.font, 'LiberationSerif');
    expect(back.effective(back.slides[0]).background, 0xFF14213D);
    expect(back.effective(back.slides[1]).background, 0xFFFFFFFF);
    final office = PptxImport.parse(PptxExport.build(back));
    expect(office.slides.map((s) => s.background), [0xFF14213D, 0xFFFFFFFF]);
    final run = office.slides.first.shapes.single.paras.single.runs.single;
    expect(run.text, 'Fusszeile');
    expect(run.font, 'LiberationSerif');
  });

  group('Editor', () {
    late PptxDeck stored;
    var saves = 0;

    Future<void> pump(WidgetTester tester) async {
      stored = PresCodec.blank();
      saves = 0;
      // Jeder Test läuft in einer eigenen Zeitzone: die Speicher-Kette neu beginnen.
      PresEditorPage.lastSave = Future.value();
      await tester.pumpWidget(
        MaterialApp(
          home: PresEditorPage(
            path: '/Präsentationen/Test',
            load: (_) async => stored,
            save: (_, deck) async {
              stored = deck;
              saves++;
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    Future<void> autosave(WidgetTester tester) async {
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
    }

    testWidgets('Text eingeben wird von selbst gespeichert', (tester) async {
      await pump(tester);
      await tester.tap(find.byKey(const Key('pres-shape-0')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('pres-edit-text')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('pres-inline-text')), 'Jahresbericht');
      await autosave(tester);
      expect(saves, 1);
      expect(stored.slides.first.title, 'Jahresbericht');
      expect(stored.slides.first.shapes.first.paras.first.runs.first.size, 44);
    });

    testWidgets('Text auf der Folie: Markierung bekommt Fett, Rückgängig stellt her', (tester) async {
      await pump(tester);
      await tester.tap(find.byKey(const Key('pres-shape-0')));
      await tester.pumpAndSettle();
      // Zweites Antippen öffnet den Text an Ort und Stelle.
      await tester.tap(find.byKey(const Key('pres-shape-0')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('pres-inline-text')), findsOneWidget);
      await tester.enterText(find.byKey(const Key('pres-inline-text')), 'Ein Titel');
      final field = tester.widget<TextField>(find.byKey(const Key('pres-inline-text')));
      field.controller!.selection = const TextSelection(baseOffset: 4, extentOffset: 9);
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('pres-italic')));
      await tester.tap(find.byKey(const Key('pres-italic')));
      await autosave(tester);
      expect(stored.slides.first.shapes.first.paras.single.runs.map((r) => (r.text, r.italic)), [('Ein ', false), ('Titel', true)]);
      await tester.tap(find.byKey(const Key('pres-undo')));
      await autosave(tester);
      expect(find.byKey(const Key('pres-inline-text')), findsNothing);
      expect(stored.slides.first.title, isEmpty);
    });

    testWidgets('Folien anlegen, löschen und rückgängig', (tester) async {
      await pump(tester);
      await tester.tap(find.byKey(const Key('pres-add-slide')));
      await autosave(tester);
      expect(stored.slides, hasLength(2));
      await tester.tap(find.byKey(const Key('pres-slide-menu-1')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Folie löschen'));
      await autosave(tester);
      expect(stored.slides, hasLength(1));
      await tester.tap(find.byKey(const Key('pres-undo')));
      await autosave(tester);
      expect(stored.slides, hasLength(2));
    });

    testWidgets('Tabelle einfügen, Zeile ergänzen, Zelle beschriften', (tester) async {
      await pump(tester);
      await tester.ensureVisible(find.byKey(const Key('pres-add-table')));
      await tester.tap(find.byKey(const Key('pres-add-table')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('pres-table-create')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('pres-edit-table')));
      await tester.tap(find.byKey(const Key('pres-edit-table')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('pres-row-add')));
      await tester.tap(find.byKey(const Key('pres-col-add')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('pres-cell-0-0')), 'Kopf');
      await tester.tap(find.byKey(const Key('pres-table-ok')));
      await autosave(tester);
      final shape = stored.slides.first.shapes.last;
      expect(shape.table!.rows, hasLength(4));
      expect(shape.table!.colWidths, hasLength(4));
      expect(shape.w, closeTo(768, 0.01));
      expect(shape.h, 144);
      expect(shape.table!.rows.first.cells.first.paras.single.text, 'Kopf');
      expect(shape.table!.rows.first.cells.first.paras.single.runs.first.bold, isTrue);
    });

    testWidgets('Übergang für alle Folien', (tester) async {
      await pump(tester);
      await tester.tap(find.byKey(const Key('pres-add-slide')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('pres-transition')));
      await tester.tap(find.byKey(const Key('pres-transition')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Schieben'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('pres-transition')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Auf alle Folien anwenden'));
      await autosave(tester);
      expect(stored.slides.map((s) => s.transition), ['push', 'push']);
    });

    testWidgets('Folie mit dem Finger verschieben, lang drücken zeigt das Menü', (tester) async {
      await pump(tester);
      await tester.tap(find.byKey(const Key('pres-add-slide')));
      await autosave(tester);
      final second = stored.slides[1];
      final drag = await tester.startGesture(tester.getCenter(find.byKey(const Key('pres-thumb-1'))));
      await tester.pump(const Duration(milliseconds: 600));
      for (var i = 0; i < 10; i++) {
        await drag.moveBy(const Offset(0, -20));
        await tester.pump(const Duration(milliseconds: 50));
      }
      await drag.up();
      // Erst die Ablege-Bewegung zu Ende, dann die Wartezeit bis zum Speichern.
      await tester.pumpAndSettle();
      await autosave(tester);
      expect(identical(stored.slides.first, second), isTrue);

      final hold = await tester.startGesture(tester.getCenter(find.byKey(const Key('pres-thumb-0'))));
      await tester.pump(const Duration(milliseconds: 600));
      await hold.up();
      await tester.pumpAndSettle();
      expect(find.text('Duplizieren'), findsOneWidget);
    });

    testWidgets('Masterfolie anlegen und Schrift wählen', (tester) async {
      await pump(tester);
      await tester.ensureVisible(find.byKey(const Key('pres-master')));
      await tester.tap(find.byKey(const Key('pres-master')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('pres-add-text')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('pres-font')));
      await tester.tap(find.byKey(const Key('pres-font')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Liberation Serif (wie Times)'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('pres-master-done')));
      await autosave(tester);
      expect(stored.master!.shapes.single.paras.single.runs.single.font, 'LiberationSerif');
      expect(stored.slides.single.background, isNull);
      expect(stored.slides.single.shapes, hasLength(2));
    });

    testWidgets('Objekt löschen und Notizen schreiben', (tester) async {
      await pump(tester);
      await tester.tap(find.byKey(const Key('pres-shape-1')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('pres-shape-1')), warnIfMissed: false);
      await tester.pumpAndSettle();
      // Löschen beendet auch eine laufende Textbearbeitung.
      await tester.ensureVisible(find.byKey(const Key('pres-delete')));
      await tester.tap(find.byKey(const Key('pres-delete')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('pres-notes')), 'Begrüßung');
      await autosave(tester);
      expect(stored.slides.first.shapes, hasLength(1));
      expect(stored.slides.first.notes, 'Begrüßung');
    });
  });
}
