import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/flavor_config.dart';
import 'package:saber/data/kino/live_tv.dart';
import 'package:saber/data/kino/parliaments.dart';
import 'package:saber/pages/browser/feder_browser.dart';
import 'package:saber/pages/kino/parliament_section.dart';

void main() {
  FlavorConfig.setup();
  var stored = '';
  setUp(() {
    stored = '';
    Parliaments.read = () => stored;
    Parliaments.write = (v) => stored = v;
  });

  test('21 Einträge, eindeutig, https, Streams enden auf m3u8', () {
    expect(Parliaments.all.length, 21);
    expect([for (final g in Parliaments.groups) Parliaments.all.where((p) => p.group == g).length], [3, 16, 2]);
    expect({for (final p in Parliaments.all) p.name}.length, 21);
    for (final p in Parliaments.all) {
      expect(p.url, startsWith('https://'));
      if (p.alt != null) expect(p.alt, startsWith('https://'));
      expect(p.url.endsWith('.m3u8'), p.kind == ParliamentKind.hls);
    }
  });

  test('Wischen bleibt bei den Streams', () {
    expect(Parliaments.neighbor('Bundestag Kanal 3', 1)?.name, 'Bundestag Kanal 1');
    expect(Parliaments.neighbor('Bayern', 1), isNull);
    expect(LiveTv.defaults.any((c) => c.name.startsWith('Bundestag')), isFalse);
  });

  test('Geänderte Adresse bleibt, Zurücksetzen stellt her', () {
    final p = Parliaments.all.first;
    expect(Parliaments.setUrl(p, 'https://neu.example/x.m3u8'), isTrue);
    expect(Parliaments.urlOf(p), 'https://neu.example/x.m3u8');
    expect(Parliaments.setUrl(p, 'kaputt'), isFalse);
    Parliaments.setUrl(p, '');
    expect(Parliaments.urlOf(p), p.url);
    expect(stored, isEmpty);
  });

  testWidgets('Webseite öffnet den Browser, Stream den Player', (t) async {
    final opened = <String>[];
    final old = federBrowserBuilder;
    federBrowserBuilder = (start) {
      opened.add('web $start');
      return const Scaffold();
    };
    addTearDown(() => federBrowserBuilder = old);
    ParliamentSection.gate = () async => null;
    ParliamentSection.play = (_, file, title) async => opened.add('player ${file.rel}');
    await t.binding.setSurfaceSize(const Size(800, 2400));
    addTearDown(() => t.binding.setSurfaceSize(null));
    await t.pumpWidget(const MaterialApp(home: Scaffold(body: SingleChildScrollView(child: ParliamentSection()))));
    await t.tap(find.text('Parlamente'));
    await t.pumpAndSettle();
    await t.tap(find.text('Bundestag Kanal 2'));
    await t.tap(find.text('Bayern'));
    await t.pumpAndSettle();
    expect(opened, ['player live:parl:Bundestag Kanal 2', 'web https://www.bayern.landtag.de/aktuelles/sitzungen/livestreams/']);
  });
}
