import 'package:flutter/services.dart';
import 'package:flutter_quill/flutter_quill.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/pages/document/doc_find_bar.dart';

void main() {
  testWidgets('Dokument-Suche: zählen, weiterspringen, ersetzen, alle ersetzen', (tester) async {
    final c = QuillController(document: Document()..insert(0, 'Das Haus und das haus am Hausweg. Grüße'), selection: const TextSelection.collapsed(offset: 0));
    var edited = 0;
    var closed = false;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: DocFindBar(controller: c, onClose: () => closed = true, onEdited: () => edited++))));
    await tester.enterText(find.byKey(const Key('doc-find-field')), 'haus');
    await tester.pump();
    expect(find.text('1/3'), findsOneWidget);
    expect(c.selection.start, 4);
    expect(c.selection.end, 8);
    await tester.tap(find.byKey(const Key('doc-find-next')));
    await tester.pump();
    expect(find.text('2/3'), findsOneWidget);
    expect(c.selection.start, 17);

    await tester.tap(find.byKey(const Key('doc-find-toggle-replace')));
    await tester.pump();
    await tester.enterText(find.byKey(const Key('doc-replace-field')), 'Heim');
    await tester.tap(find.byKey(const Key('doc-replace-one')));
    await tester.pump();
    expect(c.document.toPlainText(), startsWith('Das Haus und das Heim am Hausweg.'));
    expect(edited, 1);

    await tester.tap(find.byKey(const Key('doc-replace-all')));
    await tester.pump();
    expect(c.document.toPlainText(), startsWith('Das Heim und das Heim am Heimweg.'));
    expect(find.text('0'), findsOneWidget);

    // Umlaut-Schreibweise
    await tester.enterText(find.byKey(const Key('doc-find-field')), 'gruesse');
    await tester.pump();
    expect(find.text('1/1'), findsOneWidget);

    await tester.tap(find.byKey(const Key('doc-find-close')));
    expect(closed, isTrue);
  });
}
