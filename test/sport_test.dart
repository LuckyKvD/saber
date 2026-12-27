import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/navbar/global_nav.dart';
import 'package:saber/data/flavor_config.dart';
import 'package:saber/data/kino/parliaments.dart';
import 'package:saber/data/kino/sport_channels.dart';
import 'package:saber/pages/browser/web_fullscreen.dart';
import 'package:saber/pages/kino/parliament_section.dart';

void main() {
  FlavorConfig.setup();
  var stored = '';
  setUp(() {
    stored = '';
    SportChannels.read = () => stored;
    SportChannels.write = (v) => stored = v;
  });

  test('Drei Streams, eindeutig, https', () {
    expect(SportChannels.all.length, 3);
    expect({for (final s in SportChannels.all) s.name}.length, 3);
    for (final s in SportChannels.all) {
      expect(s.url, startsWith('https://'));
      expect(s.url, endsWith('.m3u8'));
    }
  });

  test('Wischen bleibt im Sport, Parlamente für sich', () {
    final list = SportChannels.list;
    expect(list.neighbor('Racer Select', 1)?.name, 'PFL MMA');
    expect(list.neighbor('PFL MMA', -1)?.name, 'Racer Select');
    expect(stationListOf('live:sport:PFL MMA'), same(list));
    expect(stationListOf('live:parl:Bundestag Kanal 1'), same(Parliaments.list));
    expect(stationListOf('live:Das Erste'), isNull);
  });

  test('Geänderte Adresse bleibt, Zurücksetzen stellt her', () {
    final s = SportChannels.all.first;
    expect(SportChannels.list.setUrl(s, 'https://neu.example/x.m3u8'), isTrue);
    expect(SportChannels.list.urlOf(s), 'https://neu.example/x.m3u8');
    expect(SportChannels.list.setUrl(s, 'kaputt'), isFalse);
    SportChannels.list.setUrl(s, '');
    expect(stored, isEmpty);
  });

  testWidgets('Antippen spielt den Stream ab', (t) async {
    final opened = <String>[];
    ParliamentSection.play = (_, file, title) async => opened.add(file.rel);
    await t.pumpWidget(const MaterialApp(home: Scaffold(body: SingleChildScrollView(child: SportSection()))));
    await t.tap(find.text('Sport'));
    await t.pumpAndSettle();
    await t.tap(find.text('Red Bull TV'));
    expect(opened, ['live:sport:Red Bull TV']);
  });

  testWidgets('Zurück beendet zuerst das Vollbild', (t) async {
    final full = WebFullscreenController();
    var backs = 0, done = 0;
    await t.pumpWidget(MaterialApp(home: WebFullscreenScope(controller: full, canPop: false, onBack: () async => backs++, child: const Scaffold(body: Text('Seite')))));
    final before = NavSuppress.count.value;
    full.show(const Text('Video'), () => done++);
    await t.pump();
    expect(find.text('Video'), findsOneWidget);
    expect(NavSuppress.count.value, before + 1);
    await t.binding.handlePopRoute();
    await t.pump();
    expect((done, backs), (1, 0));
    expect(find.text('Video'), findsNothing);
    expect(NavSuppress.count.value, before);
    await t.binding.handlePopRoute();
    await t.pump();
    expect(backs, 1);
  });
}
