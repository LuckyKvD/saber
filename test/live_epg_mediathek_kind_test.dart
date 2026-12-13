import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/kino/live_epg.dart';
import 'package:saber/data/kino/mediathek.dart';
import 'package:saber/data/kino/mediathek_kind.dart';

MediathekItem _i(String title, {String topic = '', String channel = 'ARD', int minutes = 45, int ts = 1700000000}) => MediathekItem(
  id: '$channel|$title|$ts',
  channel: channel,
  topic: topic,
  title: title,
  duration: minutes * 60,
  timestamp: ts,
  url: 'https://x.de/a.mp4',
);

void main() {
  group('Live-Programminfo', () {
    final now = DateTime.utc(2026, 12, 13, 20, 30);
    const one = '{"shows":[{"title":"Tagesschau","subtitle":"Nachrichten","startTime":"2026-12-13T20:00:00.000Z","endTime":"2026-12-13T20:15:00.000Z"},'
        '{"title":"Tatort","startTime":"2026-12-13T20:15:00.000Z","endTime":"2026-12-13T21:45:00.000Z"}]}';

    test('nimmt die Sendung, die jetzt läuft, samt Fortschritt', () {
      final n = LiveEpg.parse(one, now)!;
      expect(n.title, 'Tatort');
      expect(n.runningAt(now), isTrue);
      expect(n.progress(now), closeTo(15 / 90, 0.001));
    });

    test('ohne laufende Sendung die erste, kaputte Antworten ergeben null', () {
      expect(LiveEpg.parse(one, DateTime.utc(2030))!.title, 'Tagesschau');
      expect(LiveEpg.parse('kaputt', now), isNull);
      expect(LiveEpg.parse('{"shows":[]}', now), isNull);
      expect(LiveEpg.parse('{"shows":[{"title":"","startTime":"x","endTime":"y"}]}', now), isNull);
    });

    test('Sender-Kennungen nach Namen der Startliste', () {
      expect(LiveEpg.idFor('Das Erste'), 'das_erste');
      expect(LiveEpg.idFor(' ZDFneo '), 'zdf_neo');
      expect(LiveEpg.idFor('3sat'), 'dreisat');
      expect(LiveEpg.idFor('Mein eigener Sender'), isNull);
    });

    test('Feed holt je Sender einmal und meldet Änderungen', () async {
      final asked = <String>[];
      final feed = LiveEpgFeed(fetcher: (id) async {
        asked.add(id);
        return id == 'zdf' ? NowShow(title: 'heute', start: now, end: now.add(const Duration(minutes: 10))) : null;
      });
      var notified = 0;
      feed.addListener(() => notified++);
      await feed.refresh(['ZDF', 'zdf', 'Eigener']);
      expect(asked, ['zdf']);
      expect(feed.of('ZDF')!.title, 'heute');
      expect(feed.of('Eigener'), isNull);
      expect(notified, 1);
      feed.dispose();
    });
  });

  group('Art und Ordnung', () {
    test('Einordnung nach Länge und Wörtern', () {
      expect(MediathekKind.of(_i('Tatort: Süße Rache', topic: 'Tatort', minutes: 90)), MediathekKind.film);
      expect(MediathekKind.of(_i('Ein Fall (3/6)', topic: 'Krimiserie', minutes: 45)), MediathekKind.series);
      expect(MediathekKind.of(_i('Folge 12', topic: 'Rote Rosen', minutes: 50)), MediathekKind.series);
      expect(MediathekKind.of(_i('Wilder Norden', topic: 'Terra X', minutes: 43)), MediathekKind.doku);
      expect(MediathekKind.of(_i('tagesschau 20:00 Uhr', topic: 'tagesschau', minutes: 15)), MediathekKind.news);
      expect(MediathekKind.of(_i('Pumuckl', topic: 'Kinder', channel: 'KiKA', minutes: 25)), MediathekKind.kids);
      expect(MediathekKind.of(_i('Clip', topic: 'Clip', minutes: 3)), MediathekKind.other);
    });

    test('Gruppieren nach Sender: Überschriften mit Anzahl, neueste zuerst', () {
      final rows = MediathekLayout.build([
        _i('a', channel: 'ZDF', ts: 10),
        _i('b', channel: 'ARD', ts: 20),
        _i('c', channel: 'ARD', ts: 30),
      ], group: MediathekGroup.channel);
      expect(rows.map((r) => r.header ?? r.item!.title), ['ARD (2)', 'c', 'b', 'ZDF (1)', 'a']);
    });

    test('Filter nach Art blendet anderes aus', () {
      final rows = MediathekLayout.build([
        _i('Film', topic: 'Kino', minutes: 100),
        _i('Doku', topic: 'Reportage', minutes: 30),
      ], kind: MediathekKind.doku);
      expect(rows.where((r) => r.item != null).map((r) => r.item!.title), ['Doku']);
    });

    test('Nach Datum: Heute und Gestern als Überschrift', () {
      final now = DateTime(2026, 12, 13, 12);
      int ts(DateTime d) => d.millisecondsSinceEpoch ~/ 1000;
      final rows = MediathekLayout.build([
        _i('heute', ts: ts(DateTime(2026, 12, 13, 8))),
        _i('gestern', ts: ts(DateTime(2026, 12, 12, 8))),
      ], now: now);
      expect(rows.where((r) => r.header != null).map((r) => r.header), ['Heute (1)', 'Gestern (1)']);
    });
  });
}
