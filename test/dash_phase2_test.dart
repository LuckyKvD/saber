import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/dash/dash_defaults.dart';
import 'package:saber/data/dash/dash_layout.dart';
import 'package:saber/data/news/news_cache.dart';
import 'package:saber/data/news/nextcloud_news.dart';
import 'package:saber/pages/home/dash/dash_host.dart';
import 'package:saber/pages/home/dash/dash_registry.dart';
import 'package:saber/pages/home/dash/dash_widgets.dart';

import 'dash_test_support.dart';

DashItem _item(String type, {Map<String, dynamic> settings = const {}}) => DashItem(id: '$type-1', type: type, x: 0, y: 0, w: 4, h: 6, settings: settings);

Future<FakeHost> _show(WidgetTester t, DashItem item, {int w = 4, int h = 6, FakeHost? host}) async {
  final hst = host ?? FakeHost();
  await t.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (c) {
            hst.ctx = c;
            return SizedBox(width: 120.0 * w, height: 88.0 * h, child: DashRegistry.byId(item.type)!.builder(c, hst, item, DashSize(w, h)));
          },
        ),
      ),
    ),
  );
  await t.pumpAndSettle();
  return hst;
}

NewsItem _news(int id, int feed, String title, int minutesAgo, {bool unread = true}) =>
    NewsItem(id: id, feedId: feed, title: title, url: 'u', body: '', unread: unread, published: DateTime.now().subtract(Duration(minutes: minutesAgo)));

void main() {
  setUpAll(registerDashForTests);

  test('Phase-2-Typen sind angemeldet, Größen sind stimmig', () {
    for (final id in [DashTypes.news, DashTypes.dokument, DashTypes.tabelle, DashTypes.tag]) {
      final t = DashRegistry.byId(id);
      expect(t, isNotNull, reason: id);
      expect(t!.minW <= t.defW && t.defW <= t.maxW, isTrue, reason: id);
      expect(t.minH <= t.defH && t.defH <= t.maxH, isTrue, reason: id);
    }
  });

  group('Zellbereich', () {
    test('Bereiche und Einzelzellen', () {
      expect(dashParseRange('B2:D9'), (c1: 1, r1: 1, c2: 3, r2: 8));
      expect(dashParseRange('c5'), (c1: 2, r1: 4, c2: 2, r2: 4));
      expect(dashParseRange(r'$A$1:$B$2'), (c1: 0, r1: 0, c2: 1, r2: 1));
    });
    test('verkehrte Ecken werden geordnet, Unsinn ergibt null', () {
      expect(dashParseRange('D9:B2'), (c1: 1, r1: 1, c2: 3, r2: 8));
      expect(dashParseRange(''), isNull);
      expect(dashParseRange('A1:B2:C3'), isNull);
      expect(dashParseRange('hallo'), isNull);
    });
  });

  group('Tagesübersicht', () {
    testWidgets('groß: Termine, Aufgaben, Anrufe', (t) async {
      final h = await _show(t, _item(DashTypes.tag), h: 10);
      expect(find.text('Besprechung Vorstand'), findsOneWidget);
      expect(find.text('Protokoll schreiben'), findsOneWidget);
      expect(find.text('Anna Schmidt'), findsOneWidget);
      expect(find.text('Zahnarzt'), findsNothing, reason: 'morgen, nicht heute');
      expect(find.text('Müll rausbringen'), findsNothing, reason: 'erst morgen fällig');
      await t.tap(find.text('Protokoll schreiben'));
      expect(h.calls_, contains('editTask:Protokoll schreiben'));
      expect(h.calls_.where((c) => c.startsWith('complete:')), isEmpty, reason: 'Antippen erledigt nicht');
      await t.tap(find.byKey(const Key('agenda-task-check-Protokoll schreiben')));
      expect(h.calls_, contains('complete:Protokoll schreiben'));
    });

    testWidgets('kompakt: Zähler statt Liste, ohne Überlauf', (t) async {
      await _show(t, _item(DashTypes.tag), w: 3, h: 2);
      expect(find.textContaining('1 Termin'), findsOneWidget);
      expect(find.text('Protokoll schreiben'), findsNothing);
      expect(t.takeException(), isNull);
    });

    testWidgets('ohne Anrufberechtigung keine Anrufe', (t) async {
      final h = FakeHost()..callsAllowed = false;
      await _show(t, _item(DashTypes.tag), host: h);
      expect(find.text('Anna Schmidt'), findsNothing);
    });
  });

  group('News', () {
    setUp(() {
      dashNewsFetch = (_) async => null;
    });

    Future<void> fill(MemoryNewsStore s) async {
      final c = NewsCache(s);
      c.putStructure(const [], const [NewsFeed(id: 1, title: 'Heise', url: 'a'), NewsFeed(id: 2, title: 'Spiegel', url: 'b')]);
      c.putList('3:0:unread', [_news(1, 1, 'Alt', 300), _news(2, 2, 'Neu', 5), _news(3, 1, 'Mitte', 60), _news(4, 2, 'Gelesen', 10, unread: false)]);
      await c.save();
    }

    testWidgets('neueste zuerst, Gelesenes verborgen', (t) async {
      final s = MemoryNewsStore();
      await fill(s);
      dashNewsStore = () => s;
      await _show(t, _item(DashTypes.news));
      expect(find.text('Gelesen'), findsNothing);
      final y = [for (final n in ['Neu', 'Mitte', 'Alt']) t.getTopLeft(find.text(n)).dy];
      expect(y[0] < y[1] && y[1] < y[2], isTrue, reason: 'Reihenfolge nach Datum: $y');
    });

    testWidgets('Quellen-Filter und Anzahl', (t) async {
      final s = MemoryNewsStore();
      await fill(s);
      dashNewsStore = () => s;
      await _show(t, _item(DashTypes.news, settings: {'feeds': ['1'], 'anzahl': 1}));
      expect(find.text('Mitte'), findsOneWidget);
      expect(find.text('Alt'), findsNothing);
      expect(find.text('Neu'), findsNothing);
    });

    testWidgets('auch Gelesenes, wenn „ungelesen“ aus', (t) async {
      final s = MemoryNewsStore();
      await fill(s);
      dashNewsStore = () => s;
      await _show(t, _item(DashTypes.news, settings: {'ungelesen': false}));
      expect(find.text('Gelesen'), findsOneWidget);
    });

    testWidgets('Vorschaubild aus dem Feed steht vorn, Artikel ohne Bild zeigen keins', (t) async {
      final s = MemoryNewsStore();
      final c = NewsCache(s);
      c.putStructure(const [], const [NewsFeed(id: 1, title: 'Heise', url: 'a')]);
      c.putList('3:0:unread', [
        NewsItem(id: 1, feedId: 1, title: 'Mit Bild', url: 'u', body: '<p>x</p><img src="https://x.de/a.jpg">', published: DateTime.now()),
        NewsItem(id: 2, feedId: 1, title: 'Ohne Bild', url: 'u', body: '<p>nur Text</p>', published: DateTime.now().subtract(const Duration(minutes: 5))),
      ]);
      await c.save();
      dashNewsStore = () => s;
      await _show(t, _item(DashTypes.news));
      expect(find.byKey(const Key('dash-news-thumb-1')), findsOneWidget);
      expect(find.byKey(const Key('dash-news-thumb-2')), findsNothing);
    });

    testWidgets('Tippen öffnet genau den angetippten Artikel', (t) async {
      final s = MemoryNewsStore();
      await fill(s);
      dashNewsStore = () => s;
      final opened = <String>[];
      final old = dashNewsOpen;
      addTearDown(() => dashNewsOpen = old);
      dashNewsOpen = (ctx, item, feed) async {
        opened.add('${item.id}:${item.title}:$feed');
        return null;
      };
      await _show(t, _item(DashTypes.news));
      await t.tap(find.text('Mitte'));
      await t.pump();
      expect(opened, ['3:Mitte:Heise']);
    });

    testWidgets('leerer Zwischenspeicher: Hinweis statt Absturz', (t) async {
      dashNewsStore = MemoryNewsStore.new;
      await _show(t, _item(DashTypes.news));
      expect(find.byKey(const Key('dash-news-empty')), findsOneWidget);
    });

    testWidgets('kompakt: Anzahl und neuester Titel', (t) async {
      final s = MemoryNewsStore();
      await fill(s);
      dashNewsStore = () => s;
      await _show(t, _item(DashTypes.news), w: 3, h: 2);
      expect(find.text('3 Nachrichten'), findsOneWidget);
      expect(find.text('Neu'), findsOneWidget);
      expect(t.takeException(), isNull);
    });
  });

  group('Dokument', () {
    testWidgets('ohne Auswahl: Wählen-Kachel öffnet die Einstellungen', (t) async {
      final h = await _show(t, _item(DashTypes.dokument));
      await t.tap(find.byKey(const Key('dash-pick')));
      expect(h.configured, ['dokument-1']);
    });

    testWidgets('zeigt Titel und Text', (t) async {
      dashDocText = (_) async => 'Erste Zeile\nZweite Zeile';
      await _show(t, _item(DashTypes.dokument, settings: {'pfad': 'ablage:a1/Brief.fdoc'}));
      expect(find.text('Brief'), findsOneWidget);
      expect(find.textContaining('Erste Zeile'), findsOneWidget);
    });

    testWidgets('fehlende Datei: Hinweis', (t) async {
      dashDocText = (_) async => null;
      await _show(t, _item(DashTypes.dokument, settings: {'pfad': '/Dokumente/weg'}));
      expect(find.textContaining('nicht gefunden'), findsOneWidget);
      expect(t.takeException(), isNull);
    });

    testWidgets('kompakt: erste Zeile und Länge', (t) async {
      dashDocText = (_) async => 'Hallo\nWelt';
      await _show(t, _item(DashTypes.dokument, settings: {'pfad': '/Dokumente/K'}), w: 2, h: 2);
      expect(find.text('Hallo'), findsOneWidget);
      expect(find.textContaining('Zeichen'), findsOneWidget);
    });
  });

  group('Tabelle', () {
    testWidgets('zeigt Zellwerte des Bereichs', (t) async {
      String? askedRange;
      dashSheetCells = (p, r) async {
        askedRange = r;
        return [
          ['Name', 'Betrag'],
          ['Miete', '850'],
        ];
      };
      await _show(t, _item(DashTypes.tabelle, settings: {'pfad': '/Tabellen/Budget', 'bereich': 'A1:B2'}));
      expect(askedRange, 'A1:B2');
      expect(find.text('Budget'), findsOneWidget);
      expect(find.text('Miete'), findsOneWidget);
      expect(find.text('850'), findsOneWidget);
    });

    testWidgets('fehlende Tabelle: Hinweis', (t) async {
      dashSheetCells = (_, _) async => null;
      await _show(t, _item(DashTypes.tabelle, settings: {'pfad': '/Tabellen/weg'}));
      expect(find.textContaining('nicht gefunden'), findsOneWidget);
    });

    testWidgets('kompakt: Zellanzahl', (t) async {
      dashSheetCells = (_, _) async => [
        ['a', 'b', 'c'],
        ['d', 'e', 'f'],
      ];
      await _show(t, _item(DashTypes.tabelle, settings: {'pfad': '/Tabellen/K'}), w: 3, h: 2);
      expect(find.text('2 × 3 Zellen'), findsOneWidget);
    });

    testWidgets('große Tabelle: nur sichtbare Zeilen werden gebaut', (t) async {
      dashSheetCells = (_, _) async => [for (var r = 0; r < 60; r++) ['z$r', '$r']];
      await _show(t, _item(DashTypes.tabelle, settings: {'pfad': '/Tabellen/Gross'}));
      expect(find.text('z0'), findsOneWidget);
      expect(find.text('z59'), findsNothing, reason: 'lazy');
    });
  });
}
