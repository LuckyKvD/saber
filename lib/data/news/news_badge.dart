import 'package:saber/data/tasks/nextcloud_dav.dart';
import 'package:flutter/foundation.dart';
import 'package:saber/data/news/news_cache.dart';
import 'package:saber/data/news/nextcloud_news.dart';

/// Zahl der ungelesenen Nachrichten für das Symbol in der Lesestube.
/// null = noch unbekannt. Zuerst der Zwischenspeicher (sofort), dann ein
/// Abruf beim Server; Fehler (kein Netz, keine News-App) bleiben still.
class NewsBadge {
  NewsBadge._();

  static final ValueNotifier<int?> unread = ValueNotifier<int?>(null);

  static int sum(Iterable<NewsFeed> feeds) => feeds.fold(0, (s, f) => s + f.unread);

  static Future<void> refresh({NewsApi? api, NewsStore? store, bool network = true}) async {
    try {
      if (unread.value == null) {
        final cache = NewsCache(store ?? FileNewsStore());
        await cache.load();
        if (cache.hasStructure) unread.value = sum(cache.feeds);
      }
      if (!network) return;
      if (api == null) await NextcloudDav.waitReady();
      if (api == null && NewsApi.notReadyReason() != null) return;
      final info = await (api ?? NewsApi()).feedsInfo();
      unread.value = sum(info.feeds);
    } catch (_) {
      // Nur eine Anzeige: ohne Netz bleibt der letzte bekannte Stand stehen.
    }
  }
}
