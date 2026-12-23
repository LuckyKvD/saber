import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/pptx/pptx_export.dart';
import 'package:saber/data/pptx/pptx_import.dart';
import 'package:saber/data/pptx/pptx_model.dart';
import 'package:saber/data/pptx/pres_codec.dart';
import 'package:saber/data/pptx/pres_ops.dart';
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

  test('Nummerierung zählt je Ebene, Einrückung über Leerzeichen', () {
    var paras = PresOps.applyText(const [], 'eins\nzwei\ndrei');
    paras = PresOps.toggleNumbers(paras);
    expect(paras.map((p) => p.bullet), ['1.', '2.', '3.']);
    paras = PresOps.applyText(paras, 'eins\n  unter\nzwei\ndrei');
    expect(paras.map((p) => p.level), [0, 1, 0, 0]);
    expect(paras.map((p) => p.bullet), ['1.', '1.', '2.', '3.']);
    expect(PresOps.editText(paras), 'eins\n  unter\nzwei\ndrei');
    expect(PresOps.toggleBullets(paras).map((p) => p.bullet), ['•', '•', '•', '•']);
    expect(PresOps.toggleNumbers(paras).map((p) => p.bullet), [null, null, null, null]);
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
      await tester.enterText(find.byKey(const Key('pres-text-field')), 'Jahresbericht');
      await tester.tap(find.byKey(const Key('pres-text-ok')));
      await autosave(tester);
      expect(saves, 1);
      expect(stored.slides.first.title, 'Jahresbericht');
      expect(stored.slides.first.shapes.first.paras.first.runs.first.size, 44);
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

    testWidgets('Objekt löschen und Notizen schreiben', (tester) async {
      await pump(tester);
      await tester.tap(find.byKey(const Key('pres-shape-1')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('pres-shape-1')), warnIfMissed: false);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Abbrechen'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('pres-delete')));
      await tester.tap(find.byKey(const Key('pres-delete')));
      await tester.enterText(find.byKey(const Key('pres-notes')), 'Begrüßung');
      await autosave(tester);
      expect(stored.slides.first.shapes, hasLength(1));
      expect(stored.slides.first.notes, 'Begrüßung');
    });
  });
}
