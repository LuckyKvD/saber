import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/news/news_cache.dart';
import 'package:saber/data/news/news_html.dart';
import 'package:saber/data/news/nextcloud_news.dart';
import 'package:saber/pages/news/news_page.dart';

http.Response _json(Object o, [int code = 200]) =>
    http.Response.bytes(utf8.encode(jsonEncode(o)), code, headers: {'content-type': 'application/json; charset=utf-8'});

class _Server {
  final requests = <String>[];
  final bodies = <String, Object?>{};
  int? failItems;
  int? failFolders;
  var newestItemId = 100;
  var folderList = <Map<String, dynamic>>[
    {'id': 1, 'name': 'Nachrichten'},
    {'id': 2, 'name': 'Leer'},
  ];
  var feeds = <Map<String, dynamic>>[
    {'id': 11, 'title': 'Tagesschau', 'url': 'https://t.de/rss', 'link': 'https://t.de', 'folderId': 1, 'unreadCount': 2},
    {'id': 12, 'title': 'Heise', 'url': 'https://h.de/rss', 'folderId': 1, 'unreadCount': 0},
    {'id': 13, 'title': 'Blog', 'url': 'https://b.de/rss', 'folderId': null, 'unreadCount': 1},
  ];
  var items = <Map<String, dynamic>>[
    {
      'id': 100,
      'feedId': 11,
      'title': 'Erste Meldung',
      'url': 'https://t.de/a1',
      'author': 'Anna',
      'pubDate': 1700000000,
      'unread': true,
      'starred': false,
      'body': '<p>Hallo &amp; willkommen</p><p>Zweiter Absatz</p><img src="http://t.de/bild.jpg">',
    },
    {
      'id': 99,
      'feedId': 13,
      'title': 'Ältere Meldung',
      'url': 'https://b.de/a2',
      'pubDate': 1690000000,
      'unread': true,
      'starred': true,
      'body': 'Nur Text',
    },
  ];

  late final client = MockClient((req) async {
    final path = req.url.path.replaceFirst('/nc/index.php/apps/news/api/v1-3', '');
    requests.add('${req.method} $path${req.url.query.isEmpty ? '' : '?${req.url.query}'}');
    if (req.body.isNotEmpty) bodies['${req.method} $path'] = jsonDecode(req.body);
    expect(req.headers['Authorization'], startsWith('Basic '));
    if (path == '/folders' && req.method == 'GET') {
      if (failFolders != null) return _json({}, failFolders!);
      return _json({'folders': folderList});
    }
    if (path == '/folders' && req.method == 'POST') {
      final n = (jsonDecode(req.body) as Map)['name'];
      if (folderList.any((f) => f['name'] == n)) return _json({}, 409);
      final f = {'id': 7, 'name': n};
      folderList = [...folderList, f];
      return _json({'folders': [f]});
    }
    if (RegExp(r'^/folders/\d+$').hasMatch(path) && req.method == 'PUT') {
      final id = int.parse(path.substring(9));
      folderList = [for (final f in folderList) f['id'] == id ? {...f, 'name': (jsonDecode(req.body) as Map)['name']} : f];
      return _json({});
    }
    if (RegExp(r'^/folders/\d+$').hasMatch(path) && req.method == 'DELETE') {
      final id = int.parse(path.substring(9));
      folderList = folderList.where((f) => f['id'] != id).toList();
      feeds = feeds.where((f) => f['folderId'] != id).toList();
      return _json({});
    }
    if (req.method == 'POST' && RegExp(r'^/(feeds|folders)/\d+/(read|move|rename)$').hasMatch(path) || path == '/items/read' && req.method == 'POST') {
      return _json({});
    }
    if (path == '/feeds' && req.method == 'GET') return _json({'feeds': feeds, 'starredCount': 1, 'newestItemId': newestItemId});
    if (path == '/feeds' && req.method == 'POST') {
      final b = jsonDecode(req.body) as Map;
      if (b['url'] == 'https://doppelt.de/rss') return _json({}, 409);
      final f = {'id': 20, 'title': 'Neu', 'url': b['url'], 'folderId': b['folderId'], 'unreadCount': 0};
      feeds = [...feeds, f];
      return _json({'feeds': [f]});
    }
    if (path.startsWith('/feeds/') && req.method == 'DELETE') {
      final id = int.parse(path.substring(7));
      feeds = feeds.where((f) => f['id'] != id).toList();
      return _json({});
    }
    if (path == '/items') {
      if (failItems != null) return _json({}, failItems!);
      final q = req.url.queryParameters;
      var l = items.where((i) => q['getRead'] == 'true' || i['unread'] == true);
      if (q['type'] == '0') l = l.where((i) => '${i['feedId']}' == q['id']);
      if (q['type'] == '2') l = items.where((i) => i['starred'] == true);
      return _json({'items': l.toList()});
    }
    if (RegExp(r'^/items/\d+/(read|unread|star|unstar)$').hasMatch(path)) {
      return req.method == 'POST' ? _json({}) : _json({}, 405);
    }
    return _json({}, 404);
  });
}

NewsApi _api(_Server s) =>
    NewsApi(client: s.client, base: Uri.parse('https://cloud.example.de/nc'), auth: 'Basic dGVzdDp0ZXN0');

void main() {
  group('Artikeltext', () {
    test('Absätze, Umlaute, Entitäten, Listen', () {
      final b = NewsHtml.blocks('<h2>Titel</h2><p>Fuß&nbsp;note &amp; Co &uuml;ber &#228;lter &#x41;</p><ul><li>eins</li><li>zwei</li></ul>');
      expect(b.map((e) => e.value).toList(), ['Titel', 'Fuß note & Co über älter A', '• eins', '• zwei']);
    });

    test('Skripte weg, Bilder werden https, data-src hat Vorrang, data: fällt weg', () {
      final b = NewsHtml.blocks(
        '<script>alert(1)</script><p>Text</p>'
        '<img src="http://x.de/a.jpg"><img src="x.gif" data-src="//cdn.de/b.png"><img src="data:image/png;base64,AAA">',
      );
      expect(b.map((e) => e.toString()).toList(), ['Text', '[Bild https://x.de/a.jpg]', '[Bild https://cdn.de/b.png]']);
    });

    test('Kurzvorschau ohne Bilder, gekürzt', () {
      expect(NewsHtml.snippet('<p>${'wort ' * 100}</p><img src="https://a.de/x.png">', max: 20).length, lessThanOrEqualTo(21));
      expect(NewsHtml.snippet('<p>Hallo</p><p>Welt</p>'), 'Hallo Welt');
    });
  });

  group('API', () {
    test('Adressen, Parameter und Antworten', () async {
      final s = _Server();
      final api = _api(s);
      expect((await api.folders()).map((e) => e.name), ['Nachrichten', 'Leer']);
      final feeds = await api.feeds();
      expect(feeds.length, 3);
      expect(feeds[2].folderId, isNull);
      final items = await api.items(scope: NewsScope.feed, id: 11, offset: 55);
      expect(items.single.title, 'Erste Meldung');
      expect(items.single.published!.millisecondsSinceEpoch, 1700000000 * 1000);
      expect(s.requests.last, 'GET /items?type=0&id=11&getRead=false&batchSize=40&offset=55&oldestFirst=false');
    });

    test('Lesen und Stern: POST, bei 405 Rückfall auf PUT', () async {
      final calls = <String>[];
      final api = NewsApi(
        base: Uri.parse('https://c.de'),
        auth: 'Basic x',
        client: MockClient((req) async {
          calls.add('${req.method} ${req.url.path}');
          return req.method == 'POST' ? http.Response('', 405) : http.Response('', 200);
        }),
      );
      await api.setRead(5, true);
      await api.setStarred(5, false);
      expect(calls, [
        'POST /index.php/apps/news/api/v1-3/items/5/read',
        'PUT /index.php/apps/news/api/v1-3/items/5/read',
        'POST /index.php/apps/news/api/v1-3/items/5/unstar',
        'PUT /index.php/apps/news/api/v1-3/items/5/unstar',
      ]);
    });

    test('Feed anlegen und Fehlermeldungen', () async {
      final s = _Server();
      final api = _api(s);
      final f = await api.addFeed('https://neu.de/rss', folderId: 2);
      expect(f.title, 'Neu');
      expect(s.bodies['POST /feeds'], {'url': 'https://neu.de/rss', 'folderId': 2});
      await expectLater(api.addFeed('https://doppelt.de/rss'), throwsA(isA<NewsException>().having((e) => e.message, 'm', contains('schon'))));
      s.failItems = 404;
      await expectLater(api.items(), throwsA(isA<NewsException>().having((e) => e.message, 'm', contains('nicht installiert'))));
      s.failItems = 401;
      await expectLater(api.items(), throwsA(isA<NewsException>().having((e) => e.message, 'm', contains('Anmeldung abgelehnt'))));
    });
  });

  test('Zwischenspeicher: speichern, laden, Grenzen', () async {
    final store = MemoryNewsStore();
    final c = NewsCache(store);
    c.putStructure([const NewsFolder(1, 'A')], [const NewsFeed(id: 3, title: 'F', url: 'u', folderId: 1, unread: 4)]);
    final items = [
      for (var i = 0; i < 150; i++) NewsItem(id: i, feedId: 3, title: 't$i', url: 'u', body: 'b' * 30000),
    ];
    c.putList('3:0:unread', items);
    for (var i = 0; i < 10; i++) {
      c.putList('k$i', items.take(1).toList());
    }
    expect(c.lists.length, NewsCache.maxLists);
    expect(c.lists.containsKey('3:0:unread'), isFalse, reason: 'älteste Liste fliegt raus');
    await c.save();
    final d = NewsCache(store);
    await d.load();
    expect(d.folders.single.name, 'A');
    expect(d.feeds.single.unread, 4);
    expect(d.lists['k9']!.items.single.body.length, NewsItem.maxCachedBody);
    d.updateItem(d.lists['k9']!.items.single.copyWith(starred: true));
    expect(d.lists['k9']!.items.single.starred, isTrue);
    expect(NewsCache(MemoryNewsStore('kaputt{')).hasStructure, isFalse);
  });

  Future<_Server> pumpNews(WidgetTester tester, {void Function(Uri)? onOpen, _Server? server}) async {
    tester.view.physicalSize = const Size(900, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final s = server ?? _Server();
    newsOpenUrl = (u) async {
      onOpen?.call(u);
      return true;
    };
    await tester.pumpWidget(MaterialApp(home: NewsPage(api: _api(s), store: MemoryNewsStore())));
    await tester.pumpAndSettle();
    return s;
  }

  testWidgets('Übersicht: Ordner des Servers, Feeds, Ungelesen-Zähler', (tester) async {
    await pumpNews(tester);
    expect(find.byKey(const Key('news-all')), findsOneWidget);
    expect(find.text('Nachrichten'), findsWidgets);
    expect(find.byKey(const Key('news-folder-1')), findsOneWidget);
    expect(find.byKey(const Key('news-folder-2')), findsOneWidget);
    // Feed ohne Ordner steht gleich sichtbar unter „Ohne Ordner“.
    expect(find.text('Ohne Ordner'), findsWidgets);
    expect(find.byKey(const Key('news-feed-13')), findsOneWidget);
    // Feeds im Ordner erst nach dem Aufklappen.
    expect(find.byKey(const Key('news-feed-11')), findsNothing);
    await tester.tap(find.byKey(const Key('news-folder-1')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('news-feed-11')), findsOneWidget);
    expect(find.byKey(const Key('news-feed-12')), findsOneWidget);
  });

  testWidgets('Feed öffnen, Artikel lesen, im Browser öffnen', (tester) async {
    Uri? opened;
    final s = await pumpNews(tester, onOpen: (u) => opened = u);
    await tester.tap(find.byKey(const Key('news-folder-1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('news-feed-11')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('news-item-100')), findsOneWidget);
    expect(find.byKey(const Key('news-item-99')), findsNothing, reason: 'anderer Feed');
    await tester.tap(find.byKey(const Key('news-item-100')));
    await tester.pumpAndSettle();
    Finder selectable(String t) => find.byWidgetPredicate((w) => w is SelectableText && w.data == t);
    expect(selectable('Hallo & willkommen'), findsOneWidget);
    expect(selectable('Zweiter Absatz'), findsOneWidget);
    expect(s.requests, contains('POST /items/100/read'), reason: 'Öffnen markiert als gelesen');
    expect(opened, isNull, reason: 'Browser nur auf Knopfdruck');
    await tester.tap(find.byKey(const Key('news-open-browser')));
    await tester.pump();
    expect(opened.toString(), 'https://t.de/a1');

    await tester.tap(find.byKey(const Key('news-article-star')));
    await tester.pump();
    expect(s.requests, contains('POST /items/100/star'));
  });

  testWidgets('Stern in der Liste, Gelesene einblenden, Stern-Ansicht', (tester) async {
    final s = await pumpNews(tester);
    await tester.tap(find.byKey(const Key('news-all')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('news-item-100')), findsOneWidget);
    expect(find.byKey(const Key('news-item-99')), findsOneWidget);
    await tester.tap(find.byKey(const Key('news-star-100')));
    await tester.pumpAndSettle();
    expect(s.requests, contains('POST /items/100/star'));
    await tester.tap(find.byKey(const Key('news-toggle-read')));
    await tester.pumpAndSettle();
    expect(s.requests.last, contains('getRead=true'));
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('news-starred')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('news-item-99')), findsOneWidget);
    expect(s.requests.last, contains('type=2'));
  });

  testWidgets('Feed hinzufügen in gewähltem Ordner', (tester) async {
    final s = await pumpNews(tester);
    await tester.tap(find.byKey(const Key('news-add')));
    await tester.pumpAndSettle();
    final ok = find.byKey(const Key('news-add-confirm'));
    expect(tester.widget<FilledButton>(ok).onPressed, isNull, reason: 'ohne gültige Adresse gesperrt');
    await tester.enterText(find.byKey(const Key('news-url')), 'kein feed');
    await tester.pump();
    expect(tester.widget<FilledButton>(ok).onPressed, isNull);
    await tester.enterText(find.byKey(const Key('news-url')), 'https://neu.de/rss');
    await tester.pump();
    await tester.tap(find.byKey(const Key('news-folder-pick')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Leer').last);
    await tester.pumpAndSettle();
    await tester.tap(ok);
    await tester.pumpAndSettle();
    expect(s.bodies['POST /feeds'], {'url': 'https://neu.de/rss', 'folderId': 2});
    expect(s.feeds.length, 4);
  });

  testWidgets('Feed löschen nur nach Bestätigung', (tester) async {
    final s = await pumpNews(tester);
    await tester.tap(find.byKey(const Key('news-feed-menu-13')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Feed löschen …'));
    await tester.pumpAndSettle();
    expect(s.requests.where((r) => r.startsWith('DELETE')), isEmpty);
    await tester.tap(find.text('Abbrechen'));
    await tester.pumpAndSettle();
    expect(s.requests.where((r) => r.startsWith('DELETE')), isEmpty);

    await tester.tap(find.byKey(const Key('news-feed-menu-13')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Feed löschen …'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('news-delete-confirm')));
    await tester.pumpAndSettle();
    expect(s.requests, contains('DELETE /feeds/13'));
    expect(find.byKey(const Key('news-feed-13')), findsNothing);
  });

  testWidgets('News-App fehlt: verständliche Meldung', (tester) async {
    final s = _Server()..failFolders = 404;
    await pumpNews(tester, server: s);
    expect(find.byKey(const Key('news-error')), findsOneWidget);
    expect(find.textContaining('nicht installiert'), findsOneWidget);
    final add = tester.widget<IconButton>(find.byKey(const Key('news-add')));
    expect(add.onPressed, isNull, reason: 'ohne Daten kein Anlegen');
  });

  test('API: alles gelesen, verschieben, umbenennen, Ordner', () async {
    final s = _Server();
    final api = _api(s);
    await api.markAllRead(NewsScope.folder, 1, 100);
    await api.markAllRead(NewsScope.feed, 11, 100);
    await api.markAllRead(NewsScope.all, 0, 100);
    await api.moveFeed(13, 2);
    await api.moveFeed(13, null);
    await api.renameFeed(13, ' Neuer Name ');
    expect(s.requests, [
      'POST /folders/1/read',
      'POST /feeds/11/read',
      'POST /items/read',
      'POST /feeds/13/move',
      'POST /feeds/13/move',
      'POST /feeds/13/rename',
    ]);
    expect(s.bodies['POST /folders/1/read'], {'newestItemId': 100});
    expect(s.bodies['POST /feeds/13/rename'], {'feedTitle': 'Neuer Name'});
    expect(s.bodies['POST /feeds/13/move'], {'folderId': null});

    final f = await api.createFolder(' Neu ');
    expect(f.name, 'Neu');
    await expectLater(api.createFolder('Leer'), throwsA(isA<NewsException>().having((e) => e.message, 'm', contains('Ordner mit diesem Namen'))));
    await api.renameFolder(2, 'Umbenannt');
    expect(s.requests.contains('PUT /folders/2'), isTrue);
    await api.deleteFolder(1);
    expect(s.feeds.map((e) => e['id']), [13], reason: 'Server löscht die Feeds des Ordners mit');
    final info = await api.feedsInfo();
    expect(info.newestItemId, 100);
  });

  Future<void> menu(WidgetTester tester, String key, String entry) async {
    await tester.tap(find.byKey(Key(key)));
    await tester.pumpAndSettle();
    await tester.tap(find.text(entry));
    await tester.pumpAndSettle();
  }

  testWidgets('Alle als gelesen: Ordner, Feed und Gesamtliste, jeweils nach Rückfrage', (tester) async {
    final s = await pumpNews(tester);
    await menu(tester, 'news-folder-menu-1', 'Alle als gelesen markieren');
    expect(find.textContaining('2 ungelesene Artikel in „Nachrichten“'), findsOneWidget);
    await tester.tap(find.text('Abbrechen'));
    await tester.pumpAndSettle();
    expect(s.requests.where((r) => r.contains('/read')), isEmpty);

    await menu(tester, 'news-folder-menu-1', 'Alle als gelesen markieren');
    await tester.tap(find.byKey(const Key('news-markall-confirm')));
    await tester.pumpAndSettle();
    expect(s.requests, contains('POST /folders/1/read'));
    expect(s.bodies['POST /folders/1/read'], {'newestItemId': 100});

    await menu(tester, 'news-feed-menu-13', 'Alle als gelesen markieren');
    await tester.tap(find.byKey(const Key('news-markall-confirm')));
    await tester.pumpAndSettle();
    expect(s.requests, contains('POST /feeds/13/read'));

    await menu(tester, 'news-all-menu', 'Alle als gelesen markieren');
    await tester.tap(find.byKey(const Key('news-markall-confirm')));
    await tester.pumpAndSettle();
    expect(s.requests, contains('POST /items/read'));
  });

  testWidgets('Ordner anlegen, umbenennen, löschen (mit Warnung)', (tester) async {
    final s = await pumpNews(tester);
    await tester.tap(find.byKey(const Key('news-add-folder')));
    await tester.pumpAndSettle();
    expect(tester.widget<FilledButton>(find.byKey(const Key('news-name-ok'))).onPressed, isNull);
    await tester.enterText(find.byKey(const Key('news-name')), 'Technik');
    await tester.pump();
    await tester.tap(find.byKey(const Key('news-name-ok')));
    await tester.pumpAndSettle();
    expect(s.bodies['POST /folders'], {'name': 'Technik'});
    expect(find.byKey(const Key('news-folder-7')), findsOneWidget);

    await menu(tester, 'news-folder-menu-2', 'Umbenennen …');
    await tester.enterText(find.byKey(const Key('news-name')), 'Bald leer');
    await tester.pump();
    await tester.tap(find.byKey(const Key('news-name-ok')));
    await tester.pumpAndSettle();
    expect(s.bodies['PUT /folders/2'], {'name': 'Bald leer'});
    expect(find.text('Bald leer'), findsOneWidget);

    // Ordner mit Feeds: Warnung nennt die Feeds, erst Bestätigung löscht.
    await menu(tester, 'news-folder-menu-1', 'Ordner löschen …');
    expect(find.textContaining('auch die 2 Feeds'), findsOneWidget);
    await tester.tap(find.text('Abbrechen'));
    await tester.pumpAndSettle();
    expect(s.requests.where((r) => r.startsWith('DELETE')), isEmpty);
    await menu(tester, 'news-folder-menu-1', 'Ordner löschen …');
    await tester.tap(find.byKey(const Key('news-folder-delete-confirm')));
    await tester.pumpAndSettle();
    expect(s.requests, contains('DELETE /folders/1'));
    expect(find.byKey(const Key('news-folder-1')), findsNothing);
    expect(s.feeds.map((e) => e['id']), [13]);
  });

  testWidgets('Feed umbenennen und verschieben', (tester) async {
    final s = await pumpNews(tester);
    await menu(tester, 'news-feed-menu-13', 'Umbenennen …');
    await tester.enterText(find.byKey(const Key('news-name')), 'Mein Blog');
    await tester.pump();
    await tester.tap(find.byKey(const Key('news-name-ok')));
    await tester.pumpAndSettle();
    expect(s.bodies['POST /feeds/13/rename'], {'feedTitle': 'Mein Blog'});

    await menu(tester, 'news-feed-menu-13', 'In anderen Ordner verschieben …');
    await tester.tap(find.byKey(const Key('news-move-2')));
    await tester.pumpAndSettle();
    expect(s.bodies['POST /feeds/13/move'], {'folderId': 2});
  });

  testWidgets('Ungelesen-Liste: gelesener Artikel verschwindet, „alle gelesen“ leert sie', (tester) async {
    final s = await pumpNews(tester);
    await tester.tap(find.byKey(const Key('news-all')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('news-item-100')));
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('news-item-100')), findsNothing);
    expect(find.byKey(const Key('news-item-99')), findsOneWidget);
    await tester.tap(find.byKey(const Key('news-list-markall')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('news-markall-confirm')));
    await tester.pumpAndSettle();
    expect(s.requests, contains('POST /items/read'));
    expect(find.byKey(const Key('news-item-99')), findsNothing);
  });
}
