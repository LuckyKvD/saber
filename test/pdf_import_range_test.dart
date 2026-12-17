import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/pdf_import_range.dart';

void main() {
  test('Bereich: Vorschlag und Begrenzung', () {
    expect(PdfImportRange.suggest(150).to, 150);
    expect(PdfImportRange.suggest(5000).from, 1);
    expect(PdfImportRange.suggest(5000).to, PdfImportRange.askAbove);
    final c = PdfImportRange.clamp(5000, 0, 99999)!;
    expect((c.from, c.to, c.count), (1, 5000, 5000));
    final t = PdfImportRange.clamp(300, 250, 100)!; // vertauscht
    expect((t.from, t.to, t.count), (100, 250, 151));
    expect(PdfImportRange.clamp(300, null, null)!.count, 300);
    expect(PdfImportRange.clamp(0, 1, 1), isNull);
  });

  testWidgets('Bereichsfrage: Eingabe ergibt den gewählten Bereich', (tester) async {
    PdfImportRange? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            key: const Key('open'),
            onPressed: () async => result = await askPdfImportRange(context, 5000),
            child: const Text('x'),
          ),
        ),
      ),
    );
    await tester.tap(find.byKey(const Key('open')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('pdf-range-from')), '201');
    await tester.enterText(find.byKey(const Key('pdf-range-to')), '400');
    await tester.tap(find.byKey(const Key('pdf-range-ok')));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect((result!.from, result!.to), (201, 400));
  });
}
