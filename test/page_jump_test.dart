import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/canvas/canvas_preview.dart';
import 'package:saber/components/page_jump.dart';
import 'package:saber/components/toolbar/page_overview.dart';
import 'package:saber/data/editor/editor_core_info.dart';
import 'package:saber/data/editor/page.dart';
import 'package:saber/data/flavor_config.dart';

void main() {
  setUpAll(FlavorConfig.setupFromEnvironment);

  test('Seitensprung: Eingabe wird auf 1 bis N begrenzt, Index ist 0-basiert', () {
    expect(PageJump.parse('1', 480), 0);
    expect(PageJump.parse(' 240 ', 480), 239);
    expect(PageJump.parse('9999', 480), 479);
    expect(PageJump.parse('0', 480), 0);
    expect(PageJump.parse('-5', 480), 0);
    expect(PageJump.parse('', 480), isNull);
    expect(PageJump.parse('abc', 480), isNull);
    expect(PageJump.parse('3', 0), isNull);
  });

  testWidgets('Sprung-Fenster liefert den Seitenindex', (tester) async {
    int? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            key: const Key('open'),
            onPressed: () async => result = await askPageJump(context, total: 480, current: 0),
            child: const Text('x'),
          ),
        ),
      ),
    );
    await tester.tap(find.byKey(const Key('open')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('page-jump-field')), '123');
    await tester.tap(find.byKey(const Key('page-jump-ok')));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(result, 122);
  });

  testWidgets('Seitenübersicht baut bei 480 Seiten nur die sichtbaren Kacheln', (tester) async {
    final info = EditorCoreInfo(filePath: '/x.sbn2');
    info.pages
      ..clear()
      ..addAll([for (var i = 0; i < 480; i++) EditorPage(size: EditorPage.defaultSize)]);
    await tester.binding.setSurfaceSize(const Size(1000, 1400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        home: PageOverview(
          coreInfo: info,
          currentPageIndex: 0,
          scrollToPage: (_) {},
          insertPageAfter: (_) {},
          duplicatePage: (_) {},
          deletePage: (_) {},
          reorderPage: (_, _) {},
          redrawAndSave: () {},
          onTransfer: (_, _) async => false,
          exportPdf: (_) async {},
          showToc: () {},
        ),
      ),
    );
    await tester.pump();
    expect(tester.takeException(), isNull);
    final built = find.byType(CanvasPreview).evaluate().length;
    expect(built, greaterThan(0));
    expect(built, lessThan(60));
  });
}
