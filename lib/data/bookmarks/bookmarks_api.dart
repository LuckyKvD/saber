import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:saber/data/prefs.dart';

/// Fehler der Lesezeichen-App mit fertiger Meldung für die Anzeige.
class BookmarkException implements Exception {
  const BookmarkException(this.message);
  final String message;
  @override
  String toString() => message;
}

class Bookmark {
  const Bookmark({
    required this.id,
    required this.url,
    required this.title,
    this.description = '',
    this.tags = const [],
    this.folders = const [],
  });

  final int id;
  final String url, title, description;
  final List<String> tags;
  final List<int> folders;

  static Bookmark fromJson(Map<String, dynamic> j) => Bookmark(
        id: (j['id'] as num).toInt(),
        url: (j['url'] ?? '').toString(),
        title: ((j['title'] ?? '') as String).isEmpty ? (j['url'] ?? '').toString() : j['title'].toString(),
        description: (j['description'] ?? '').toString(),
        tags: [for (final t in (j['tags'] as List? ?? const [])) t.toString()],
        folders: [for (final f in (j['folders'] as List? ?? const [])) (f as num).toInt()],
      );
}

/// Eintrag der Reihenfolge eines Ordners: Ordner oder Lesezeichen.
class OrderItem {
  const OrderItem(this.type, this.id);
  final String type; // 'folder' | 'bookmark'
  final int id;
  bool get isFolder => type == 'folder';
  @override
  bool operator ==(Object o) => o is OrderItem && o.type == type && o.id == id;
  @override
  int get hashCode => Object.hash(type, id);
}

class BookmarkFolder {
  BookmarkFolder(this.id, this.title, this.parent, [List<BookmarkFolder>? children]) : children = children ?? [];
  final int id;
  final String title;
  final int parent;
  final List<BookmarkFolder> children;

  static BookmarkFolder fromJson(Map<String, dynamic> j) => BookmarkFolder(
        (j['id'] as num).toInt(),
        (j['title'] ?? '').toString(),
        ((j['parent_folder'] ?? -1) as num).toInt(),
        [for (final c in (j['children'] as List? ?? const [])) fromJson(c as Map<String, dynamic>)],
      );
}

/// Client für die Nextcloud-Lesezeichen-App (REST v2, Basic-Auth mit dem
/// App-Passwort aus den Feder-Einstellungen).
class BookmarksApi {
  BookmarksApi({http.Client? client, Uri? base, String? auth})
      : _client = client ?? http.Client(),
        _base = base,
        _auth = auth;

  final http.Client _client;
  final Uri? _base;
  final String? _auth;

  static bool get configured => stows.url.value.trim().isNotEmpty && stows.username.value.isNotEmpty;

  String get _authHeader =>
      _auth ?? 'Basic ${base64Encode(utf8.encode('${stows.username.value}:${stows.ncPassword.value}'))}';

  Uri uri(String path, [Map<String, dynamic>? query]) {
    final base = _base ?? Uri.parse(stows.url.value);
    final bp = base.path.endsWith('/') ? base.path.substring(0, base.path.length - 1) : base.path;
    return Uri(
      scheme: base.scheme,
      host: base.host,
      port: base.hasPort ? base.port : null,
      path: '$bp/index.php/apps/bookmarks/public/rest/v2$path',
      query: query == null ? null : _query(query),
    );
  }

  /// Bookmarks erwartet Arrays als `tags[]=a&tags[]=b`.
  static String _query(Map<String, dynamic> q) {
    final parts = <String>[];
    q.forEach((k, v) {
      if (v is List) {
        for (final e in v) {
          parts.add('${Uri.encodeQueryComponent('$k[]')}=${Uri.encodeQueryComponent('$e')}');
        }
      } else if (v != null) {
        parts.add('${Uri.encodeQueryComponent(k)}=${Uri.encodeQueryComponent('$v')}');
      }
    });
    return parts.join('&');
  }

  Future<dynamic> _send(String method, Uri url, {Object? json}) async {
    final req = http.Request(method, url)
      ..headers['Authorization'] = _authHeader
      ..headers['Accept'] = 'application/json'
      ..headers['OCS-APIRequest'] = 'true';
    if (json != null) {
      req.headers['Content-Type'] = 'application/json';
      req.body = jsonEncode(json);
    }
    final http.Response r;
    try {
      r = await http.Response.fromStream(await _client.send(req).timeout(const Duration(seconds: 30)));
    } on TimeoutException {
      throw const BookmarkException('Nextcloud antwortet nicht (Zeitüberschreitung).');
    } on http.ClientException catch (e) {
      throw BookmarkException('Nextcloud nicht erreichbar: ${e.message}');
    }
    return parse(r.statusCode, r.body);
  }

  /// Wertet eine Antwort aus und gibt `data` zurück.
  static dynamic parse(int status, String body) {
    if (status == 401) throw const BookmarkException('Anmeldung bei Nextcloud abgelehnt (401). App-Passwort prüfen.');
    if (status == 404) {
      throw const BookmarkException('Lesezeichen-App nicht gefunden (404). Ist „Bookmarks“ in Nextcloud installiert?');
    }
    if (status >= 400) {
      var m = 'Lesezeichen-Fehler $status.';
      try {
        final j = jsonDecode(body);
        final d = j is Map ? (j['data'] ?? j['message'] ?? j['error']) : null;
        if (d != null) m = '$m ${d is String ? d : jsonEncode(d)}';
      } catch (_) {
        // kein JSON: Anfang der Antwort zeigen (ohne HTML-Tags)
        final t = body.replaceAll(RegExp(r'<[^>]*>'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
        if (t.isNotEmpty) m = '$m ${t.length > 160 ? t.substring(0, 160) : t}';
      }
      throw BookmarkException(m);
    }
    try {
      final j = jsonDecode(body);
      if (j is Map && j['status'] == 'error') {
        throw BookmarkException((j['data'] ?? 'Unbekannter Fehler').toString());
      }
      // Listen kommen unter `data`, einzelne Lesezeichen (Anlegen, Ändern, Abrufen) unter `item`.
      return j is Map ? (j['data'] ?? j['item'] ?? j) : j;
    } on FormatException {
      throw const BookmarkException('Antwort der Lesezeichen-App nicht lesbar.');
    }
  }

  Future<List<Bookmark>> list({String? search, List<String> tags = const [], int? folder, int page = 0, int limit = 100}) async {
    final d = await _send('GET', uri('/bookmark', {
      'page': page,
      'limit': limit,
      if (search != null && search.trim().isNotEmpty) 'search': search.trim().split(RegExp(r'\s+')),
      if (tags.isNotEmpty) 'tags': tags,
      if (folder != null) 'folder': folder,
      'sortby': 'lastmodified',
    }));
    return [for (final b in (d as List)) Bookmark.fromJson(b as Map<String, dynamic>)];
  }

  /// Alle Lesezeichen auf einmal (page = -1 schaltet das Blättern ab).
  /// Der Ordnerfilter des Servers liefert nur direkte Kinder und hat in der
  /// Praxis leere Ordner gezeigt – darum wird lokal gefiltert.
  Future<List<Bookmark>> all() async {
    final d = await _send('GET', uri('/bookmark', {'page': -1, 'sortby': 'title'}));
    return [for (final b in (d as List)) Bookmark.fromJson(b as Map<String, dynamic>)];
  }

  Future<Bookmark> create({
    required String url,
    String title = '',
    String description = '',
    List<String> tags = const [],
    List<int> folders = const [],
  }) async {
    final d = await _send('POST', uri('/bookmark'), json: {
      'url': url,
      'title': title,
      'description': description,
      'tags': tags,
      if (folders.isNotEmpty) 'folders': folders,
    });
    return Bookmark.fromJson(d as Map<String, dynamic>);
  }

  /// Ändert nur die übergebenen Felder (laut Doku bleibt alles Fehlende unverändert;
  /// die Adresse wird so nicht unnötig neu geprüft).
  Future<Bookmark> patch(int id, {String? url, String? title, String? description, List<String>? tags, List<int>? folders}) async {
    final d = await _send('PUT', uri('/bookmark/$id'), json: {
      'url': ?url,
      'title': ?title,
      'description': ?description,
      'tags': ?tags,
      if (folders != null) 'folders': folders.isEmpty ? const [-1] : folders,
    });
    return Bookmark.fromJson(d as Map<String, dynamic>);
  }

  Future<Bookmark> update(Bookmark b) async {
    final d = await _send('PUT', uri('/bookmark/${b.id}'), json: {
      'url': b.url,
      'title': b.title,
      'description': b.description,
      'tags': b.tags,
      // Leer = Hauptordner (-1), sonst würde der Server das Lesezeichen verwaisen.
      'folders': b.folders.isEmpty ? const [-1] : b.folders,
    });
    return Bookmark.fromJson(d as Map<String, dynamic>);
  }

  Future<void> delete(int id) => _send('DELETE', uri('/bookmark/$id'));

  Future<List<BookmarkFolder>> folders() async {
    final d = await _send('GET', uri('/folder'));
    return [for (final f in (d as List)) BookmarkFolder.fromJson(f as Map<String, dynamic>)];
  }

  Future<BookmarkFolder> createFolder(String title, {int parent = -1}) async {
    final d = await _send('POST', uri('/folder'), json: {'title': title, 'parent_folder': parent});
    return BookmarkFolder.fromJson(d as Map<String, dynamic>);
  }

  Future<void> renameFolder(int id, String title) => _send('PUT', uri('/folder/$id'), json: {'title': title});

  /// Ordner unter einen anderen Ordner schieben (-1 = Hauptordner).
  Future<void> moveFolder(int id, int parent) async {
    await _send('PUT', uri('/folder/$id'), json: {'parent_folder': parent});
    // Nextcloud antwortet auch dann „success“, wenn nichts passiert ist: nachprüfen.
    final d = await _send('GET', uri('/folder/$id'));
    final now = d is Map ? (d['parent_folder'] ?? (d['folder'] is Map ? d['folder']['parent_folder'] : null)) : null;
    if (now is num && now.toInt() != parent) {
      throw BookmarkException('Nextcloud hat den Ordner nicht verschoben (Ziel $parent, jetzt in ${now.toInt()}).');
    }
  }

  Future<void> deleteFolder(int id) => _send('DELETE', uri('/folder/$id'));

  /// Reihenfolge des Inhalts aller Ordner (Hauptordner = -1), bis [layers] Ebenen tief.
  Future<Map<int, List<OrderItem>>> childOrder({int folder = -1, int layers = 10}) async {
    final d = await _send('GET', uri('/folder/$folder/childorder', {'layers': layers}));
    final out = <int, List<OrderItem>>{};
    parseOrder(d, folder, out);
    return out;
  }

  static void parseOrder(dynamic data, int folder, Map<int, List<OrderItem>> out) {
    final list = <OrderItem>[];
    for (final e in (data as List? ?? const [])) {
      final m = e as Map<String, dynamic>;
      final id = (m['id'] as num).toInt();
      list.add(OrderItem((m['type'] ?? 'bookmark').toString(), id));
      if (m['type'] == 'folder' && m['children'] is List) parseOrder(m['children'], id, out);
    }
    out[folder] = list;
  }

  /// Legt die Reihenfolge des Inhalts von [folder] fest.
  Future<void> setChildOrder(int folder, List<OrderItem> items) => _send(
    'PATCH',
    uri('/folder/$folder/childorder'),
    json: {
      'data': [for (final i in items) {'type': i.type, 'id': i.id}],
    },
  );

  Future<List<String>> tags() async {
    final d = await _send('GET', uri('/tag'));
    return [for (final t in (d as List)) t.toString()];
  }

  Future<void> renameTag(String old, String neu) =>
      _send('PUT', uri('/tag/${Uri.encodeComponent(old)}'), json: {'name': neu});

  Future<void> deleteTag(String tag) => _send('DELETE', uri('/tag/${Uri.encodeComponent(tag)}'));

  void close() => _client.close();
}
