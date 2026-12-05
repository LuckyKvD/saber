import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_localizations/flutter_localizations.dart' as fl;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/canvas/_asset_cache.dart';
import 'package:saber/components/canvas/diary_photo_layer.dart';
import 'package:saber/components/canvas/image/editor_image.dart';
import 'package:saber/data/diary_media.dart';
import 'package:saber/data/voice_notes.dart';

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

  group('Medien in der Leiste', () {
    final vid = DiaryMedia.video(File('/nicht/da.mp4'), DateTime(2026, 12, 5, 12, 30));
    final aud = DiaryMedia.voice(
      VoiceNote(path: '/Sprachnotizen/x.m4a', time: DateTime(2026, 12, 5, 18, 5), title: 'Schnellaufnahme', note: ''),
    );

    Future<void> pump(
      WidgetTester t, {
      List<EditorImage> images = const [],
      bool readOnly = false,
      void Function(DiaryMedia)? open,
      void Function(DiaryMedia)? del,
      void Function(int, int)? reorder,
    }) async {
      await t.pumpWidget(
        MaterialApp(
          localizationsDelegates: [fl.GlobalMaterialLocalizations.delegate, fl.GlobalWidgetsLocalizations.delegate],
          home: Scaffold(
            body: DiaryPhotoLayer(
              images: images,
              readOnly: readOnly,
              onDelete: (_) {},
              onReorder: reorder,
              media: [vid, aud],
              onOpenMedia: open,
              onDeleteMedia: del,
              child: const SizedBox.expand(),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
    }

    testWidgets('Video und Sprachnotiz stehen mit Uhrzeit in der Leiste, auch ohne Fotos', (t) async {
      await pump(t);
      expect(find.text('12:30'), findsOneWidget);
      expect(find.text('18:05'), findsOneWidget);
    });

    testWidgets('Antippen öffnet das Medium', (t) async {
      final opened = <DiaryMedia>[];
      await pump(t, open: opened.add);
      await t.tap(find.text('12:30'));
      await t.tap(find.text('18:05'));
      expect(opened, [vid, aud]);
    });

    testWidgets('Löschen fragt nach und löscht erst nach Bestätigung', (t) async {
      final deleted = <DiaryMedia>[];
      await pump(t, del: deleted.add);
      await t.tap(find.byKey(Key('diary-media-delete-v-${vid.time.millisecondsSinceEpoch}')));
      await t.pumpAndSettle();
      expect(find.text('Video löschen?'), findsOneWidget);
      await t.tap(find.text('Abbrechen'));
      await t.pumpAndSettle();
      expect(deleted, isEmpty);

      await t.tap(find.byKey(Key('diary-media-delete-s-${aud.time.millisecondsSinceEpoch}')));
      await t.pumpAndSettle();
      expect(find.text('Sprachnotiz löschen?'), findsOneWidget);
      await t.tap(find.text('Löschen'));
      await t.pumpAndSettle();
      expect(deleted, [aud]);
    });

    testWidgets('schreibgeschützt: kein Löschknopf', (t) async {
      await pump(t, readOnly: true, del: (_) {});
      expect(find.byIcon(Icons.close), findsNothing);
    });

    testWidgets('Fotos lassen sich nicht hinter die Medien ziehen', (t) async {
      final a = StripImage(1), b = StripImage(2);
      (int, int)? moved;
      await pump(t, images: [a, b], reorder: (o, n) => moved = (o, n));
      final g = await t.startGesture(t.getCenter(find.byKey(const ValueKey('diary-strip-1'))));
      await t.pump(const Duration(milliseconds: 700));
      for (var i = 0; i < 20; i++) {
        await g.moveBy(const Offset(20, 0));
        await t.pump(const Duration(milliseconds: 16));
      }
      await g.up();
      await t.pumpAndSettle();
      if (moved != null) expect(moved!.$2, lessThan(2), reason: 'Foto darf nicht hinter die Videos rutschen');
    });
  });
}
