import 'dart:async';
import 'dart:convert';

import 'package:saber/data/news/news_html.dart';

import 'package:http/http.dart' as http;
import 'package:saber/data/prefs.dart';

/// Fehler der News-App mit fertiger Meldung für die Anzeige.
class NewsException implements Exception {
  const NewsException(this.message);
  final String message;
  @override
  String toString() => message;
}

class NewsFolder {
  const NewsFolder(this.id, this.name);
  final int id;
  final String name;

  Map<String, dynamic> toJson() => {'id': id, 'name': name};
  static NewsFolder fromJson(Map<String, dynamic> j) => NewsFolder(j['id'] as int, (j['name'] ?? '').toString());
}

class NewsFeed {
  const NewsFeed({
    required this.id,
    required this.title,
    required this.url,
    this.link = '',
    this.folderId,
    this.unread = 0,
    this.error = '',
  });

  final int id;
  final String title, url, link;

  /// null = liegt in keinem Ordner.
  final int? folderId;
  final int unread;
  final String error;

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'url': url,
    'link': link,
    'folderId': folderId,
    'unreadCount': unread,
    'lastUpdateError': error,
  };

  static NewsFeed fromJson(Map<String, dynamic> j) => NewsFeed(
    id: j['id'] as int,
    title: ((j['title'] ?? '') as String).isEmpty ? (j['url'] ?? '').toString() : j['title'].toString(),
    url: (j['url'] ?? '').toString(),
    link: (j['link'] ?? '').toString(),
    folderId: j['folderId'] as int?,
    unread: (j['unreadCount'] as num?)?.toInt() ?? 0,
    error: (j['lastUpdateError'] ?? '').toString(),
  );
}

class NewsItem {
  const NewsItem({
    required this.id,
    required this.feedId,
    required this.title,
    required this.url,
    required this.body,
    this.author = '',
    this.published,
    this.unread = true,
    this.starred = false,
    this.thumbnail = '',
    this.enclosureImage = '',
  });

  final int id, feedId;
  final String title, url, body, author, thumbnail, enclosureImage;
  final DateTime? published;
  final bool unread, starred;

  NewsItem copyWith({bool? unread, bool? starred}) => NewsItem(
    id: id,
    feedId: feedId,
    title: title,
    url: url,
    body: body,
    author: author,
    published: published,
    unread: unread ?? this.unread,
    starred: starred ?? this.starred,
    thumbnail: thumbnail,
    enclosureImage: enclosureImage,
  );

  /// Bild für die Vorschau in Listen: Feed-Vorschaubild, sonst Bildanhang des Eintrags,
  /// sonst das erste Bild im Text. Leer, wenn der Artikel kein Bild hat.
  String get previewImage {
    for (final raw in [thumbnail, enclosureImage]) {
      final u = raw.isEmpty ? null : NewsHtml.imageUrl(raw);
      if (u != null) return u;
    }
    return NewsHtml.firstImage(body) ?? '';
  }

  /// Gekürzt, damit der Zwischenspeicher klein bleibt.
  static const maxCachedBody = 20000;

  Map<String, dynamic> toJson() => {
    'id': id,
    'feedId': feedId,
    'title': title,
    'url': url,
    'body': body.length > maxCachedBody ? body.substring(0, maxCachedBody) : body,
    'author': author,
    'pubDate': published == null ? null : published!.millisecondsSinceEpoch ~/ 1000,
    'unread': unread,
    'starred': starred,
    'mediaThumbnail': thumbnail,
    'enclosureLink': enclosureImage,
    'enclosureMime': enclosureImage.isEmpty ? '' : 'image/*',
  };

  static NewsItem fromJson(Map<String, dynamic> j) {
    final p = (j['pubDate'] as num?)?.toInt();
    return NewsItem(
      id: j['id'] as int,
      feedId: (j['feedId'] as num?)?.toInt() ?? 0,
      title: ((j['title'] ?? '') as String).trim(),
      url: (j['url'] ?? '').toString(),
      body: (j['body'] ?? '').toString(),
      author: (j['author'] ?? '').toString(),
      published: p == null || p <= 0 ? null : DateTime.fromMillisecondsSinceEpoch(p * 1000),
      unread: j['unread'] != false,
      starred: j['starred'] == true,
      thumbnail: (j['mediaThumbnail'] ?? '').toString(),
      enclosureImage: (j['enclosureMime'] ?? '').toString().startsWith('image/') ? (j['enclosureLink'] ?? '').toString() : '',
    );
  }
}

/// Art der Artikelabfrage (Konstanten der News-API).
enum NewsScope {
  feed(0),
  folder(1),
  starred(2),
  all(3);

  const NewsScope(this.code);
  final int code;
}

/// Zugriff auf die Nextcloud-News-App (API v1-3) mit den gespeicherten
/// Nextcloud-Zugangsdaten. Nichts läuft über Fremddienste.
class NewsApi {
  NewsApi({http.Client? client, Uri? base, String? auth})
    : _client = client,
      _base = base,
      _auth = auth;

  final http.Client? _client;
  final Uri? _base;
  final String? _auth;

  static const _timeout = Duration(seconds: 30);

  static String? notReadyReason() =>
      stows.loggedIn ? null : 'Du bist nicht bei Nextcloud angemeldet (Einstellungen → Nextcloud).';

  Uri _uri(String path, [Map<String, String>? query]) {
    final base = _base ?? Uri.parse(stows.url.value);
    final bp = base.path.endsWith('/') ? base.path.substring(0, base.path.length - 1) : base.path;
    return base.replace(path: '$bp/index.php/apps/news/api/v1-3$path', queryParameters: query);
  }

  String get _authHeader =>
      _auth ?? 'Basic ${base64Encode(utf8.encode('${stows.username.value}:${stows.ncPassword.value}'))}';

  Future<http.Response> _send(String method, Uri url, {Object? json}) async {
    final c = _client ?? http.Client();
    try {
      final req = http.Request(method, url)
        ..headers['Authorization'] = _authHeader
        ..headers['Accept'] = 'application/json'
        ..headers['OCS-APIRequest'] = 'true';
      if (json != null) {
        req.headers['Content-Type'] = 'application/json';
        req.body = jsonEncode(json);
      }
      return await http.Response.fromStream(await c.send(req).timeout(_timeout));
    } on TimeoutException {
      throw const NewsException('Keine Antwort vom Server innerhalb von 30 Sekunden.');
    } catch (e) {
      if (e is NewsException) rethrow;
      throw NewsException('Keine Verbindung zum Server: $e');
    } finally {
      if (_client == null) c.close();
    }
  }

  static NewsException _fail(
    http.Response r, {
    String? what,
    String exists = 'Diesen Feed gibt es schon.',
    String invalid = 'Der Server kann diesen Feed nicht lesen. Prüfe die Adresse.',
  }) {
    final msg = switch (r.statusCode) {
      401 || 403 => 'Anmeldung abgelehnt. Prüfe Nutzername und Passwort unter Einstellungen → Nextcloud.',
      404 => 'Die News-App ist auf diesem Server nicht installiert oder nicht aktiviert '
          '(oder der Eintrag existiert nicht mehr).',
      409 => exists,
      422 => invalid,
      >= 500 => 'Der Server meldet einen Fehler (${r.statusCode}). Später erneut versuchen.',
      _ => 'Fehler ${r.statusCode}${what == null ? '' : ' bei $what'}.',
    };
    return NewsException(msg);
  }

  Future<Map<String, dynamic>> _getJson(String path, {Map<String, String>? query, String? what}) async {
    final r = await _send('GET', _uri(path, query));
    if (r.statusCode != 200) throw _fail(r, what: what);
    try {
      final j = jsonDecode(utf8.decode(r.bodyBytes));
      return j is Map<String, dynamic> ? j : <String, dynamic>{};
    } on FormatException {
      throw const NewsException('Die Antwort des Servers war nicht lesbar (läuft die News-App?).');
    }
  }

  /// Prüft, ob die News-App antwortet; gibt die Version zurück.
  Future<String> version() async {
    final j = await _getJson('/version', what: 'Versionsabfrage');
    return (j['version'] ?? '').toString();
  }

  Future<List<NewsFolder>> folders() async {
    final j = await _getJson('/folders', what: 'Ordnern');
    final l = j['folders'];
    return [
      if (l is List)
        for (final e in l)
          if (e is Map<String, dynamic>) NewsFolder.fromJson(e),
    ];
  }

  Future<List<NewsFeed>> feeds() async => (await feedsInfo()).feeds;

  /// Feeds samt der neuesten Artikel-Id (0, wenn es noch keine Artikel gibt).
  Future<({List<NewsFeed> feeds, int newestItemId})> feedsInfo() async {
    final j = await _getJson('/feeds', what: 'Feeds');
    return (feeds: parseFeeds(j), newestItemId: (j['newestItemId'] as num?)?.toInt() ?? 0);
  }

  static List<NewsFeed> parseFeeds(Map<String, dynamic> j) {
    final l = j['feeds'];
    return [
      if (l is List)
        for (final e in l)
          if (e is Map<String, dynamic>) NewsFeed.fromJson(e),
    ];
  }

  /// Artikel. [offset] ist die Id des letzten bekannten Artikels (es kommen nur ältere).
  Future<List<NewsItem>> items({
    NewsScope scope = NewsScope.all,
    int id = 0,
    bool unreadOnly = true,
    int batch = 40,
    int offset = 0,
  }) async {
    final j = await _getJson(
      '/items',
      query: {
        'type': '${scope.code}',
        'id': '$id',
        'getRead': unreadOnly ? 'false' : 'true',
        'batchSize': '$batch',
        'offset': '$offset',
        'oldestFirst': 'false',
      },
      what: 'Artikeln',
    );
    return parseItems(j);
  }

  static List<NewsItem> parseItems(Map<String, dynamic> j) {
    final l = j['items'];
    return [
      if (l is List)
        for (final e in l)
          if (e is Map<String, dynamic> && e['id'] is int) NewsItem.fromJson(e),
    ];
  }

  /// Schreibende Aufrufe. Die aktuelle Doku nennt für Gelesen/Verschieben/Umbenennen POST,
  /// ältere Fassungen PUT; deshalb wird die andere Methode bei 404/405 nachversucht.
  /// [put] stellt PUT an die erste Stelle (Ordner umbenennen).
  Future<void> _write(
    String path, {
    Object? json,
    bool put = false,
    String exists = 'Diesen Feed gibt es schon.',
    String invalid = 'Der Server kann diesen Feed nicht lesen. Prüfe die Adresse.',
  }) async {
    final url = _uri(path);
    final order = put ? const ['PUT', 'POST'] : const ['POST', 'PUT'];
    final r = await _send(order[0], url, json: json);
    if (r.statusCode == 200 || r.statusCode == 204) return;
    if (r.statusCode == 405 || r.statusCode == 404) {
      final r2 = await _send(order[1], url, json: json);
      if (r2.statusCode == 200 || r2.statusCode == 204) return;
      // 405 sagt nur „falsche Methode“; die aussagekräftigere Antwort melden.
      throw _fail(r2.statusCode == 405 ? r : r2, exists: exists, invalid: invalid);
    }
    throw _fail(r, exists: exists, invalid: invalid);
  }

  Future<void> setRead(int itemId, bool read) => _write('/items/$itemId/${read ? 'read' : 'unread'}');

  Future<void> setStarred(int itemId, bool starred) => _write('/items/$itemId/${starred ? 'star' : 'unstar'}');

  /// Legt einen Feed an (in [folderId] oder ohne Ordner).
  Future<NewsFeed> addFeed(String url, {int? folderId}) async {
    final r = await _send('POST', _uri('/feeds'), json: {'url': url.trim(), 'folderId': folderId});
    if (r.statusCode != 200 && r.statusCode != 201) throw _fail(r);
    try {
      final j = jsonDecode(utf8.decode(r.bodyBytes));
      final list = j is Map<String, dynamic> ? parseFeeds(j) : const <NewsFeed>[];
      if (list.isNotEmpty) return list.first;
    } on FormatException {
      // fällt unten auf die Meldung zurück
    }
    throw const NewsException('Der Feed wurde angelegt, die Antwort war aber nicht lesbar. Aktualisiere die Liste.');
  }

  /// Markiert alles bis [newestItemId] als gelesen (Feed, Ordner oder alle).
  Future<void> markAllRead(NewsScope scope, int id, int newestItemId) {
    final path = switch (scope) {
      NewsScope.feed => '/feeds/$id/read',
      NewsScope.folder => '/folders/$id/read',
      _ => '/items/read',
    };
    return _write(path, json: {'newestItemId': newestItemId});
  }

  Future<void> moveFeed(int feedId, int? folderId) => _write('/feeds/$feedId/move', json: {'folderId': folderId});

  Future<void> renameFeed(int feedId, String title) =>
      _write('/feeds/$feedId/rename', json: {'feedTitle': title.trim()});

  static const _folderExists = 'Einen Ordner mit diesem Namen gibt es schon.';
  static const _folderInvalid = 'Dieser Ordnername ist nicht erlaubt.';

  Future<NewsFolder> createFolder(String name) async {
    final r = await _send('POST', _uri('/folders'), json: {'name': name.trim()});
    if (r.statusCode != 200 && r.statusCode != 201) {
      throw _fail(r, exists: _folderExists, invalid: _folderInvalid);
    }
    try {
      final j = jsonDecode(utf8.decode(r.bodyBytes));
      final l = j is Map ? j['folders'] : null;
      if (l is List && l.isNotEmpty && l.first is Map<String, dynamic>) {
        return NewsFolder.fromJson(l.first as Map<String, dynamic>);
      }
    } on FormatException {
      // fällt unten auf die Meldung zurück
    }
    throw const NewsException('Der Ordner wurde angelegt, die Antwort war aber nicht lesbar. Aktualisiere die Liste.');
  }

  Future<void> renameFolder(int folderId, String name) =>
      _write('/folders/$folderId', json: {'name': name.trim()}, put: true, exists: _folderExists, invalid: _folderInvalid);

  /// Löscht den Ordner **mit allen Feeds darin** (so arbeitet die News-App).
  Future<void> deleteFolder(int folderId) async {
    final r = await _send('DELETE', _uri('/folders/$folderId'));
    if (r.statusCode != 200 && r.statusCode != 204) throw _fail(r);
  }

  Future<void> deleteFeed(int feedId) async {
    final r = await _send('DELETE', _uri('/feeds/$feedId'));
    if (r.statusCode != 200 && r.statusCode != 204) throw _fail(r);
  }
}
