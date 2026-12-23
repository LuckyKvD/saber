import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/second_screen/screen_mirror.dart';
import 'package:saber/data/pptx/second_screen.dart';

void main() {
  var picture = 1;
  final shown = <int>[];
  var closed = 0;
  var usable = true;

  setUp(() {
    picture = 1;
    shown.clear();
    closed = 0;
    usable = true;
    ScreenMirror.debugCapture = () async => (Uint8List.fromList([picture, 0, 0, 255]), 1, 1);
  });
  tearDown(() => ScreenMirror.debugCapture = null);

  Future<ScreenMirror> pump(WidgetTester tester) async {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SecondScreen.channel, (call) async {
      switch (call.method) {
        case 'displays':
          return [
            {'name': 'Fernseher', 'width': 1920, 'height': 1080, 'own': false, 'usable': usable},
          ];
        case 'showRaw':
          shown.add(((call.arguments as Map)['image'] as Uint8List).first);
          return true;
        case 'close':
          closed++;
      }
      return null;
    });
    final mirror = ScreenMirror();
    await tester.pumpWidget(MaterialApp(home: Scaffold(appBar: AppBar(actions: [mirror.button()]), body: mirror.area(const Text('Inhalt')))));
    return mirror;
  }

  Future<void> tick(WidgetTester tester) async {
    await tester.pump(ScreenMirror.interval);
    await tester.pump();
  }

  testWidgets('Sendet nur bei Änderungen und endet auf Knopfdruck', (tester) async {
    final mirror = await pump(tester);
    await tester.tap(find.byKey(const Key('mirror-button')));
    await tester.pump();
    await tick(tester);
    await tick(tester);
    expect(shown, [1]);
    picture = 2;
    await tick(tester);
    expect(shown, [1, 2]);
    await tester.tap(find.byKey(const Key('mirror-button')));
    await tester.pump();
    picture = 3;
    await tick(tester);
    expect(shown, [1, 2]);
    expect(closed, 1);
    mirror.dispose();
  });

  testWidgets('Ohne zweiten Bildschirm wird nichts gesendet', (tester) async {
    usable = false;
    final mirror = await pump(tester);
    await tester.tap(find.byKey(const Key('mirror-button')));
    await tester.pumpAndSettle();
    expect(shown, isEmpty);
    expect(mirror.on.value, isFalse);
    expect(find.textContaining('Kein nutzbarer zweiter Bildschirm'), findsOneWidget);
    mirror.dispose();
  });
}
