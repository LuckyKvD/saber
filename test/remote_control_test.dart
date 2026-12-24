import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/second_screen/remote_control.dart';
import 'package:saber/data/kino/big_video.dart';

void main() {
  final calls = <String>[];

  Future<void> pump(WidgetTester t, Size size, {bool live = false, VoidCallback? onStop}) async {
    calls.clear();
    t.view.physicalSize = size;
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(BigVideo.channel, (c) async {
      calls.add(c.method);
      return null;
    });
    addTearDown(() => t.binding.defaultBinaryMessenger.setMockMethodCallHandler(BigVideo.channel, null));
    await t.pumpWidget(MaterialApp(home: Scaffold(body: RemoteControl(video: BigVideo(), title: 'Ein Film mit einem sehr langen Titel, der umbrechen muss', live: live, onDevice: () {}, onStop: onStop ?? () {}))));
  }

  for (final size in const [Size(360, 740), Size(740, 360), Size(1848, 2960), Size(2960, 1848)]) {
    testWidgets('Passt und reagiert bei ${size.width.toInt()}×${size.height.toInt()}', (t) async {
      var stopped = 0;
      await pump(t, size, onStop: () => stopped++);
      expect(t.takeException(), isNull);
      await t.tap(find.byKey(const Key('remote-vol-up')));
      await t.tap(find.byKey(const Key('remote-play')));
      await t.tap(find.byKey(const Key('remote-stop')));
      await t.pump();
      expect(calls, containsAll(['volume', 'play']));
      expect(stopped, 1);
    });
  }

  testWidgets('Live: kein Spulen', (t) async {
    await pump(t, const Size(360, 740), live: true);
    expect(find.byKey(const Key('remote-seek')), findsNothing);
    expect(find.text('LIVE'), findsOneWidget);
  });
}
