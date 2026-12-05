import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/dash/dash_defaults.dart';
import 'package:saber/data/dash/dash_layout.dart';
import 'package:saber/data/kino/kino_formats.dart';
import 'package:saber/data/kino/kino_library.dart';
import 'package:saber/pages/home/dash/dash_host.dart';
import 'package:saber/pages/home/dash/dash_kino.dart';
import 'package:saber/pages/home/dash/dash_registry.dart';

import 'dash_test_support.dart';

class FakePlayback extends KinoPlayback {
  FakePlayback(this.log, {this.failOpen = false});
  final List<String> log;
  final bool failOpen;
  bool _playing = false, closed = false;
  double volume = -1;
  Duration _pos = Duration.zero;

  @override
  Future<void> open(String uri) async {
    if (failOpen) throw PlatformException(code: 'gone', message: 'Datei fehlt');
    log.add('open:$uri');
  }

  @override
  Duration get position => _pos;
  @override
  Duration get duration => const Duration(minutes: 90);
  @override
  bool get playing => _playing;
  @override
  double get aspectRatio => 16 / 9;
  @override
  Future<void> play() async {
    _playing = true;
    log.add('play');
    notifyListeners();
  }

  @override
  Future<void> pause() async {
    _playing = false;
    log.add('pause');
    notifyListeners();
  }

  @override
  Future<void> seekTo(Duration d) async {
    _pos = d;
    log.add('seek:${d.inSeconds}');
  }

  @override
  Future<void> setVolume(double v) async {
    volume = v;
    log.add('vol:$v');
  }

  @override
  Widget view() => const SizedBox.expand(key: Key('fake-video'));
  @override
  Future<void> close() async {
    closed = true;
    log.add('close');
  }
}

void main() {
  setUpAll(registerDashForTests);

  late List<String> log;
  late List<FakePlayback> made;
  late List<(String, int)> saved;
  var resume = 0;
  var fail = false;

  setUp(() {
    log = [];
    made = [];
    saved = [];
    resume = 0;
    fail = false;
    final lib = KinoLibrary.instance;
    lib.rootUri = 'content://tree/film';
    lib.files = [
      KinoFile(rel: 'Matrix (1999).mp4', uri: 'content://x/1', size: 10, modified: 1),
      KinoFile(rel: 'Alt (1990).avi', uri: 'content://x/2', size: 10, modified: 1),
      KinoFile(rel: 'Windows (2001).wmv', uri: 'content://x/3', size: 10, modified: 1),
    ];
    DashKinoDeps.ensureLoaded = () async {};
    DashKinoDeps.still = (_) async => null;
    DashKinoDeps.pauseGlobalPlayer = () => log.add('global-pause');
    DashKinoDeps.resumeMs = (_) => resume;
    DashKinoDeps.saveProgress = (f, p, d) async => saved.add((f.rel, p));
    DashKinoDeps.newPlayback = () {
      final p = FakePlayback(log, failOpen: fail);
      made.add(p);
      return p;
    };
  });

  String keyOf(String title) => KinoLibrary.instance.entries.firstWhere((e) => e.title == title).key;

  Future<FakeHost> show(WidgetTester t, {Map<String, dynamic>? settings, bool editing = false, FakeHost? host, int w = 5, int h = 4}) async {
    final hst = host ?? FakeHost();
    if (host == null) hst.editing = editing;
    final item = DashItem(id: 'kino-1', type: DashTypes.kino, x: 0, y: 0, w: w, h: h, settings: settings ?? {'film': keyOf('Matrix')});
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (c) {
              hst.ctx = c;
              return SizedBox(width: 120.0 * w, height: 88.0 * h, child: DashRegistry.byId(DashTypes.kino)!.builder(c, hst, item, DashSize(w, h)));
            },
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    return hst;
  }

  group('Formate', () {
    test('Einstufung nach Endung', () {
      expect(kinoFormatOf('a.MP4'), KinoFormat.ok);
      expect(kinoFormatOf('a.mkv'), KinoFormat.ok);
      expect(kinoFormatOf('a.avi'), KinoFormat.maybe);
      expect(kinoFormatOf('a.wmv'), KinoFormat.no);
      expect(kinoFormatOf('ohne_endung'), KinoFormat.no);
      expect(kinoFormatLabel(KinoFormat.ok), '');
    });
  });

  testWidgets('ohne Auswahl: Film-wählen-Kachel', (t) async {
    final h = await show(t, settings: {});
    await t.tap(find.byKey(const Key('dash-pick')));
    expect(h.configured, ['kino-1']);
  });

  testWidgets('Ruhezustand: Titel, aber kein Player und kein Decoding', (t) async {
    await show(t);
    expect(find.text('Matrix'), findsOneWidget);
    expect(made, isEmpty, reason: 'startet nur auf Tippen');
    expect(find.byKey(const Key('fake-video')), findsNothing);
  });

  testWidgets('Tippen startet stumm', (t) async {
    await show(t);
    await t.tap(find.byKey(const Key('dash-kino-surface')));
    await t.pumpAndSettle();
    expect(made, hasLength(1));
    expect(made.single.volume, 0.0);
    expect(made.single.playing, isTrue);
    expect(log, contains('global-pause'));
    expect(find.byKey(const Key('fake-video')), findsOneWidget);
  });

  testWidgets('setzt bei gemerkter Position fort', (t) async {
    resume = 600000;
    await show(t);
    await t.tap(find.byKey(const Key('dash-kino-surface')));
    await t.pumpAndSettle();
    expect(log, contains('seek:600'));
  });

  testWidgets('Ton per Symbol', (t) async {
    await show(t);
    await t.tap(find.byKey(const Key('dash-kino-surface')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('dash-kino-mute')));
    await t.pumpAndSettle();
    expect(made.single.volume, 1.0);
    await t.tap(find.byKey(const Key('dash-kino-mute')));
    await t.pumpAndSettle();
    expect(made.single.volume, 0.0);
  });

  testWidgets('Bearbeitungsmodus pausiert, gibt frei und merkt die Position', (t) async {
    final h = FakeHost();
    await show(t, host: h);
    await t.tap(find.byKey(const Key('dash-kino-surface')));
    await t.pumpAndSettle();
    expect(made.single.closed, isFalse);
    h.editing = true;
    await show(t, host: h); // gleiches Widget, jetzt im Bearbeiten
    await t.pumpAndSettle();
    expect(made.single.closed, isTrue);
    expect(saved, isNotEmpty);
  });

  testWidgets('im Bearbeitungsmodus startet Tippen nichts', (t) async {
    await show(t, editing: true);
    await t.tap(find.byKey(const Key('dash-kino-surface')), warnIfMissed: false);
    await t.pumpAndSettle();
    expect(made, isEmpty);
  });

  testWidgets('App im Hintergrund: freigeben', (t) async {
    await show(t);
    await t.tap(find.byKey(const Key('dash-kino-surface')));
    await t.pumpAndSettle();
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await t.pumpAndSettle();
    expect(made.single.closed, isTrue);
  });

  testWidgets('Es läuft nur ein Video gleichzeitig', (t) async {
    final host = FakeHost();
    final k = keyOf('Matrix');
    Widget one(String id) => SizedBox(
      width: 400,
      height: 240,
      child: Builder(
        builder: (c) {
          host.ctx = c;
          return DashRegistry.byId(DashTypes.kino)!.builder(c, host, DashItem(id: id, type: DashTypes.kino, x: 0, y: 0, w: 4, h: 3, settings: {'film': k}), const DashSize(4, 3));
        },
      ),
    );
    await t.pumpWidget(MaterialApp(home: Scaffold(body: Column(children: [one('a'), one('b')]))));
    await t.pumpAndSettle();
    final surfaces = find.byKey(const Key('dash-kino-surface'));
    await t.tap(surfaces.at(0));
    await t.pumpAndSettle();
    await t.tap(surfaces.at(1));
    await t.pumpAndSettle();
    expect(made, hasLength(2));
    expect(made[0].closed, isTrue, reason: 'erstes Video wurde beim Start des zweiten beendet');
    expect(made[1].closed, isFalse);
  });

  testWidgets('aus dem Bild gescrollt: freigeben', (t) async {
    final host = FakeHost();
    final item = DashItem(id: 'kino-1', type: DashTypes.kino, x: 0, y: 0, w: 5, h: 3, settings: {'film': keyOf('Matrix')});
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListView(
            children: [
              Builder(
                builder: (c) {
                  host.ctx = c;
                  return SizedBox(height: 260, child: DashRegistry.byId(DashTypes.kino)!.builder(c, host, item, const DashSize(5, 3)));
                },
              ),
              const SizedBox(height: 1500),
            ],
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('dash-kino-surface')));
    await t.pumpAndSettle();
    expect(made.single.closed, isFalse);
    await t.drag(find.byType(ListView), const Offset(0, -600));
    await t.pumpAndSettle();
    expect(made.single.closed, isTrue);
  });

  testWidgets('Datei nicht erreichbar: Hinweis statt Absturz', (t) async {
    fail = true;
    await show(t);
    await t.tap(find.byKey(const Key('dash-kino-surface')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('dash-kino-error')), findsOneWidget);
    expect(find.textContaining('SD-Karte'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('Film nicht in der Bibliothek: Hinweis', (t) async {
    await show(t, settings: {'film': 'm|gibtsnicht'});
    expect(find.byKey(const Key('dash-kino-problem')), findsOneWidget);
  });

  testWidgets('kein Ordner freigegeben: Hinweis', (t) async {
    final k = keyOf('Matrix');
    KinoLibrary.instance.rootUri = null;
    await show(t, settings: {'film': k});
    expect(find.textContaining('Kein Filmordner'), findsOneWidget);
  });

  testWidgets('Auswahldialog kennzeichnet Formate', (t) async {
    final host = FakeHost();
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (c) {
              host.ctx = c;
              return TextButton(
                onPressed: () => DashRegistry.byId(DashTypes.kino)!.settings!(c, host, const DashItem(id: 'kino-1', type: DashTypes.kino, x: 0, y: 0, w: 4, h: 3)),
                child: const Text('go'),
              );
            },
          ),
        ),
      ),
    );
    await t.tap(find.text('go'));
    await t.pumpAndSettle();
    expect(find.textContaining('Format evtl. nicht abspielbar'), findsOneWidget);
    expect(find.textContaining('Format nicht abspielbar'), findsOneWidget, reason: 'wmv');
  });
}
