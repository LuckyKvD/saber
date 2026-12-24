import 'dart:convert';

import 'package:saber/data/calendar/cal_model.dart';
import 'package:saber/data/tasks/nextcloud_dav.dart';

/// Ergebnis eines Schreibzugriffs.
class CalPutResult {
  const CalPutResult(this.status, {this.etag});

  final int status;
  final String? etag;

  bool get ok => status == 200 || status == 201 || status == 204;

  /// Auf dem Server inzwischen anders (If-Match/If-None-Match nicht erfüllt).
  bool get precondition => status == 412;
}

/// Netzwerkzugriff des Kalenders (für Tests austauschbar).
abstract class CalTransport {
  Future<List<CalCalendar>> listCalendars();

  /// Adresse der Datei → ETag.
  Future<Map<String, String>> listEtags(String calendarUrl);
  Future<List<CalObject>> multiget(String calendarUrl, List<String> hrefs);
  Future<CalPutResult> put(String href, String ics, {String? ifMatch, bool ifNoneMatch = false});
  Future<CalPutResult> delete(String href, {String? ifMatch});

  /// Verschiebt eine Datei in einem Schritt (WebDAV MOVE), ohne zu überschreiben.
  Future<CalPutResult> move(String href, String to);

  /// Aktuelle Fassung einer Datei, `null` = nicht (mehr) vorhanden.
  Future<CalObject?> fetch(String calendarUrl, String href);
}

class NetworkError implements Exception {
  NetworkError(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Echter Zugriff auf Nextcloud (CalDAV).
class DavCalTransport implements CalTransport {
  Future<String> _calendarsHome() async => '/remote.php/dav/calendars/${Uri.encodeComponent(await NextcloudDav.davUserId())}/';

  static String _tag(String xml, String name) {
    final m = RegExp('<(?:\\w+:)?$name(?:\\s[^>]*)?>(.*?)</(?:\\w+:)?$name>', dotAll: true).firstMatch(xml);
    return m?.group(1)?.trim() ?? '';
  }

  static bool _has(String xml, String name) => RegExp('<(?:\\w+:)?$name[\\s/>]').hasMatch(xml);

  static Iterable<String> _responses(String xml) =>
      RegExp('<(?:\\w+:)?response[\\s>].*?</(?:\\w+:)?response>', dotAll: true).allMatches(xml).map((m) => m.group(0)!);

  static String _unescape(String s) {
    var t = s;
    final cdata = RegExp(r'^<!\[CDATA\[(.*)\]\]>$', dotAll: true).firstMatch(t.trim());
    if (cdata != null) return cdata.group(1)!;
    t = t.replaceAllMapped(RegExp(r'&#(x?)([0-9a-fA-F]+);'), (m) {
      final code = int.tryParse(m.group(2)!, radix: m.group(1) == 'x' ? 16 : 10);
      return code == null ? m.group(0)! : String.fromCharCode(code);
    });
    return NextcloudDav.unescapeXml(t);
  }

  static int? parseColor(String s) {
    final m = RegExp(r'^#?([0-9a-fA-F]{6})([0-9a-fA-F]{2})?$').firstMatch(s.trim());
    if (m == null) return null;
    return 0xFF000000 | int.parse(m.group(1)!, radix: 16);
  }

  Future<String> _send(String method, String path, String body, {String depth = '1'}) async {
    final http = await NextcloudDav.davSend(
      method,
      NextcloudDav.davResolve(path),
      headers: {'Depth': depth, 'Content-Type': 'application/xml; charset=utf-8'},
      body: body,
    );
    if (http.statusCode != 207) throw NetworkError('Server antwortet mit Status ${http.statusCode}.');
    return utf8.decode(http.bodyBytes, allowMalformed: true);
  }

  @override
  Future<CalPutResult> move(String href, String to) async {
    final r = await NextcloudDav.davSend(
      'MOVE',
      NextcloudDav.davResolve(href),
      headers: {'Destination': NextcloudDav.davResolve(to).toString(), 'Overwrite': 'F'},
    );
    return CalPutResult(r.statusCode);
  }

  @override
  Future<List<CalCalendar>> listCalendars() async {
    try {
      final xml = await _send(
        'PROPFIND',
        await _calendarsHome(),
        '<?xml version="1.0" encoding="utf-8"?>'
        '<d:propfind xmlns:d="DAV:" xmlns:c="urn:ietf:params:xml:ns:caldav" xmlns:a="http://apple.com/ns/ical/" xmlns:cs="http://calendarserver.org/ns/">'
        '<d:prop><d:displayname/><d:resourcetype/><c:supported-calendar-component-set/>'
        '<a:calendar-color/><cs:getctag/><d:current-user-privilege-set/></d:prop></d:propfind>',
      );
      final out = <CalCalendar>[];
      for (final r in _responses(xml)) {
        if (!RegExp('<(?:\\w+:)?calendar[\\s/>]').hasMatch(_tag(r, 'resourcetype'))) continue;
        final comps = _tag(r, 'supported-calendar-component-set');
        if (comps.isNotEmpty && !comps.contains('VEVENT')) continue;
        final href = _tag(r, 'href');
        if (href.isEmpty) continue;
        final priv = _tag(r, 'current-user-privilege-set');
        final canWrite = priv.isEmpty || _has(priv, 'write') || _has(priv, 'all') || _has(priv, 'write-content');
        out.add(
          CalCalendar(
            url: href.endsWith('/') ? href : '$href/',
            name: _unescape(_tag(r, 'displayname')).isEmpty ? 'Kalender' : _unescape(_tag(r, 'displayname')),
            color: parseColor(_unescape(_tag(r, 'calendar-color'))),
            readOnly: !canWrite,
            ctag: _unescape(_tag(r, 'getctag')).isEmpty ? null : _unescape(_tag(r, 'getctag')),
          ),
        );
      }
      return out;
    } on NetworkError {
      rethrow;
    } on Object catch (e) {
      throw NetworkError('$e');
    }
  }

  @override
  Future<Map<String, String>> listEtags(String calendarUrl) async {
    try {
      final xml = await _send(
        'PROPFIND',
        calendarUrl,
        '<?xml version="1.0" encoding="utf-8"?><d:propfind xmlns:d="DAV:"><d:prop><d:getetag/></d:prop></d:propfind>',
      );
      final out = <String, String>{};
      for (final r in _responses(xml)) {
        final href = _tag(r, 'href');
        final etag = NextcloudDav.normalizeEtag(_unescape(_tag(r, 'getetag')));
        if (href.isEmpty || etag == null || href == calendarUrl || href.endsWith('/')) continue;
        out[href] = etag;
      }
      return out;
    } on NetworkError {
      rethrow;
    } on Object catch (e) {
      throw NetworkError('$e');
    }
  }

  @override
  Future<List<CalObject>> multiget(String calendarUrl, List<String> hrefs) async {
    final out = <CalObject>[];
    try {
      for (var i = 0; i < hrefs.length; i += 40) {
        final part = hrefs.sublist(i, i + 40 > hrefs.length ? hrefs.length : i + 40);
        final xml = await _send(
          'REPORT',
          calendarUrl,
          '<?xml version="1.0" encoding="utf-8"?>'
          '<c:calendar-multiget xmlns:d="DAV:" xmlns:c="urn:ietf:params:xml:ns:caldav">'
          '<d:prop><d:getetag/><c:calendar-data/></d:prop>'
          '${part.map((h) => '<d:href>${h.replaceAll('&', '&amp;')}</d:href>').join()}'
          '</c:calendar-multiget>',
        );
        for (final r in _responses(xml)) {
          final data = _tag(r, 'calendar-data');
          final href = _unescape(_tag(r, 'href'));
          if (data.isEmpty || href.isEmpty) continue;
          out.add(
            CalObject(
              href: href,
              calendarUrl: calendarUrl,
              ics: _unescape(data),
              etag: NextcloudDav.normalizeEtag(_unescape(_tag(r, 'getetag'))),
            ),
          );
        }
      }
      return out;
    } on NetworkError {
      rethrow;
    } on Object catch (e) {
      throw NetworkError('$e');
    }
  }

  @override
  Future<CalPutResult> put(String href, String ics, {String? ifMatch, bool ifNoneMatch = false}) async {
    try {
      final r = await NextcloudDav.davSend(
        'PUT',
        NextcloudDav.davResolve(href),
        headers: {
          'Content-Type': 'text/calendar; charset=utf-8',
          if (ifMatch != null) 'If-Match': ifMatch,
          if (ifNoneMatch) 'If-None-Match': '*',
        },
        body: ics,
      );
      return CalPutResult(r.statusCode, etag: NextcloudDav.normalizeEtag(r.headers['etag']));
    } on Object catch (e) {
      throw NetworkError('$e');
    }
  }

  @override
  Future<CalPutResult> delete(String href, {String? ifMatch}) async {
    try {
      final r = await NextcloudDav.davSend(
        'DELETE',
        NextcloudDav.davResolve(href),
        headers: {if (ifMatch != null) 'If-Match': ifMatch},
      );
      return CalPutResult(r.statusCode);
    } on Object catch (e) {
      throw NetworkError('$e');
    }
  }

  @override
  Future<CalObject?> fetch(String calendarUrl, String href) async {
    try {
      final r = await NextcloudDav.davSend(
        'GET',
        NextcloudDav.davResolve(href),
        headers: {'Accept-Encoding': 'identity'},
      );
      if (r.statusCode == 404) return null;
      if (r.statusCode != 200) throw NetworkError('Eintrag nicht lesbar (Status ${r.statusCode}).');
      return CalObject(
        href: href,
        calendarUrl: calendarUrl,
        ics: utf8.decode(r.bodyBytes, allowMalformed: true),
        etag: NextcloudDav.normalizeEtag(r.headers['etag']),
      );
    } on NetworkError {
      rethrow;
    } on Object catch (e) {
      throw NetworkError('$e');
    }
  }
}
