import 'package:saber/data/prefs.dart';
import 'package:saber/data/tasks/contact_groups.dart';
import 'package:saber/data/tasks/dav_contacts.dart';
import 'package:saber/data/tasks/nextcloud_dav.dart';

/// Favoriten liegen als Markierung (Kategorie) im Kontakt in Nextcloud, damit alle Geräte
/// dieselben Favoriten sehen. Die frühere Geräteliste (`dashFavContacts`) wird dorthin übernommen.
abstract class ContactFavorites {
  /// Kategorie, die Feder neu setzt. Erkannt werden außerdem „starred“ u. ä. (siehe `DavContact.favMarkers`).
  static const marker = 'Favoriten';

  /// Setzt oder entfernt die Markierung. Gibt die Namen zurück, bei denen es nicht ging.
  static Future<List<String>> set(List<DavContact> list, bool fav) async {
    final failed = <String>[];
    for (final c in list) {
      if (fav == c.markedFavorite) continue;
      try {
        await NextcloudDav.transformContactCard(
          c,
          (t) => fav ? ContactGroups.rewriteCategories(t, add: {marker}) : ContactGroups.rewriteCategories(t, remove: DavContact.favMarkers),
        );
      } on Object {
        failed.add(c.name);
      }
    }
    final uids = {for (final c in list) if (!failed.contains(c.name)) c.uid};
    final cur = stows.dashFavContacts.value;
    if (cur.any(uids.contains)) stows.dashFavContacts.value = [for (final u in cur) if (!uids.contains(u)) u];
    return failed;
  }

  /// Überträgt die lokal gewählten Favoriten nach Nextcloud. Gibt die Zahl der übertragenen zurück.
  static Future<int> migrate(List<DavContact> all) async {
    final picked = stows.dashFavContacts.value.toSet();
    if (picked.isEmpty) return 0;
    final todo = [for (final c in all) if (picked.contains(c.uid) && !c.markedFavorite) c];
    final failed = await set(todo, true);
    // Auch Einträge, die schon markiert sind (oder nicht mehr existieren), verlassen die lokale Liste.
    final known = {for (final c in all) c.uid};
    final cur = stows.dashFavContacts.value;
    final failedUids = {for (final c in todo) if (failed.contains(c.name)) c.uid};
    stows.dashFavContacts.value = [for (final u in cur) if (failedUids.contains(u) || !known.contains(u)) u];
    return todo.length - failed.length;
  }
}
