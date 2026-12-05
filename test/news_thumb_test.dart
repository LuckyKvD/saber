import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/news/news_html.dart';
import 'package:saber/data/news/nextcloud_news.dart';
import 'package:saber/pages/news/news_thumb.dart';

NewsItem _item({String body = '', String thumb = '', String enc = ''}) =>
    NewsItem(id: 1, feedId: 1, title: 't', url: 'u', body: body, thumbnail: thumb, enclosureImage: enc);

void main() {
  group('Erstes Bild im Artikeltext', () {
    test('nimmt das erste Bild, macht http zu https und ergänzt //', () {
      expect(NewsHtml.firstImage('<p>a</p><img src="http://x.de/a.jpg"><img src="https://x.de/b.jpg">'), 'https://x.de/a.jpg');
      expect(NewsHtml.firstImage('<img src="//cdn.x.de/a.png">'), 'https://cdn.x.de/a.png');
    });

    test('überspringt 1-Pixel-Zählbilder und eingebettete Daten', () {
      expect(
        NewsHtml.firstImage('<img src="https://t.de/p.gif" width="1" height="1"><img src="data:image/png;base64,AAA"><img src="https://x.de/echt.jpg" width="640">'),
        'https://x.de/echt.jpg',
      );
    });

    test('Breite 100 oder 1000 zählt nicht als Pixel; data-src wird gelesen', () {
      expect(NewsHtml.firstImage('<img width="100" src="https://x.de/a.jpg">'), 'https://x.de/a.jpg');
      expect(NewsHtml.firstImage('<img data-src="https://x.de/lazy.jpg" src="">'), 'https://x.de/lazy.jpg');
    });

    test('kein Bild: null', () {
      expect(NewsHtml.firstImage('<p>nur Text</p>'), isNull);
      expect(NewsHtml.firstImage(''), isNull);
    });
  });

  group('Vorschaubild eines Artikels', () {
    test('Reihenfolge: Feed-Vorschaubild, Bildanhang, erstes Bild im Text', () {
      final body = '<img src="https://x.de/text.jpg">';
      expect(_item(body: body, thumb: 'https://x.de/thumb.jpg', enc: 'https://x.de/enc.jpg').previewImage, 'https://x.de/thumb.jpg');
      expect(_item(body: body, enc: 'https://x.de/enc.jpg').previewImage, 'https://x.de/enc.jpg');
      expect(_item(body: body).previewImage, 'https://x.de/text.jpg');
      expect(_item(body: 'ohne').previewImage, '');
    });

    test('Bildanhang überlebt den Zwischenspeicher; Nicht-Bilder werden ignoriert', () {
      final back = NewsItem.fromJson(_item(enc: 'https://x.de/e.jpg').toJson());
      expect(back.enclosureImage, 'https://x.de/e.jpg');
      final audio = NewsItem.fromJson({'id': 1, 'enclosureLink': 'https://x.de/a.mp3', 'enclosureMime': 'audio/mpeg'});
      expect(audio.enclosureImage, '');
      final api = NewsItem.fromJson({'id': 2, 'enclosureLink': 'https://x.de/b.jpg', 'enclosureMime': 'image/jpeg'});
      expect(api.previewImage, 'https://x.de/b.jpg');
    });

    test('copyWith behält die Bilder', () {
      final i = _item(thumb: 'https://x.de/t.jpg', enc: 'https://x.de/e.jpg').copyWith(unread: false);
      expect(i.thumbnail, 'https://x.de/t.jpg');
      expect(i.enclosureImage, 'https://x.de/e.jpg');
    });
  });

  testWidgets('Vorschaubild: Ladefehler zeigt eine ruhige Fläche, keine Fehlermeldung', (t) async {
    await t.pumpWidget(const MaterialApp(home: Scaffold(body: NewsThumb(url: 'https://nicht.da/x.jpg', size: 64))));
    await t.pumpAndSettle();
    expect(find.byType(NewsThumb), findsOneWidget);
    expect(t.takeException(), isNull);
  });
}
