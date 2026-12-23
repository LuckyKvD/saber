import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/pdf_print.dart';

void main() {
  test('Seitenangabe wird gelesen', () {
    expect(PdfPrint.parseRange('1-3, 5', 10), [0, 1, 2, 4]);
    expect(PdfPrint.parseRange('8-', 10), [7, 8, 9]);
    expect(PdfPrint.parseRange('-2', 10), [0, 1]);
    expect(PdfPrint.parseRange('3,3,1', 10), [0, 2]);
    expect(PdfPrint.parseRange(' 4 ', 10), [3]);
  });

  test('Unbrauchbare Seitenangaben werden abgelehnt', () {
    expect(PdfPrint.parseRange('', 10), isNull);
    expect(PdfPrint.parseRange('0', 10), isNull);
    expect(PdfPrint.parseRange('11', 10), isNull);
    expect(PdfPrint.parseRange('5-3', 10), isNull);
    expect(PdfPrint.parseRange('a', 10), isNull);
    expect(PdfPrint.parseRange('1-2-3', 10), isNull);
  });

  testWidgets('Seitenfrage: Bereich und zwei je Blatt', (tester) async {
    PageChoice? got;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(onPressed: () async => got = await PdfPrint.askPages(context, total: 10, action: 'Drucken'), child: const Text('los')),
        ),
      ),
    );
    await tester.tap(find.text('los'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('pages-range')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('pages-field')), '8-');
    await tester.tap(find.byKey(const Key('pages-two-up')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('pages-ok')));
    await tester.pumpAndSettle();
    expect(got!.pages, [7, 8, 9]);
    expect(got!.twoUp, isTrue);
  });
}
