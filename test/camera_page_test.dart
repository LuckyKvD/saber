import 'dart:ui' show AppLifecycleState;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/pages/camera/camera_backend.dart';
import 'package:saber/pages/camera/feder_camera_page.dart';

class FakeSession implements CameraSession {
  FakeSession(this.lens, this.log);
  final CameraLens lens;
  final List<String> log;
  var recording = false;

  @override
  Widget preview() => SizedBox(key: Key('preview-${lens.front ? 'front' : 'back'}'), width: 100, height: 100);

  @override
  Future<String> takePhoto() async {
    log.add('foto ${lens.front ? 'front' : 'back'}');
    return '/tmp/foto.jpg';
  }

  @override
  Future<void> startVideo() async {
    recording = true;
    log.add('start');
  }

  @override
  Future<String> stopVideo() async {
    recording = false;
    log.add('stop');
    return '/tmp/video.mp4';
  }

  @override
  Future<void> dispose() async => log.add('dispose ${lens.front ? 'front' : 'back'}');
}

class FakeBackend implements CameraBackend {
  FakeBackend({this.lensList = const [CameraLens('b', front: false), CameraLens('f', front: true)], this.fail});
  final List<CameraLens> lensList;
  final Object? fail;
  final log = <String>[];

  @override
  Future<List<CameraLens>> lenses() async {
    if (fail != null) throw fail!;
    return lensList;
  }

  @override
  Future<CameraSession> open(CameraLens lens, {required bool video}) async {
    log.add('open ${lens.front ? 'front' : 'back'} ${video ? 'video' : 'foto'}');
    return FakeSession(lens, log);
  }
}

Future<void> _show(WidgetTester t, FakeBackend b, {required bool video, int maxSeconds = 120, void Function(String?)? onResult}) async {
  await t.pumpWidget(
    MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            key: const Key('go'),
            onPressed: () async {
              final r = await Navigator.of(context).push<String>(
                MaterialPageRoute(builder: (_) => FederCameraPage(video: video, backend: b, maxSeconds: maxSeconds)),
              );
              onResult?.call(r);
            },
            child: const Text('go'),
          ),
        ),
      ),
    ),
  );
  await t.tap(find.byKey(const Key('go')));
  await t.pumpAndSettle();
}

void main() {
  testWidgets('startet mit der Selfie-Kamera, auch wenn die Hauptkamera zuerst gelistet ist', (t) async {
    final b = FakeBackend();
    await _show(t, b, video: false);
    expect(b.log.first, 'open front foto');
    expect(find.byKey(const Key('preview-front')), findsOneWidget);
  });

  testWidgets('Umschalten öffnet die andere Kamera und schließt die erste', (t) async {
    final b = FakeBackend();
    await _show(t, b, video: false);
    await t.tap(find.byKey(const Key('camera-switch')));
    await t.pumpAndSettle();
    expect(b.log, containsAllInOrder(['open front foto', 'dispose front', 'open back foto']));
    expect(find.byKey(const Key('preview-back')), findsOneWidget);
  });

  testWidgets('Foto: Auslöser liefert den Pfad', (t) async {
    final b = FakeBackend();
    String? result;
    await _show(t, b, video: false, onResult: (r) => result = r);
    await t.tap(find.byKey(const Key('camera-shutter')));
    await t.pumpAndSettle();
    expect(result, '/tmp/foto.jpg');
    expect(b.log, contains('foto front'));
  });

  testWidgets('Video: Start, Zeitanzeige, Stopp liefert den Pfad; Umschalten währenddessen gesperrt', (t) async {
    final b = FakeBackend();
    String? result;
    await _show(t, b, video: true, onResult: (r) => result = r);
    await t.tap(find.byKey(const Key('camera-shutter')));
    await t.pump(const Duration(seconds: 3));
    expect(find.byKey(const Key('camera-clock')), findsOneWidget);
    expect(find.textContaining('0:03'), findsOneWidget);
    expect(find.byKey(const Key('camera-switch')), findsNothing);
    await t.tap(find.byKey(const Key('camera-shutter')));
    await t.pumpAndSettle();
    expect(result, '/tmp/video.mp4');
    expect(b.log, containsAllInOrder(['start', 'stop']));
  });

  testWidgets('Video stoppt von selbst nach der Höchstdauer', (t) async {
    final b = FakeBackend();
    String? result;
    await _show(t, b, video: true, maxSeconds: 3, onResult: (r) => result = r);
    await t.tap(find.byKey(const Key('camera-shutter')));
    await t.pump(const Duration(seconds: 4));
    await t.pumpAndSettle();
    expect(result, '/tmp/video.mp4');
  });

  testWidgets('Abbrechen liefert null und nimmt nichts auf', (t) async {
    final b = FakeBackend();
    String? result = 'x';
    await _show(t, b, video: false, onResult: (r) => result = r);
    await t.tap(find.byKey(const Key('camera-cancel')));
    await t.pumpAndSettle();
    expect(result, isNull);
    expect(b.log.where((l) => l.startsWith('foto')), isEmpty);
  });

  testWidgets('Fehlende Erlaubnis: verständliche Meldung statt Absturz', (t) async {
    final b = FakeBackend(fail: Exception('CameraAccessDenied'));
    await _show(t, b, video: false);
    expect(find.textContaining('Berechtigungen'), findsOneWidget);
    expect(find.byKey(const Key('camera-close')), findsOneWidget);
  });

  testWidgets('Nur eine Kamera: kein Umschalter', (t) async {
    final b = FakeBackend(lensList: const [CameraLens('f', front: true)]);
    await _show(t, b, video: false);
    expect(find.byKey(const Key('camera-switch')), findsNothing);
  });

  Future<void> background(WidgetTester t) async {
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await t.pump(const Duration(milliseconds: 50));
    // Im Hintergrund zeichnet Flutter keine Bilder; für den Test wieder anschalten.
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pumpAndSettle();
  }

  testWidgets('Hintergrund: laufende Videoaufnahme stoppt sofort, das Aufgenommene bleibt', (t) async {
    final b = FakeBackend();
    String? result = 'x';
    await _show(t, b, video: true, onResult: (r) => result = r);
    await t.tap(find.byKey(const Key('camera-shutter')));
    await t.pump(const Duration(seconds: 2));
    await background(t);
    expect(b.log, containsAllInOrder(['start', 'stop']));
    expect(result, '/tmp/video.mp4');
    expect(find.byKey(const Key('camera-shutter')), findsNothing, reason: 'Kamera-Seite ist geschlossen');
  });

  testWidgets('Hintergrund: Fotokamera schließt ohne Aufnahme', (t) async {
    final b = FakeBackend();
    String? result = 'x';
    await _show(t, b, video: false, onResult: (r) => result = r);
    await background(t);
    expect(result, isNull);
    expect(b.log.where((l) => l.startsWith('foto')), isEmpty);
    expect(find.byKey(const Key('camera-shutter')), findsNothing);
  });

  testWidgets('nur kurz inaktiv (z. B. Berechtigungsfenster): Kamera bleibt offen', (t) async {
    final b = FakeBackend();
    await _show(t, b, video: false);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await t.pumpAndSettle();
    expect(find.byKey(const Key('camera-shutter')), findsOneWidget);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  });
}
