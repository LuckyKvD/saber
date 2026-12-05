import 'package:flutter/foundation.dart';
import 'package:flutter_localizations/flutter_localizations.dart' as fl;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/canvas/_asset_cache.dart';
import 'package:saber/components/canvas/diary_photo_layer.dart';
import 'package:saber/components/canvas/image/editor_image.dart';

// ignore: missing_override_of_must_be_overridden
class StripImage extends PngEditorImage {
  static final _assetCache = AssetCache();

  StripImage(int imageId, {bool strip = true})
    : super(
        id: imageId,
        extension: '.png',
        imageProvider: MemoryImage(Uint8List(0)),
        pageIndex: 0,
        pageSize: const Size(400, 400),
        onMoveImage: null,
        onDeleteImage: null,
        onMiscChange: null,
        assetCache: _assetCache,
        dstRect: const Rect.fromLTWH(0, 0, 10, 10),
      ) {
    inStrip = strip;
  }
}

void main() {
  group('Foto-Leiste umsortieren', () {
    test('IDs wandern mit der Reihenfolge, bleiben eindeutig', () {
      final a = StripImage(3), b = StripImage(5), c = StripImage(9);
      EditorImage.reorderStrip([a, b, c], 2, 0);
      final sorted = [a, b, c]..sort((x, y) => x.id.compareTo(y.id));
      expect(sorted, [c, a, b]);
      expect({a.id, b.id, c.id}, {3, 5, 9});
    });

    test('Bilder außerhalb der Leiste bleiben unberührt', () {
      final a = StripImage(1), x = StripImage(2, strip: false), b = StripImage(3);
      EditorImage.reorderStrip([a, x, b], 0, 1);
      expect(x.id, 2);
      expect(b.id < a.id, isTrue);
    });

    test('ungültige Indizes ändern nichts', () {
      final a = StripImage(1), b = StripImage(2);
      EditorImage.reorderStrip([a, b], 0, 5);
      EditorImage.reorderStrip([a, b], -1, 0);
      expect([a.id, b.id], [1, 2]);
    });
  });

  testWidgets('Halten und Ziehen sortiert die Leiste um', (t) async {
    final a = StripImage(1), b = StripImage(2), c = StripImage(3);
    (int, int)? moved;
    await t.pumpWidget(
      MaterialApp(
        home: Localizations(
          locale: const Locale('en'),
          delegates: [fl.GlobalMaterialLocalizations.delegate, fl.GlobalWidgetsLocalizations.delegate],
          child: Scaffold(
          body: DiaryPhotoLayer(
            images: [a, b, c],
            onDelete: (_) {},
            onReorder: (o, n) => moved = (o, n),
            child: const SizedBox.expand(),
          ),
        )),
      ),
    );
    await t.pumpAndSettle();
    final g = await t.startGesture(t.getCenter(find.byKey(const ValueKey('diary-strip-1'))));
    await t.pump(const Duration(milliseconds: 700));
    for (var i = 0; i < 12; i++) {
      await g.moveBy(const Offset(20, 0));
      await t.pump(const Duration(milliseconds: 16));
    }
    await g.up();
    await t.pumpAndSettle();
    expect(moved, isNotNull, reason: 'onReorder wurde nicht aufgerufen');
    expect(moved!.$1, 0);
    expect(moved!.$2, greaterThan(0));
  });

  testWidgets('schreibgeschützt: kein Umsortieren', (t) async {
    final a = StripImage(1), b = StripImage(2);
    var called = false;
    await t.pumpWidget(
      MaterialApp(
        home: Localizations(
          locale: const Locale('en'),
          delegates: [fl.GlobalMaterialLocalizations.delegate, fl.GlobalWidgetsLocalizations.delegate],
          child: Scaffold(
          body: DiaryPhotoLayer(
            images: [a, b],
            readOnly: true,
            onDelete: (_) {},
            onReorder: (_, _) => called = true,
            child: const SizedBox.expand(),
          ),
        )),
      ),
    );
    await t.pumpAndSettle();
    final g = await t.startGesture(t.getCenter(find.byKey(const ValueKey('diary-strip-1'))));
    await t.pump(const Duration(milliseconds: 700));
    await g.moveBy(const Offset(200, 0));
    await g.up();
    await t.pumpAndSettle();
    expect(called, isFalse);
  });
}
