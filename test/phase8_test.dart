import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:saber/data/bookmarks/bookmarks_api.dart';
import 'package:saber/data/bookmarks/bookmarks_cache.dart';
import 'package:saber/data/browser/link_router.dart';
import 'package:saber/data/flavor_config.dart';
import 'package:saber/data/translate/html_translate.dart';
import 'package:saber/data/translate/translator.dart';
import 'package:saber/pages/browser/bookmark_dialog.dart';

void main() {
  setUpAll(FlavorConfig.setupFromEnvironment);
  phase8b();
  phase8c();
  phase8d();
  phase8e();
  phase8f();
  group('DeepL', () {
    test('Server nach Schlüssel', () {
      expect(Translator.deeplUri('abc:fx').host, 'api-free.deepl.com');
      expect(Translator.deeplUri('abc').host, 'api.deepl.com');
    });

    test('Request-Body', () {
      expect(Translator.deeplBody(['a'], 'de'), {'text': ['a'], 'target_lang': 'DE'});
      expect(Translator.deeplBody(['a'], 'de', html: true)['tag_handling'], 'html');
    });

    test('Antwort und Fehler', () {
      final ok = jsonEncode({
        'translations': [
          {'text': 'Hallo'},
        ],
      });
      expect(Translator.parseDeepl(200, ok, 1), ['Hallo']);
      expect(() => Translator.parseDeepl(403, '', 1), throwsA(isA<TranslateException>()));
      expect(() => Translator.parseDeepl(456, '', 1), throwsA(isA<TranslateException>()));
      expect(() => Translator.parseDeepl(200, 'kaputt', 1), throwsA(isA<TranslateException>()));
      expect(() => Translator.parseDeepl(200, ok, 2), throwsA(isA<TranslateException>()));
    });

    test('translateAll schickt Auth-Header und teilt in 50er-Pakete', () async {
      final calls = <http.Request>[];
      final c = MockClient((r) async {
        calls.add(r);
        final n = (jsonDecode(r.body)['text'] as List).length;
        return http.Response(jsonEncode({'translations': [for (var i = 0; i < n; i++) {'text': 'x$i'}]}), 200);
      });
      final r = await Translator.translateAll([for (var i = 0; i < 120; i++) 't$i'], client: c, deeplKeyOverride: 'key:fx');
      expect(r.length, 120);
      expect(calls.length, 3);
      expect(calls.first.headers['Authorization'], 'DeepL-Auth-Key key:fx');
      expect(calls.first.url.host, 'api-free.deepl.com');
    });

    test('Deutsch-Erkennung', () {
      expect(Translator.looksGerman('Hallo Herr Müller, vielen Dank für die Nachricht und die Unterlagen, die wir erhalten haben.'), isTrue);
      expect(Translator.looksGerman('Dear Sir, please find the attached document for you and thank you for the time with this and that.'), isFalse);
    });
  });

  group('Lesezeichen-API', () {
    test('URL und Arrays', () {
      final api = BookmarksApi(base: Uri.parse('https://cloud.example/nc'), auth: 'Basic x');
      final u = api.uri('/bookmark', {'page': 0, 'tags': ['a', 'b c'], 'search': ['x']});
      expect(u.path, '/nc/index.php/apps/bookmarks/public/rest/v2/bookmark');
      expect(u.query, 'page=0&tags%5B%5D=a&tags%5B%5D=b+c&search%5B%5D=x');
    });

    test('list/create mit Mock', () async {
      final seen = <http.Request>[];
      final c = MockClient((r) async {
        seen.add(r);
        if (r.method == 'GET') {
          return http.Response(jsonEncode({'status': 'success', 'data': [
            {'id': 1, 'url': 'https://a.de', 'title': '', 'tags': ['t'], 'folders': [3]},
          ]}), 200);
        }
        return http.Response(jsonEncode({'status': 'success', 'item': {}, 'data': {'id': 9, 'url': 'https://b.de', 'title': 'B'}}), 200);
      });
      final api = BookmarksApi(client: c, base: Uri.parse('https://c.example'), auth: 'Basic x');
      final l = await api.list(search: 'foo bar');
      expect(l.single.title, 'https://a.de');
      expect(l.single.folders, [3]);
      expect(seen.first.headers['Authorization'], 'Basic x');
      final b = await api.create(url: 'https://b.de', title: 'B', tags: ['x']);
      expect(b.id, 9);
      expect(jsonDecode(seen.last.body)['tags'], ['x']);
    });

    test('Anlegen: der Server liefert das neue Lesezeichen unter „item“ (nicht „data“)', () async {
      final c = MockClient((r) async => http.Response(jsonEncode({'status': 'success', 'item': {'id': 12, 'url': 'https://n.de', 'title': 'N', 'tags': ['a'], 'folders': [-1]}}), 200));
      final api = BookmarksApi(client: c, base: Uri.parse('https://c.example'), auth: 'Basic x');
      final b = await api.create(url: 'https://n.de', title: 'N', tags: ['a']);
      expect(b.id, 12);
      expect(b.tags, ['a']);
    });

    test('patch sendet nur geänderte Felder', () async {
      http.Request? seen;
      final c = MockClient((r) async {
        seen = r;
        return http.Response(jsonEncode({'status': 'success', 'data': {'id': 5, 'url': 'https://a.de', 'title': 'T'}}), 200);
      });
      final api = BookmarksApi(client: c, base: Uri.parse('https://c.example'), auth: 'Basic x');
      await api.patch(5, folders: [7]);
      expect(seen!.method, 'PUT');
      expect(jsonDecode(seen!.body), {'folders': [7]});
      await api.patch(5, title: 'Neu', folders: []);
      expect(jsonDecode(seen!.body), {'title': 'Neu', 'folders': [-1]});
    });

    test('Fehlertext enthält Serverantwort', () {
      expect(
        () => BookmarksApi.parse(400, '{"status":"error","data":["Invalid URL"]}'),
        throwsA(predicate((e) => e is BookmarkException && e.message.contains('Invalid URL'))),
      );
      expect(
        () => BookmarksApi.parse(400, '<html><body>Bad</body></html>'),
        throwsA(predicate((e) => e is BookmarkException && e.message.contains('Bad'))),
      );
    });

    test('Fehlerfälle', () {
      expect(() => BookmarksApi.parse(401, ''), throwsA(isA<BookmarkException>()));
      expect(() => BookmarksApi.parse(404, ''), throwsA(isA<BookmarkException>()));
      expect(() => BookmarksApi.parse(200, '{"status":"error","data":"nope"}'), throwsA(isA<BookmarkException>()));
      expect(() => BookmarksApi.parse(200, 'x'), throwsA(isA<BookmarkException>()));
    });

    test('Ordnerbaum und Tags', () {
      final tree = [BookmarkFolder(1, 'A', -1, [BookmarkFolder(2, 'B', 1)])];
      expect(flattenFolders(tree).map((f) => f.title), ['A', '  B']);
      expect(parseTags(' a, b ,A,, c'), ['a', 'b', 'c']);
    });
  });

  group('Browser-Eingabe', () {
    test('Adresse oder Suche', () {
      expect(BrowserInput.resolve('example.com/x').toString(), 'https://example.com/x');
      expect(BrowserInput.resolve('http://a.de').toString(), 'http://a.de');
      expect(BrowserInput.resolve('wetter berlin').toString(), 'https://duckduckgo.com/?q=wetter+berlin');
      expect(BrowserInput.resolve('hallo').toString(), startsWith('https://duckduckgo.com/'));
      expect(BrowserInput.resolve('').toString(), 'about:blank');
    });

    test('Link-Routing', () {
      expect(BrowserInput.openInFeder(Uri.parse('https://a.de'), pref: true), isTrue);
      expect(BrowserInput.openInFeder(Uri.parse('https://a.de'), pref: false), isFalse);
      expect(BrowserInput.openInFeder(Uri.parse('mailto:a@b.de'), pref: true), isFalse);
    });

    test('JS-Ergebnis auspacken', () {
      final inner = jsonEncode(['a', 'b']);
      expect(BrowserInput.unwrapJs(jsonEncode(inner)), ['a', 'b']);
      expect(BrowserInput.unwrapJs(inner), ['a', 'b']);
      expect(BrowserInput.unwrapJs('plain'), 'plain');
    });
  });
}

// ---- Lesezeichen-Cache, Suchmaschinen
void phase8b() {
  group('Lesezeichen-Cache', () {
    final tree = [
      BookmarkFolder(1, 'A', -1, [BookmarkFolder(2, 'B', 1, [BookmarkFolder(3, 'C', 2)])]),
      BookmarkFolder(4, 'D', -1),
    ];
    final marks = [
      const Bookmark(id: 10, url: 'u1', title: 't1', folders: [-1]),
      const Bookmark(id: 11, url: 'u2', title: 't2', folders: [2]),
      const Bookmark(id: 12, url: 'u3', title: 't3', folders: [2, 4]),
      const Bookmark(id: 13, url: 'u4', title: 't4'),
    ];
    final c = BookmarksCache.instance..setData(marks, tree);

    test('Inhalt eines Ordners wird lokal gefiltert', () {
      expect(c.inFolder(2).map((b) => b.id), [11, 12]);
      expect(c.inFolder(4).map((b) => b.id), [12]);
      expect(c.inFolder(-1).map((b) => b.id), [10, 13]);
      expect(c.inFolder(3), isEmpty);
    });

    test('Unterordner, Pfad, Nachfahren', () {
      expect(c.subfolders(-1).map((f) => f.id), [1, 4]);
      expect(c.subfolders(1).map((f) => f.id), [2]);
      expect(c.pathTo(3).map((f) => f.title), ['A', 'B', 'C']);
      expect(c.descendants(1), {1, 2, 3});
    });
  });

  test('Suchmaschinen', () {
    expect(BrowserInput.resolve('hallo welt', engine: 'google').toString(), 'https://www.google.com/search?q=hallo+welt');
    expect(BrowserInput.resolve('hallo welt', engine: 'unbekannt').host, 'duckduckgo.com');
    expect(BrowserInput.resolve('a.de', engine: 'google').toString(), 'https://a.de');
  });
}

void phase8c() {
  test('Tabs merken: höchstens 10, nur Web, aktueller Tab bleibt', () {
    final urls = ['https://a.de', 'about:blank', 'https://b.de', for (var i = 0; i < 12; i++) 'https://x$i.de'];
    final s = BrowserInput.encodeTabs(urls, 2);
    final d = BrowserInput.decodeTabs(s);
    expect(d.urls.length, 10);
    expect(d.urls[d.current], 'https://b.de');
    expect(BrowserInput.decodeTabs('kaputt').urls, isEmpty);
    expect(BrowserInput.decodeTabs('').current, 0);
  });
}

void phase8d() {
  test('HTML-Übersetzung: Bilddaten werden geschützt und wiederhergestellt', () {
    const html = '<p style="color:red">Hello</p><img src="data:image/png;base64,AAAA=="><img src=\'data:image/svg+xml;base64,BBBB\'>';
    final m = MaskedHtml.mask(html);
    expect(m.html.contains('base64'), isFalse);
    expect(m.parts.length, 2);
    final back = m.restore(m.html.replaceFirst('Hello', 'Hallo'));
    expect(back, html.replaceFirst('Hello', 'Hallo'));
  });

  test('KI-Antwort mit Marken wird zerlegt', () {
    expect(Translator.parseAiChunk('[[0]]\nEins\n[[1]]\nZwei\nzeilig', 3), ['Eins', 'Zwei\nzeilig', null]);
    expect(() => Translator.parseAiChunk('ohne Marken', 1), throwsA(isA<TranslateException>()));
  });

  test('DeepL-Body mit HTML', () {
    expect(Translator.deeplBody(['<p>x</p>'], 'de', html: true), {'text': ['<p>x</p>'], 'target_lang': 'DE', 'tag_handling': 'html'});
  });
}

void phase8e() {
  test('Browser-JS: Zahlen eingesetzt, Übersetzungen JSON-kodiert', () {
    expect(BrowserInput.extractJs(max: 150, nearOnly: true), contains('})(150, true)'));
    final js = BrowserInput.applyJs({'He said "hi"': 'Er sagte "hallo"\n'});
    expect(js, contains(r'"He said \"hi\""'));
    expect(js, contains('MutationObserver'));
  });

  test('Zielsprachen', () {
    expect(Translator.languages.keys, contains('EN-GB'));
    expect(Translator.target, 'DE');
  });
}

void phase8f() {
  test('Reihenfolge: Server-Antwort mit Unterebenen', () {
    final out = <int, List<OrderItem>>{};
    BookmarksApi.parseOrder([
      {'type': 'folder', 'id': 4, 'children': [{'type': 'bookmark', 'id': 9}]},
      {'type': 'bookmark', 'id': 10},
      {'type': 'folder', 'id': 1},
    ], -1, out);
    expect(out[-1]!.map((e) => e.id), [4, 10, 1]);
    expect(out[4]!.single, const OrderItem('bookmark', 9));
  });

  test('Cache sortiert nach Reihenfolge, Unbekannte hinten', () {
    final c = BookmarksCache.instance;
    c.setData(const [], [BookmarkFolder(1, 'A', -1), BookmarkFolder(2, 'B', -1), BookmarkFolder(3, 'Lesen', -1)]);
    c.order = {-1: const [OrderItem('folder', 3), OrderItem('folder', 1)]};
    expect(c.subfolders(-1).map((f) => f.title), ['Lesen', 'A', 'B']);
    c.order = const {};
    expect(c.subfolders(-1).map((f) => f.title), ['A', 'B', 'Lesen']);
  });
}
