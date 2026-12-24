import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/kino/big_video.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  late List<String> calls;
  late bool screen;
  late Map<String, Object?> state;

  setUp(() {
    calls = [];
    screen = true;
    state = {'connected': true, 'position': 9000, 'duration': 60000, 'playing': true, 'ready': true, 'ended': false, 'error': null};
    messenger.setMockMethodCallHandler(BigVideo.channel, (call) async {
      calls.add(call.method);
      if (call.method == 'open') return screen;
      if (call.method == 'state') return state;
      return null;
    });
  });
  tearDown(() => messenger.setMockMethodCallHandler(BigVideo.channel, null));

  test('Ohne zweiten Bildschirm bleibt alles auf dem Gerät', () async {
    screen = false;
    final v = BigVideo();
    expect(await v.open('content://x'), isFalse);
    expect(v.active, isFalse);
  });

  test('Fernbedienung: Zustand, Spulen in den Grenzen, Stelle beim Beenden', () async {
    final v = BigVideo();
    expect(await v.open('content://x', start: const Duration(seconds: 5)), isTrue);
    await v.refresh();
    expect(v.position, const Duration(seconds: 9));
    expect(v.duration, const Duration(minutes: 1));
    await v.seekTo(const Duration(minutes: 5));
    expect(v.position, const Duration(minutes: 1));
    await v.playPause();
    expect(calls, containsAllInOrder(['open', 'state', 'seek', 'pause']));
    expect(await v.close(), const Duration(seconds: 9));
    expect(v.active, isFalse);
    expect(calls.last, 'close');
  });

  test('Bildschirm weg: wird einmal gemeldet', () async {
    final v = BigVideo();
    var lost = 0;
    v.onLost = () => lost++;
    await v.open('content://x');
    state = {...state, 'connected': false};
    await v.refresh();
    await v.refresh();
    expect(lost, 1);
    expect(v.active, isFalse);
  });
}
