import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/kino/live_epg.dart';
import 'package:saber/data/kino/live_tv.dart';
import 'package:saber/data/kino/mediathek.dart';
import 'package:saber/data/kino/mediathek_thumb.dart';
import 'package:saber/pages/kino/mediathek_page.dart';

void main() {
  // Keine Netzabfrage der Programminfo in den Seitentests.
  setUpAll(() {
    LiveEpgFeed.defaultFetcher = (_) async => null;
    MediathekThumbs.fetcher = (_) async => null;
    MediathekThumbs.loadStore = () async => {};
    MediathekThumbs.saveStore = (_) async {};
  });

  const apiJson = '{"result":{"results":['
      '{"channel":"ARD","topic":"Tatort","title":"Tatort: Süße Rache","description":"Ein Fall.","timestamp":1700000000,"duration":5400,'
      '"url_video":"http://x.de/a.mp4","url_video_hd":"","url_video_low":"http://x.de/a_low.mp4","url_website":"https://ard.de/1","id":"abc"},'
      '{"channel":"ZDF","topic":"Leer","title":"Ohne Video","timestamp":1,"duration":60,"url_video":"","url_video_hd":"","url_video_low":"","id":"leer"}'
      '],"queryInfo":{"totalResults":2,"resultCount":2}},"err":null}';

  test('Anfrage: Text, Sender, Mindestdauer, Blättern', () {
    final j = jsonDecode(MediathekApi.body(text: ' Tatort ', channel: 'ARD', minMinutes: 45, offset: 30)) as Map;
    final q = j['queries'] as List;
    expect(q.length, 2);
    expect(q.first, {'fields': ['title', 'topic'], 'query': 'Tatort'});
    expect(q.last, {'fields': ['channel'], 'query': 'ARD'});
    expect(j['duration_min'], 2700);
    expect(j['offset'], 30);
    // Mit Suchbegriff auch vorab veröffentlichte Folgen (späterer TV-Termin).
    expect(j['future'], true);
    expect((jsonDecode(MediathekApi.body(channel: 'ARD')) as Map)['future'], false);
    expect((jsonDecode(MediathekApi.body()) as Map)['queries'], isEmpty);
    expect((jsonDecode(MediathekApi.body()) as Map).containsKey('duration_min'), isFalse);
  });

  test('Antwort: UTF-8, ohne Video wird übergangen, http wird https', () {
    final r = MediathekApi.parse(utf8.encode(apiJson));
    expect(r.items.length, 1);
    expect(r.total, 2);
    final i = r.items.single;
    expect(i.title, 'Tatort: Süße Rache');
    expect(i.bestUrl, 'https://x.de/a.mp4');
    expect(i.toFile().rel, 'mediathek:abc');
    expect(i.toFile().uri, 'https://x.de/a.mp4');
    expect(i.subtitle, 'Tatort · 90 Min · ARD');
  });

  test('Antwort: Latin-1 wird erkannt, Fehler werden gemeldet', () {
    final r = MediathekApi.parse(latin1.encode(apiJson));
    expect(r.items.single.title, 'Tatort: Süße Rache');
    expect(() => MediathekApi.parse(utf8.encode('{"err":"kaputt"}')), throwsFormatException);
    expect(() => MediathekApi.parse(utf8.encode('[]')), throwsFormatException);
  });

  test('HD hat Vorrang, JSON-Rundlauf der Merkliste', () {
    const i = MediathekItem(id: 'x', channel: 'ZDF', topic: 'T', title: 'Titel', url: 'https://a/n.mp4', urlHd: 'https://a/hd.mp4', urlLow: 'https://a/l.mp4');
    expect(i.bestUrl, 'https://a/hd.mp4');
    final back = MediathekItem.fromJson(i.toJson())!;
    expect(back.id, 'x');
    expect(back.bestUrl, 'https://a/hd.mp4');
    expect(MediathekItem.fromJson({'t': 'ohne id'}), isNull);
  });

  test('Merkliste: merken und entfernen', () {
    var store = '';
    MediathekFavs.read = () => store;
    MediathekFavs.write = (v) => store = v;
    const i = MediathekItem(id: 'x', channel: 'ARD', topic: '', title: 'A', url: 'https://a/n.mp4');
    expect(MediathekFavs.toggle(i), isTrue);
    expect(MediathekFavs.contains(i), isTrue);
    expect(MediathekFavs.load().length, 1);
    expect(MediathekFavs.toggle(i), isFalse);
    expect(MediathekFavs.load(), isEmpty);
  });

  testWidgets('Seite: Treffer, Fehler, Merkliste', (tester) async {
    var store = '';
    MediathekFavs.read = () => store;
    MediathekFavs.write = (v) => store = v;
    var live = '';
    LiveTv.read = () => live;
    LiveTv.write = (v) => live = v;
    final r = MediathekApi.parse(utf8.encode(apiJson));
    await tester.pumpWidget(MaterialApp(home: MediathekPage(searcher: ({String text = '', String? channel, int minMinutes = 0, int offset = 0}) async => r)));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('mt-item-abc')), findsOneWidget);
    expect(find.text('Tatort: Süße Rache'), findsOneWidget);
    await tester.tap(find.byKey(const Key('mt-star-abc')));
    await tester.pump();
    expect(store, isNotEmpty);
    await tester.tap(find.byKey(const Key('mt-favs')));
    await tester.pump();
    expect(find.byKey(const Key('mt-item-abc')), findsOneWidget);
    expect(find.byKey(const Key('mt-search')), findsNothing);

    await tester.pumpWidget(MaterialApp(home: MediathekPage(key: UniqueKey(), searcher: ({String text = '', String? channel, int minMinutes = 0, int offset = 0}) async => throw StateError('offline'))));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('mt-error')), findsOneWidget);
  });

  test('Live: gespeicherte Liste wird zum Jahreswechsel einmal nachgezogen', () {
    var store = jsonEncode([
      {'n': 'ZDFneo', 'u': LiveTv.defaults.firstWhere((c) => c.name == 'neo').url},
      {'n': 'ZDFinfo', 'u': 'https://eigen.example/i.m3u8'},
      {'n': 'tagesschau24', 'u': 'https://tagesschau.akamaized.net/hls/live/2020115/tagesschau/tagesschau_1/master.m3u8'},
    ]);
    var seen = 0;
    LiveTv.read = () => store;
    LiveTv.write = (v) => store = v;
    LiveTv.readVersion = () => seen;
    LiveTv.writeVersion = (v) => seen = v;
    expect(LiveTv.all().map((c) => c.name), ['neo', 'ZDFinfo', 'phoenix', 'DW Deutsch']);
    expect(seen, LiveTv.version);
    // Danach Gelöschtes kommt nicht wieder.
    LiveTv.remove(const LiveChannel('phoenix', ''));
    expect(LiveTv.all().map((c) => c.name), isNot(contains('phoenix')));
  });

  test('Live: Startliste, hinzufügen, ändern, löschen, wiederherstellen', () {
    var store = '';
    LiveTv.read = () => store;
    LiveTv.write = (v) => store = v;
    var seen = 0;
    LiveTv.readVersion = () => seen;
    LiveTv.writeVersion = (v) => seen = v;
    final names = LiveTv.all().map((c) => c.name).toList();
    expect(names, containsAll(['Das Erste', 'ZDF', 'Arte', 'NDR Niedersachsen', 'SWR RP', 'hr', 'WDR Köln', 'MDR Sachsen']));
    expect(LiveTv.all().every((c) => c.valid), isTrue);
    expect(store, isEmpty); // nur lesen ändert nichts

    LiveTv.add(const LiveChannel('Neu', 'https://x.example/n.m3u8'));
    expect(LiveTv.all().length, names.length + 1);
    LiveTv.update(const LiveChannel('ZDF', ''), const LiveChannel('ZDF HD', 'https://neu.example/zdf.m3u8'));
    expect(LiveTv.all().map((c) => c.name), isNot(contains('ZDF')));
    expect(LiveTv.all().firstWhere((c) => c.name == 'ZDF HD').url, 'https://neu.example/zdf.m3u8');
    expect(LiveTv.all().indexWhere((c) => c.name == 'ZDF HD'), 1); // gleiche Stelle
    LiveTv.remove(const LiveChannel('Das Erste', ''));
    expect(LiveTv.all().map((c) => c.name), isNot(contains('Das Erste')));
    for (final c in LiveTv.all()) {
      LiveTv.remove(c);
    }
    expect(LiveTv.all(), isEmpty); // ganz leer bleibt leer
    LiveTv.reset();
    expect(LiveTv.all().length, names.length);
    expect(LiveChannel.cleanUrl(' http://a.de/x.m3u8 '), 'https://a.de/x.m3u8');
    expect(const LiveChannel('A', 'ftp://x').valid, isFalse);
    expect(const LiveChannel('Das Erste', 'https://a.de/x.m3u8').toFile().rel, 'live:Das Erste');
  });

  testWidgets('Live-Seite: bearbeiten und löschen', (tester) async {
    var store = '';
    LiveTv.read = () => store;
    LiveTv.write = (v) => store = v;
    tester.view.physicalSize = const Size(900, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: LivePanel())));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('live-Das Erste')), findsOneWidget);
    await tester.tap(find.byKey(const Key('live-edit-hr')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('live-url')), 'https://neu.example/hr.m3u8');
    await tester.tap(find.byKey(const Key('live-save')));
    await tester.pumpAndSettle();
    expect(LiveTv.all().firstWhere((c) => c.name == 'hr').url, 'https://neu.example/hr.m3u8');
    await tester.tap(find.byKey(const Key('live-del-hr')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('live-delete-confirm')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('live-hr')), findsNothing);
    expect(LiveTv.all().map((c) => c.name), isNot(contains('hr')));
  });

  testWidgets('Seite: Reiter je nach Schalter', (tester) async {
    var live = '';
    LiveTv.read = () => live;
    LiveTv.write = (v) => live = v;
    MediathekFavs.read = () => '';
    final r = MediathekApi.parse(utf8.encode(apiJson));
    Future<MediathekResult> search({String text = '', String? channel, int minMinutes = 0, int offset = 0}) async => r;

    await tester.pumpWidget(MaterialApp(home: MediathekPage(searcher: search, showLive: false)));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('mt-tab-live')), findsNothing);
    expect(find.byKey(const Key('mt-search')), findsOneWidget);

    await tester.pumpWidget(MaterialApp(home: MediathekPage(key: UniqueKey(), searcher: search, showMediathek: false)));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('mt-search')), findsNothing);
    expect(find.byKey(const Key('live-Das Erste')), findsOneWidget);
    expect(find.byKey(const Key('live-note')), findsOneWidget);

    await tester.pumpWidget(MaterialApp(home: MediathekPage(key: UniqueKey(), searcher: search)));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('mt-tab-live')), findsOneWidget);
    await tester.tap(find.byKey(const Key('mt-tab-live')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('live-ZDF')), findsOneWidget);
  });
}
