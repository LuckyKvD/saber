import 'package:saber/data/agenda_changes.dart';
import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';
import 'package:saber/data/news/nextcloud_news.dart';

/// Ablage des Zwischenspeichers (Datei auf dem Gerät, in Tests im Speicher).
abstract class NewsStore {
  Future<String?> read();
  Future<void> write(String json);
}

class FileNewsStore implements NewsStore {
  Future<File> _file() async {
    final dir = await getApplicationSupportDirectory();
    return File('${dir.path}/news_cache.json');
  }

  @override
  Future<String?> read() async {
    try {
      final f = await _file();
      return await f.exists() ? await f.readAsString() : null;
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> write(String json) async {
    try {
      await (await _file()).writeAsString(json);
    } catch (_) {
      // Zwischenspeicher ist nur eine Hilfe; Schreibfehler sind unkritisch.
    }
  }
}

class MemoryNewsStore implements NewsStore {
  MemoryNewsStore([this.data]);
  String? data;
  @override
  Future<String?> read() async => data;
  @override
  Future<void> write(String json) async => data = json;
}

/// Zuletzt geladene Ordner, Feeds und Artikellisten, damit die Nachrichten
/// auch ohne Netz da sind. Pro Liste höchstens [maxItems] Artikel.
class NewsCache {
  NewsCache(this.store);
  final NewsStore store;

  static const maxItems = 100;
  static const maxLists = 8;

  List<NewsFolder> folders = [];
  List<NewsFeed> feeds = [];
  int structureTime = 0;

  /// Neueste bekannte Artikel-Id (für „alle als gelesen“).
  int newestItemId = 0;
  final Map<String, ({int time, List<NewsItem> items})> lists = {};

  bool get hasStructure => structureTime > 0;

  Future<void> load() async {
    final s = await store.read();
    if (s == null || s.isEmpty) return;
    try {
      final j = jsonDecode(s) as Map<String, dynamic>;
      folders = [for (final e in (j['folders'] as List? ?? const [])) NewsFolder.fromJson(e as Map<String, dynamic>)];
      feeds = [for (final e in (j['feeds'] as List? ?? const [])) NewsFeed.fromJson(e as Map<String, dynamic>)];
      structureTime = (j['time'] as num?)?.toInt() ?? 0;
      newestItemId = (j['newest'] as num?)?.toInt() ?? 0;
      lists.clear();
      final l = j['lists'] as Map<String, dynamic>? ?? const {};
      for (final e in l.entries) {
        final v = e.value as Map<String, dynamic>;
        lists[e.key] = (
          time: (v['time'] as num?)?.toInt() ?? 0,
          items: [for (final i in (v['items'] as List? ?? const [])) NewsItem.fromJson(i as Map<String, dynamic>)],
        );
      }
    } catch (_) {
      // Unlesbarer Zwischenspeicher wird ignoriert und neu aufgebaut.
      folders = [];
      feeds = [];
      structureTime = 0;
      lists.clear();
    }
  }

  Future<void> save() async {
    await store.write(jsonEncode({
    'time': structureTime,
    'newest': newestItemId,
    'folders': [for (final f in folders) f.toJson()],
    'feeds': [for (final f in feeds) f.toJson()],
    'lists': {
      for (final e in lists.entries)
        e.key: {'time': e.value.time, 'items': [for (final i in e.value.items) i.toJson()]},
    },
  }));
    AgendaChanges.news.value++;
  }

  void putStructure(List<NewsFolder> fo, List<NewsFeed> fe, {int? newest}) {
    folders = fo;
    feeds = fe;
    if (newest != null) newestItemId = newest;
    structureTime = DateTime.now().millisecondsSinceEpoch;
  }

  void putList(String key, List<NewsItem> items) {
    lists.remove(key);
    lists[key] = (time: DateTime.now().millisecondsSinceEpoch, items: items.take(maxItems).toList());
    while (lists.length > maxLists) {
      lists.remove(lists.keys.first);
    }
  }

  /// Ändert einen Artikel in allen gemerkten Listen (nach Gelesen/Stern).
  void updateItem(NewsItem item) {
    for (final k in lists.keys.toList()) {
      final v = lists[k]!;
      lists[k] = (time: v.time, items: [for (final i in v.items) i.id == item.id ? item : i]);
    }
  }
}
