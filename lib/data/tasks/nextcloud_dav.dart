import 'package:saber/data/agenda_changes.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:http/http.dart' as http;
import 'package:logging/logging.dart';
import 'package:saber/data/calendar/ics.dart';
import 'package:saber/data/net_errors.dart';
import 'package:saber/data/offline/offline_queue.dart';
import 'package:saber/data/offline/contact_overlay.dart';
import 'package:saber/data/offline/task_overlay.dart';
import 'package:saber/data/nextcloud/nextcloud_client_extension.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/data/tasks/dav_color.dart';
import 'package:saber/data/tasks/dav_contacts.dart';
import 'package:saber/data/tasks/task_repeat.dart';

export 'package:saber/data/tasks/dav_color.dart';

/// Was aus einer Handschrift-Auswahl in Nextcloud entstehen kann.
enum NcKind {
  task('Aufgabe', 'Aufgabenliste'),
  event('Termin', 'Kalender'),
  contact('Kontakt', 'Adressbuch');

  const NcKind(this.label, this.collectionLabel);
  final String label;
  final String collectionLabel;
}

/// Ein Termin aus Nextcloud (für die Startseite).
class DavEvent {
  const DavEvent({
    required this.title,
    required this.start,
    required this.end,
    required this.allDay,
    this.location,
    this.href,
    this.calendar,
    this.calendarUrl,
    this.recurring = false,
    this.rid,
    this.alarms = const [],
    this.color,
    this.calendarColor,
  });

  /// Eigene Farbe des Termins (COLOR), ARGB.
  final int? color;

  /// Farbe des Kalenders (nur Anzeige, wird nicht in den Termin geschrieben).
  final int? calendarColor;

  /// Anzuzeigende Farbe: eigene, sonst die des Kalenders.
  int? get shownColor => color ?? calendarColor;

  final String title;
  final DateTime start, end;
  final bool allDay;
  final String? location;

  /// Adresse der Datei auf dem Server und Name/Adresse des Kalenders.
  final String? href, calendar, calendarUrl;

  /// Teil einer Serie (nur in Nextcloud selbst bearbeiten).
  final bool recurring;

  /// RECURRENCE-ID der Instanz (Ortszeit), falls der Server sie liefert.
  final DateTime? rid;

  /// Eigene Erinnerungen des Termins (VALARM) als Minuten vor Beginn (negativ = danach).
  /// Ganztägig: Bezug ist 00:00 des Tages. Leer = keine eigene Erinnerung bekannt.
  final List<int> alarms;

  DavEvent withSource({String? href, String? calendar, String? calendarUrl, int? calendarColor}) => DavEvent(
    title: title,
    start: start,
    end: end,
    allDay: allDay,
    location: location,
    href: href,
    calendar: calendar,
    calendarUrl: calendarUrl,
    recurring: recurring,
    rid: rid,
    alarms: alarms,
    color: color,
    calendarColor: calendarColor,
  );

  Map<String, dynamic> toJson() => {
    't': title,
    's': start.millisecondsSinceEpoch,
    'e': end.millisecondsSinceEpoch,
    if (allDay) 'a': 1,
    if (location != null) 'l': location,
    if (href != null) 'h': href,
    if (calendar != null) 'c': calendar,
    if (calendarUrl != null) 'u': calendarUrl,
    if (recurring) 'r': 1,
    if (rid != null) 'i': rid!.millisecondsSinceEpoch,
    if (alarms.isNotEmpty) 'm': alarms,
    if (color != null) 'k': color,
    if (calendarColor != null) 'kc': calendarColor,
  };

  static DavEvent fromJson(Map<String, dynamic> j) => DavEvent(
    title: j['t'] as String,
    start: DateTime.fromMillisecondsSinceEpoch(j['s'] as int),
    end: DateTime.fromMillisecondsSinceEpoch(j['e'] as int),
    allDay: j['a'] == 1,
    location: j['l'] as String?,
    href: j['h'] as String?,
    calendar: j['c'] as String?,
    calendarUrl: j['u'] as String?,
    recurring: j['r'] == 1,
    rid: j['i'] == null ? null : DateTime.fromMillisecondsSinceEpoch(j['i'] as int),
    alarms: [for (final m in (j['m'] as List? ?? const [])) (m as num).toInt()],
    color: (j['k'] as num?)?.toInt(),
    calendarColor: (j['kc'] as num?)?.toInt(),
  );
}

/// Eine offene Aufgabe aus Nextcloud.
class DavTask {
  const DavTask({
    required this.title,
    this.due,
    this.dueHasTime = false,
    this.list,
    this.href,
    this.listUrl,
    this.priority = 0,
    this.uid,
    this.description,
    this.start,
    this.startHasTime = false,
    this.percent = 0,
    this.tags = const [],
    this.rrule,
    this.alarms = const [],
    this.parentUid,
    this.links = const [],
    this.color,
    this.listColor,
    this.completedAt,
    this.pending = false,
  });

  /// Änderung wartet noch auf die Übertragung zu Nextcloud (nur Anzeige).
  final bool pending;

  /// Zeitpunkt des Erledigens (nur bei erledigten Aufgaben aus [NextcloudDav.fetchDoneTasks]).
  final DateTime? completedAt;

  /// Eigene Farbe der Aufgabe (COLOR), ARGB; `null` = Farbe der Liste.
  final int? color;

  /// Farbe der Liste (nur Anzeige).
  final int? listColor;

  /// Anzuzeigende Farbe: eigene, sonst die der Liste.
  int? get shownColor => color ?? listColor;

  final String title;
  final DateTime? due;
  final bool dueHasTime;
  final String? list, href, listUrl;

  /// Priorität nach RFC 5545: 0 = keine, 1 = höchste … 9 = niedrigste (Nextcloud: 1–4 hoch, 5 mittel, 6–9 niedrig).
  final int priority;

  /// UID der Aufgabe (für Unteraufgaben-Verweise).
  final String? uid;

  /// Beschreibung/Notizen (DESCRIPTION).
  final String? description;

  /// Beginn (DTSTART), optional mit Uhrzeit.
  final DateTime? start;
  final bool startHasTime;

  /// Fortschritt 0–100 (PERCENT-COMPLETE).
  final int percent;

  /// Schlagwörter (CATEGORIES).
  final List<String> tags;

  /// Wiederholungsregel (RRULE ohne Präfix), z. B. `FREQ=WEEKLY;BYDAY=MO`.
  final String? rrule;

  /// Erinnerungen: Minuten vor der Fälligkeit (bzw. vor dem Beginn, wenn nichts fällig ist).
  final List<int> alarms;

  /// UID der übergeordneten Aufgabe (RELATED-TO), null = Hauptaufgabe.
  final String? parentUid;

  /// Verweise (ATTACH): Dateien in der Nextcloud oder `feder://`-Links auf Feder-Inhalte.
  final List<String> links;

  /// Sortierwert: 1 (hoch) vor 5 vor 9; ohne Priorität zuletzt.
  int get priorityRank => priority <= 0 ? 10 : priority;

  bool get isSub => parentUid != null;

  /// Zeitpunkt, auf den sich Erinnerungen beziehen.
  DateTime? get anchor => due ?? start;

  DavTask withSource({String? href, String? list, String? listUrl, int? listColor}) => DavTask(
    title: title,
    due: due,
    dueHasTime: dueHasTime,
    list: list,
    href: href,
    listUrl: listUrl,
    priority: priority,
    uid: uid,
    description: description,
    start: start,
    startHasTime: startHasTime,
    percent: percent,
    tags: tags,
    rrule: rrule,
    alarms: alarms,
    parentUid: parentUid,
    links: links,
    color: color,
    listColor: listColor,
    completedAt: completedAt,
    pending: pending,
  );

  /// Kopie mit geänderten Feldern (nur das, was die Warteschlange braucht).
  DavTask copyWith({String? title, DateTime? due, bool clearDue = false, bool? dueHasTime, int? priority, int? percent, bool? pending, String? href, List<String>? links}) => DavTask(
    title: title ?? this.title,
    due: clearDue ? null : (due ?? this.due),
    dueHasTime: dueHasTime ?? this.dueHasTime,
    list: list,
    href: href ?? this.href,
    listUrl: listUrl,
    priority: priority ?? this.priority,
    uid: uid,
    description: description,
    start: start,
    startHasTime: startHasTime,
    percent: percent ?? this.percent,
    tags: tags,
    rrule: rrule,
    alarms: alarms,
    parentUid: parentUid,
    links: links ?? this.links,
    color: color,
    listColor: listColor,
    completedAt: completedAt,
    pending: pending ?? this.pending,
  );

  Map<String, dynamic> toJson() => {
    't': title,
    if (due != null) 'd': due!.millisecondsSinceEpoch,
    if (dueHasTime) 'h': 1,
    if (list != null) 'n': list,
    if (href != null) 'f': href,
    if (listUrl != null) 'u': listUrl,
    if (priority != 0) 'p': priority,
    if (uid != null) 'i': uid,
    if (description != null) 'e': description,
    if (start != null) 's': start!.millisecondsSinceEpoch,
    if (startHasTime) 'sh': 1,
    if (percent != 0) 'c': percent,
    if (tags.isNotEmpty) 'g': tags,
    if (rrule != null) 'r': rrule,
    if (alarms.isNotEmpty) 'a': alarms,
    if (parentUid != null) 'o': parentUid,
    if (links.isNotEmpty) 'l': links,
    if (color != null) 'k': color,
    if (listColor != null) 'kl': listColor,
  };

  static DavTask fromJson(Map<String, dynamic> j) => DavTask(
    title: j['t'] as String,
    due: j['d'] == null ? null : DateTime.fromMillisecondsSinceEpoch(j['d'] as int),
    dueHasTime: j['h'] == 1,
    list: j['n'] as String?,
    href: j['f'] as String?,
    listUrl: j['u'] as String?,
    priority: (j['p'] as int?) ?? 0,
    uid: j['i'] as String?,
    description: j['e'] as String?,
    start: j['s'] == null ? null : DateTime.fromMillisecondsSinceEpoch(j['s'] as int),
    startHasTime: j['sh'] == 1,
    percent: (j['c'] as int?) ?? 0,
    tags: [for (final x in (j['g'] as List? ?? const [])) x as String],
    rrule: j['r'] as String?,
    alarms: [for (final x in (j['a'] as List? ?? const [])) (x as num).toInt()],
    parentUid: j['o'] as String?,
    links: [for (final x in (j['l'] as List? ?? const [])) x as String],
    color: (j['k'] as num?)?.toInt(),
    listColor: (j['kl'] as num?)?.toInt(),
  );
}

/// Bei Serienterminen: nur diese Instanz oder die ganze Serie.
enum DavScope { one, all }

/// Wird geworfen, wenn eine Änderung an einer Serie ohne Wahl des Umfangs kommt.
class SeriesChoiceNeeded implements Exception {
  const SeriesChoiceNeeded();
  @override
  String toString() => 'Serientermin: Umfang wählen.';
}

/// Eine Sammlung auf dem Server: Aufgabenliste, Kalender oder Adressbuch.
class DavCollection {
  const DavCollection({required this.name, required this.url, this.color, this.subscribed = false});

  /// Abonnierter Kalender (z. B. Vereins- oder Messetermine per Internetadresse): nur lesbar.
  final bool subscribed;

  /// Farbe der Liste/des Kalenders in Nextcloud (ARGB).
  final int? color;

  final String name;

  /// Absolute Adresse (CalDAV-/CardDAV-Sammlung, endet mit `/`).
  final Uri url;
}

/// Feder: Legt Aufgaben (VTODO), Termine (VEVENT) und Kontakte (vCard)
/// direkt auf dem eigenen Nextcloud-Server an. Nichts läuft über Fremddienste.
abstract class NextcloudDav {
  static final _log = Logger('NextcloudDav');

  /// Wartet, bis die gespeicherten Zugangsdaten gelesen sind. Sie liegen im
  /// verschlüsselten Speicher und sind beim ersten Bild der Startseite noch
  /// nicht immer da; ohne Warten kam kurz „nicht angemeldet“.
  static Future<void> waitReady() => Future.wait([
        stows.url.waitUntilRead(),
        stows.username.waitUntilRead(),
        stows.ncPassword.waitUntilRead(),
        stows.key.waitUntilRead(),
      ]);

  static String? notReadyReason() =>
      stows.loggedIn ? null : 'Du bist nicht bei Nextcloud angemeldet.';

  static Uri get _base => Uri.parse(stows.url.value);

  static Uri _davUri(String path) {
    final base = _base;
    final basePath = base.path.endsWith('/')
        ? base.path.substring(0, base.path.length - 1)
        : base.path;
    return base.replace(path: '$basePath$path');
  }

  static String get _authHeader =>
      'Basic ${base64Encode(utf8.encode('${stows.username.value}:${stows.ncPassword.value}'))}';

  /// Nutzerkennung für die DAV-Adresse (kann vom Anmeldenamen abweichen).
  static Future<String> _userId() async {
    try {
      final client = NextcloudClientExtension.withSavedDetails();
      if (client != null) return await client.getUsername();
    } catch (e) {
      _log.warning('Nutzerkennung nicht abrufbar, nehme Anmeldenamen: $e');
    }
    return stows.username.value;
  }

  static String _unescape(String s) => s
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll('&apos;', "'")
      .replaceAll('&#039;', "'")
      .replaceAll('&amp;', '&');

  /// Alle Sammlungen der gewünschten Art (Aufgabenlisten, Kalender, Adressbücher).
  static Future<List<DavCollection>> fetchCollections(NcKind kind) async {
    if (kind == NcKind.event) return _fetchCollectionsNow(kind);
    // Aufgabenlisten und Adressbücher merkt sich Feder, damit man ohne Netz Aufgaben und Kontakte anlegen und ansehen kann.
    final q = OfflineQueue.instance;
    final colKey = 'cols.${kind.name}';
    try {
      if (NetErrors.recentlyOffline) throw TimeoutException('Netz kürzlich ausgefallen');
      final r = await _fetchCollectionsNow(kind).timeout(const Duration(seconds: 12));
      NetErrors.markOnline();
      unawaited(q.cachePut(colKey, [for (final c in r) {'n': c.name, 'u': c.url.toString(), if (c.color != null) 'c': c.color, if (c.subscribed) 's': 1}]).catchError((Object _) {}));
      return r;
    } on Object catch (e) {
      if (!NetErrors.isOffline(e)) rethrow;
      NetErrors.markOffline();
      List<dynamic>? cached;
      try {
        cached = await q.cacheGet<List<dynamic>>(colKey);
      } on Object {
        cached = null;
      }
      if (cached == null || cached.isEmpty) rethrow;
      return [
        for (final m in cached)
          if (m is Map) DavCollection(name: m['n'] as String, url: Uri.parse(m['u'] as String), color: m['c'] as int?, subscribed: m['s'] == 1),
      ];
    }
  }

  static Future<List<DavCollection>> _fetchCollectionsNow(NcKind kind) async {
    final reason = notReadyReason();
    if (reason != null) throw StateError(reason);
    final userId = await _userId();
    final isBook = kind == NcKind.contact;
    final uri = _davUri(
      isBook
          ? '/remote.php/dav/addressbooks/users/$userId/'
          : '/remote.php/dav/calendars/$userId/',
    );
    final client = NextcloudClientExtension.newHttpClient();
    try {
      final request = http.Request('PROPFIND', uri)
        ..headers.addAll({
          'Authorization': _authHeader,
          'Depth': '1',
          'Content-Type': 'application/xml; charset=utf-8',
        })
        ..body =
            '<?xml version="1.0" encoding="utf-8"?>'
            '<d:propfind xmlns:d="DAV:" xmlns:c="urn:ietf:params:xml:ns:caldav">'
            '<d:prop><d:displayname/><d:resourcetype/>'
            '<c:supported-calendar-component-set/><a:calendar-color xmlns:a="http://apple.com/ns/ical/"/></d:prop></d:propfind>';
      final response = await http.Response.fromStream(
        await client.send(request),
      );
      if (response.statusCode != 207) {
        throw StateError(
          '${kind.collectionLabel}n nicht abrufbar (Status ${response.statusCode}).',
        );
      }
      final body = utf8.decode(response.bodyBytes, allowMalformed: true);
      final result = <DavCollection>[];
      final blocks = RegExp(
        r'<(?:\w+:)?response\b[\s\S]*?</(?:\w+:)?response>',
      ).allMatches(body);
      for (final block in blocks) {
        final xml = block.group(0)!;
        final bool matches;
        switch (kind) {
          case NcKind.task:
            matches = xml.contains('name="VTODO"');
          case NcKind.event:
            final isCal = RegExp(r'<(?:\w+:)?calendar\s*/>').hasMatch(xml);
            final onlyOther = (xml.contains('name="VTODO"') || xml.contains('name="VJOURNAL"')) && !xml.contains('name="VEVENT"');
            matches = xml.contains('name="VEVENT"') ||
                RegExp(r'<(?:\w+:)?subscribed\b[^>]*/>').hasMatch(xml) ||
                (isCal && !onlyOther);
          case NcKind.contact:
            matches = RegExp(r'<(?:\w+:)?addressbook\s*/>').hasMatch(xml);
        }
        if (!matches) continue;
        final href = RegExp(
          r'<(?:\w+:)?href>([\s\S]*?)</(?:\w+:)?href>',
        ).firstMatch(xml)?.group(1);
        if (href == null) continue;
        // Papierkorb und automatisch erzeugte Sammlungen (Geburtstage,
        // "Zuletzt kontaktiert") sind nicht beschreibbar bzw. nicht gewünscht.
        if (href.contains('trashbin') ||
            href.contains('contact_birthdays') ||
            href.contains('z-app-generated')) {
          continue;
        }
        final name = RegExp(
          r'<(?:\w+:)?displayname>([\s\S]*?)</(?:\w+:)?displayname>',
        ).firstMatch(xml)?.group(1);
        result.add(
          DavCollection(
            name: _unescape(
              name?.trim().isNotEmpty == true ? name!.trim() : href,
            ),
            url: _base.replace(path: href.endsWith('/') ? href : '$href/'),
            subscribed: RegExp(r'<(?:\w+:)?subscribed\b[^>]*/>').hasMatch(xml),
            color: DavColor.parse(RegExp(r'<(?:\w+:)?calendar-color[^>]*>([\s\S]*?)</(?:\w+:)?calendar-color>').firstMatch(xml)?.group(1)),
          ),
        );
      }
      return result;
    } finally {
      client.close();
    }
  }

  // ------------------------------------------------------------- Lesen

  static Future<List<({String href, String ics})>> _report(Uri url, String body, {String tag = 'calendar-data'}) async {
    final client = NextcloudClientExtension.newHttpClient();
    try {
      final request = http.Request('REPORT', url)
        ..headers.addAll({
          'Authorization': _authHeader,
          'Depth': '1',
          'Content-Type': 'application/xml; charset=utf-8',
        })
        ..body = body;
      final response = await http.Response.fromStream(await client.send(request));
      if (response.statusCode != 207) {
        throw StateError('Abfrage abgelehnt (Status ${response.statusCode}).');
      }
      final xml = utf8.decode(response.bodyBytes, allowMalformed: true);
      final out = <({String href, String ics})>[];
      for (final block in RegExp(r'<(?:\w+:)?response\b[\s\S]*?</(?:\w+:)?response>').allMatches(xml)) {
        final b = block.group(0)!;
        final href = RegExp(r'<(?:\w+:)?href>([\s\S]*?)</(?:\w+:)?href>').firstMatch(b)?.group(1);
        final data = RegExp('<(?:\\w+:)?$tag[^>]*>([\\s\\S]*?)</(?:\\w+:)?$tag>').firstMatch(b)?.group(1);
        if (href == null || data == null) continue;
        out.add((
          href: _unescape(href.trim()),
          ics: _unescape(data.replaceAll('&#13;', '').replaceAll('<![CDATA[', '').replaceAll(']]>', '')),
        ));
      }
      return out;
    } finally {
      client.close();
    }
  }

  static String _utcStamp(DateTime d) => _stamp(d.toUtc());

  /// Termine von [from] (inklusive) bis [to] (exklusive). Wiederholungen löst
  /// der Server auf.
  static Future<List<DavEvent>> fetchEvents(DavCollection calendar, DateTime from, DateTime to) async {
    final reason = notReadyReason();
    if (reason != null) throw StateError(reason);
    final a = _utcStamp(from), b = _utcStamp(to);
    final blobs = await _report(
      calendar.url,
      '<?xml version="1.0" encoding="utf-8"?>'
      '<c:calendar-query xmlns:d="DAV:" xmlns:c="urn:ietf:params:xml:ns:caldav">'
      '<d:prop><c:calendar-data><c:expand start="$a" end="$b"/></c:calendar-data></d:prop>'
      '<c:filter><c:comp-filter name="VCALENDAR"><c:comp-filter name="VEVENT">'
      '<c:time-range start="$a" end="$b"/></c:comp-filter></c:comp-filter></c:filter>'
      '</c:calendar-query>',
    );
    return [
      for (final r in blobs)
        for (final e in parseEvents(r.ics))
          e.withSource(href: _base.replace(path: r.href).toString(), calendar: calendar.name, calendarUrl: calendar.url.toString(), calendarColor: calendar.color),
    ];
  }

  /// Zwischenspeicher der Kontakte: je Adressbuch alle vollständigen vCards (`href` → Karte), mit Fotos.
  /// Eigene Datei, damit die Warteschlange klein bleibt.
  static OfflineQueue contactCache = OfflineQueue(FileOfflineStore(fileName: 'contacts_cache.fdl'));

  /// Schlüssel im Zwischenspeicher: der Ordner der Karten (Adresse des Adressbuchs ohne Host).
  static String _cardsKey(String dirPath) => 'cards.${dirPath.endsWith('/') ? dirPath : '$dirPath/'}';

  static String _dirOf(String href) {
    final path = Uri.tryParse(href)?.path ?? href;
    final i = path.lastIndexOf('/');
    return i < 0 ? '/' : path.substring(0, i + 1);
  }

  /// Alle Kontakte eines Adressbuchs. Geladen werden die vollständigen Karten, damit jeder Kontakt auch ohne Netz
  /// mit allen Daten verfügbar ist. Ohne Netz: der letzte bekannte Stand, mit den vorgemerkten Änderungen darüber.
  static Future<List<DavContact>> fetchContacts(DavCollection book) async {
    final reason = notReadyReason();
    if (reason != null) throw StateError(reason);
    ensureQueueHandlers();
    await _flushPrefix('contact.');
    final key = _cardsKey(book.url.path);
    Map<String, String> cards;
    try {
      if (NetErrors.recentlyOffline) throw TimeoutException('Netz kürzlich ausgefallen');
      cards = await _fetchCardsNow(book).timeout(const Duration(seconds: 90));
      NetErrors.markOnline();
    } on Object catch (e) {
      if (!NetErrors.isOffline(e)) rethrow;
      NetErrors.markOffline();
      Map<String, dynamic>? cached;
      try {
        cached = await contactCache.cacheGet<Map<String, dynamic>>(key);
      } on Object {
        cached = null;
      }
      if (cached == null) rethrow;
      final old = DavContacts.fromCards({for (final e in cached.entries) e.key: '${e.value}'});
      return ContactOverlay.apply(old, await OfflineQueue.instance.ops(prefix: 'contact.'), bookUrl: book.url.toString());
    }
    try {
      if (jsonEncode(cards) != jsonEncode(await contactCache.cacheGet<Map<String, dynamic>>(key))) await contactCache.cachePut(key, cards);
    } on Object {
      // Der Zwischenspeicher ist nur eine Zugabe.
    }
    return ContactOverlay.apply(DavContacts.fromCards(cards), await OfflineQueue.instance.ops(prefix: 'contact.'), bookUrl: book.url.toString());
  }

  static Future<Map<String, String>> _fetchCardsNow(DavCollection book) async {
    final blobs = await _report(
      book.url,
      '<?xml version="1.0" encoding="utf-8"?>'
      '<c:addressbook-query xmlns:d="DAV:" xmlns:c="urn:ietf:params:xml:ns:carddav">'
      '<d:prop><c:address-data/></d:prop></c:addressbook-query>',
      tag: 'address-data',
    );
    return {for (final r in blobs) r.href: r.ics};
  }

  /// Offene Aufgaben (nicht erledigt, nicht abgebrochen).
  static Future<List<DavTask>> fetchOpenTasks(DavCollection list) async {
    final reason = notReadyReason();
    if (reason != null) throw StateError(reason);
    ensureQueueHandlers();
    await _flushTasks();
    final q = OfflineQueue.instance;
    final key = 'tasks.open.${list.url}';
    List<DavTask> fresh;
    try {
      if (NetErrors.recentlyOffline) throw TimeoutException('Netz kürzlich ausgefallen');
      fresh = await _fetchOpenTasksNow(list).timeout(const Duration(seconds: 15));
      NetErrors.markOnline();
    } on Object catch (e) {
      if (!NetErrors.isOffline(e)) rethrow;
      NetErrors.markOffline();
      // Kein Netz: der letzte bekannte Stand, mit den vorgemerkten Änderungen darüber.
      List<dynamic>? cached;
      try {
        cached = await q.cacheGet<List<dynamic>>(key);
      } on Object {
        cached = null;
      }
      if (cached == null) rethrow;
      final old = [for (final m in cached) if (m is Map) DavTask.fromJson(Map<String, dynamic>.from(m))];
      return TaskOverlay.apply(old, await q.ops(prefix: 'task.'), listUrl: list.url.toString(), listColor: list.color, listName: list.name);
    }
    // Den Serverstand (ohne vorgemerkte Änderungen) merken, aber nur wenn er sich geändert hat.
    try {
      final json = [for (final t in fresh) t.toJson()];
      if (jsonEncode(json) != jsonEncode(await q.cacheGet<List<dynamic>>(key))) await q.cachePut(key, json);
    } on Object {
      // Der Zwischenspeicher ist nur eine Zugabe.
    }
    return TaskOverlay.apply(fresh, await q.ops(prefix: 'task.'), listUrl: list.url.toString(), listColor: list.color, listName: list.name);
  }

  static Future<List<DavTask>> _fetchOpenTasksNow(DavCollection list) async {
    final blobs = await _report(
      list.url,
      '<?xml version="1.0" encoding="utf-8"?>'
      '<c:calendar-query xmlns:d="DAV:" xmlns:c="urn:ietf:params:xml:ns:caldav">'
      '<d:prop><c:calendar-data/></d:prop>'
      '<c:filter><c:comp-filter name="VCALENDAR"><c:comp-filter name="VTODO">'
      '<c:prop-filter name="COMPLETED"><c:is-not-defined/></c:prop-filter>'
      '</c:comp-filter></c:comp-filter></c:filter></c:calendar-query>',
    );
    return [
      for (final r in blobs)
        for (final t in parseTasks(r.ics, list.name))
          t.withSource(href: _base.replace(path: r.href).toString(), list: list.name, listUrl: list.url.toString(), listColor: list.color),
    ];
  }

  /// Erledigte Aufgaben (nicht abgebrochene), zum Anzeigen und Wiederherstellen.
  static Future<List<DavTask>> fetchDoneTasks(DavCollection list) async {
    final reason = notReadyReason();
    if (reason != null) throw StateError(reason);
    ensureQueueHandlers();
    await _flushTasks();
    final blobs = await _report(
      list.url,
      '<?xml version="1.0" encoding="utf-8"?>'
      '<c:calendar-query xmlns:d="DAV:" xmlns:c="urn:ietf:params:xml:ns:caldav">'
      '<d:prop><c:calendar-data/></d:prop>'
      '<c:filter><c:comp-filter name="VCALENDAR"><c:comp-filter name="VTODO"/></c:comp-filter></c:filter></c:calendar-query>',
    );
    return TaskOverlay.apply([
      for (final r in blobs)
        for (final t in parseTasks(r.ics, list.name, doneOnly: true))
          t.withSource(href: _base.replace(path: r.href).toString(), list: list.name, listUrl: list.url.toString(), listColor: list.color),
    ], await OfflineQueue.instance.ops(prefix: 'task.'), listUrl: list.url.toString(), listColor: list.color, listName: list.name, done: true);
  }

  /// Zerlegt ICS-Text in Zeilen (Fortsetzungszeilen werden angehängt) und liefert
  /// je Komponente [name] ihre Eigenschaften.
  static List<Map<String, ({String value, String params})>> _components(String ics, String name) {
    final lines = <String>[];
    for (final raw in ics.split(RegExp(r'\r?\n'))) {
      if ((raw.startsWith(' ') || raw.startsWith('\t')) && lines.isNotEmpty) {
        lines[lines.length - 1] += raw.substring(1);
      } else {
        lines.add(raw);
      }
    }
    final out = <Map<String, ({String value, String params})>>[];
    Map<String, ({String value, String params})>? cur;
    var depth = 0;
    var inAlarm = false;
    for (final l in lines) {
      if (l == 'BEGIN:$name') {
        cur = {};
        depth = 0;
        continue;
      }
      if (cur == null) continue;
      if (l == 'END:$name') {
        out.add(cur);
        cur = null;
        continue;
      }
      if (l.startsWith('BEGIN:')) {
        depth++;
        inAlarm = depth == 1 && l == 'BEGIN:VALARM';
        continue;
      }
      if (l.startsWith('END:')) {
        depth--;
        inAlarm = false;
        continue;
      }
      if (depth > 0) {
        // Erinnerung: nur den Auslöser merken (Dauer relativ zu Beginn oder Ende).
        if (inAlarm && depth == 1 && l.toUpperCase().startsWith('TRIGGER')) {
          final colon = l.indexOf(':');
          if (colon > 0) {
            final head = l.substring(0, colon).toUpperCase();
            if (!head.contains('VALUE=DATE-TIME')) {
              final d = Ics.parseDuration(l.substring(colon + 1));
              if (d != null) {
                final tag = '${(-d.inSeconds / 60).round()}${head.contains('RELATED=END') ? 'e' : ''}';
                final old = cur['@ALARMS']?.value;
                cur['@ALARMS'] = (value: old == null ? tag : '$old,$tag', params: '');
              }
            }
          }
        }
        continue; // z. B. VALARM
      }
      final colon = l.indexOf(':');
      if (colon < 0) continue;
      final head = l.substring(0, colon);
      final semi = head.indexOf(';');
      final key = (semi < 0 ? head : head.substring(0, semi)).toUpperCase();
      cur.putIfAbsent(key, () => (value: l.substring(colon + 1), params: semi < 0 ? '' : head.substring(semi + 1)));
      // Mehrfach vorkommende Eigenschaften: alle Werte getrennt durch \u0001 unter '@NAME'
      if (key == 'ATTACH' || key == 'CATEGORIES' || key == 'RELATED-TO') {
        final old = cur['@$key']?.value;
        final v = l.substring(colon + 1);
        cur['@$key'] = (value: old == null ? v : '$old\u0001$v', params: '');
      }
    }
    return out;
  }

  static String _unIcs(String s) => s
      .replaceAll(r'\n', '\n')
      .replaceAll(r'\N', '\n')
      .replaceAll(r'\,', ',')
      .replaceAll(r'\;', ';')
      .replaceAll(r'\\', r'\');

  /// `(Zeitpunkt, hatUhrzeit)`; `…Z` = UTC, sonst Ortszeit des Geräts.
  static (DateTime, bool)? _parseWhen(({String value, String params})? p) {
    if (p == null) return null;
    final v = p.value.trim();
    final m = RegExp(r'^(\d{4})(\d{2})(\d{2})(?:T(\d{2})(\d{2})(\d{2})?(Z)?)?$').firstMatch(v);
    if (m == null) return null;
    final y = int.parse(m.group(1)!), mo = int.parse(m.group(2)!), d = int.parse(m.group(3)!);
    if (m.group(4) == null) return (DateTime(y, mo, d), false);
    final h = int.parse(m.group(4)!), mi = int.parse(m.group(5)!), sec = int.tryParse(m.group(6) ?? '0') ?? 0;
    final dt = m.group(7) == null ? DateTime(y, mo, d, h, mi, sec) : DateTime.utc(y, mo, d, h, mi, sec).toLocal();
    return (dt, true);
  }

  static List<DavEvent> parseEvents(String ics) {
    final out = <DavEvent>[];
    for (final c in _components(ics, 'VEVENT')) {
      final status = c['STATUS']?.value.toUpperCase();
      if (status == 'CANCELLED') continue;
      final s = _parseWhen(c['DTSTART']);
      if (s == null) continue;
      final e = _parseWhen(c['DTEND']);
      final allDay = !s.$2;
      final end = e?.$1 ?? (allDay ? s.$1.add(const Duration(days: 1)) : s.$1);
      final title = c['SUMMARY'] == null ? '(ohne Titel)' : _unIcs(c['SUMMARY']!.value);
      final loc = c['LOCATION'] == null ? null : _unIcs(c['LOCATION']!.value).trim();
      final alarms = <int>{};
      for (final t in (c['@ALARMS']?.value ?? '').split(',')) {
        if (t.isEmpty) continue;
        final m = int.tryParse(t.endsWith('e') ? t.substring(0, t.length - 1) : t);
        if (m == null) continue;
        alarms.add(t.endsWith('e') ? m - end.difference(s.$1).inMinutes : m);
      }
      out.add(DavEvent(title: title, start: s.$1, end: end, allDay: allDay, location: loc == null || loc.isEmpty ? null : loc, recurring: c.containsKey('RECURRENCE-ID') || c.containsKey('RRULE'), rid: _parseWhen(c['RECURRENCE-ID'])?.$1, alarms: alarms.toList()..sort((a, b) => b.compareTo(a)), color: DavColor.parse(c['COLOR']?.value)));
    }
    return out;
  }

  static List<DavTask> parseTasks(String ics, String? list, {bool doneOnly = false}) {
    final out = <DavTask>[];
    for (final c in _components(ics, 'VTODO')) {
      final status = c['STATUS']?.value.toUpperCase();
      final isDone = status == 'COMPLETED' || c.containsKey('COMPLETED') || (int.tryParse(c['PERCENT-COMPLETE']?.value ?? '') ?? 0) >= 100;
      if (doneOnly) {
        if (status == 'CANCELLED' || !isDone) continue;
      } else if (status == 'CANCELLED' || isDone) {
        continue;
      }
      final due = _parseWhen(c['DUE']);
      final title = c['SUMMARY'] == null ? '(ohne Titel)' : _unIcs(c['SUMMARY']!.value);
      final prio = (int.tryParse(c['PRIORITY']?.value.trim() ?? '') ?? 0).clamp(0, 9);
      final start = _parseWhen(c['DTSTART']);
      final pct = (int.tryParse(c['PERCENT-COMPLETE']?.value.trim() ?? '') ?? 0).clamp(0, 99);
      final desc = c['DESCRIPTION'] == null ? null : _unIcs(c['DESCRIPTION']!.value).trim();
      final tags = <String>[];
      for (final chunk in (c['@CATEGORIES']?.value ?? '').split('\u0001')) {
        for (final t in chunk.split(RegExp(r'(?<!\\),'))) {
          final x = _unIcs(t).trim();
          if (x.isNotEmpty && !tags.contains(x)) tags.add(x);
        }
      }
      String? parent;
      for (final r in (c['@RELATED-TO']?.value ?? '').split('\u0001')) {
        if (r.isEmpty) continue;
        // Standard-Beziehung ist PARENT; Einträge mit RELTYPE=CHILD/SIBLING ignorieren (Parameter werden hier nicht getrennt gehalten)
        parent ??= r.trim();
      }
      if (parent != null && c['RELATED-TO']?.params.toUpperCase().contains('RELTYPE=') == true && !c['RELATED-TO']!.params.toUpperCase().contains('RELTYPE=PARENT')) {
        parent = null;
      }
      final links = [
        for (final a in (c['@ATTACH']?.value ?? '').split('\u0001'))
          if (a.trim().isNotEmpty) a.trim(),
      ];
      final alarms = <int>{};
      for (final t in (c['@ALARMS']?.value ?? '').split(',')) {
        if (t.isEmpty) continue;
        final rel = t.endsWith('e');
        var m = int.tryParse(rel ? t.substring(0, t.length - 1) : t);
        if (m == null) continue;
        // Auf die Fälligkeit beziehen (Beginn-bezogene Erinnerungen umrechnen)
        if (!rel && due != null && start != null) m -= due.$1.difference(start.$1).inMinutes;
        alarms.add(m);
      }
      final rr = c['RRULE']?.value.trim();
      out.add(
        DavTask(
          title: title,
          due: due?.$1,
          dueHasTime: due?.$2 ?? false,
          list: list,
          priority: prio,
          uid: c['UID']?.value.trim(),
          description: desc == null || desc.isEmpty ? null : desc,
          start: start?.$1,
          startHasTime: start?.$2 ?? false,
          percent: pct,
          tags: tags,
          rrule: rr == null || rr.isEmpty ? null : rr,
          alarms: alarms.toList()..sort((a, b) => b.compareTo(a)),
          parentUid: parent,
          links: links,
          color: DavColor.parse(c['COLOR']?.value),
          completedAt: doneOnly ? _parseWhen(c['COMPLETED'])?.$1 : null,
        ),
      );
    }
    return out;
  }


  // ----------------------------------------------------------- Ändern

  static Future<({String body, String? etag})> _get(Uri url) async {
    final client = NextcloudClientExtension.newHttpClient();
    try {
      // Ohne Kompression lesen: komprimierte Antworten bekommen bei manchen Servern einen veränderten ETag (…-gzip, W/…).
      final request = http.Request('GET', url)
        ..headers['Authorization'] = _authHeader
        ..headers['Accept-Encoding'] = 'identity';
      final r = await http.Response.fromStream(await client.send(request));
      if (r.statusCode != 200) throw StateError('Eintrag nicht lesbar (Status ${r.statusCode}).');
      return (body: utf8.decode(r.bodyBytes, allowMalformed: true), etag: normalizeEtag(r.headers['etag']));
    } finally {
      client.close();
    }
  }

  /// ETag für `If-Match` vergleichbar machen: ohne `W/`-Präfix und ohne `-gzip`-Anhängsel.
  static String? normalizeEtag(String? e) {
    if (e == null) return null;
    var v = e.trim();
    if (v.startsWith('W/')) v = v.substring(2);
    v = v.replaceFirst(RegExp(r'-(gzip|br|deflate)(?=")'), '');
    return v.isEmpty ? null : v;
  }

  static Future<void> _putOver(Uri url, String ics, String? etag, {String contentType = 'text/calendar; charset=utf-8'}) async {
    final client = NextcloudClientExtension.newHttpClient();
    try {
      final request = http.Request('PUT', url)
        ..headers.addAll({
          'Authorization': _authHeader,
          'Content-Type': contentType,
          if (etag != null) 'If-Match': etag,
        })
        ..body = ics;
      final r = await http.Response.fromStream(await client.send(request));
      if (r.statusCode == 412) {
        throw StateError('Der Eintrag wurde inzwischen woanders geändert. Bitte neu laden.');
      }
      if (r.statusCode != 201 && r.statusCode != 204) {
        throw StateError('Nextcloud hat die Änderung abgelehnt (Status ${r.statusCode}).');
      }
      if (url.path.endsWith('.ics')) AgendaChanges.agendaChanged();
    } finally {
      client.close();
    }
  }

  static Future<void> delete(String href) async {
    final client = NextcloudClientExtension.newHttpClient();
    try {
      final request = http.Request('DELETE', Uri.parse(href))..headers['Authorization'] = _authHeader;
      final r = await http.Response.fromStream(await client.send(request));
      if (r.statusCode != 204 && r.statusCode != 200) {
        throw StateError('Löschen abgelehnt (Status ${r.statusCode}).');
      }
      if (href.endsWith('.ics')) AgendaChanges.agendaChanged();
    } finally {
      client.close();
    }
  }

  /// Ersetzt/ergänzt/entfernt Eigenschaften der ersten Komponente [comp] eines
  /// ICS-Textes. [props]: Name → neue Zeile (`NAME:wert`) oder null zum Entfernen.
  /// Alles andere bleibt unverändert (Erinnerungen, Teilnehmer, Zeitzonen …).
  static String editComponent(String ics, String comp, Map<String, String?> props, {int index = 0}) {
    final lines = <String>[];
    for (final raw in ics.split(RegExp(r'\r?\n'))) {
      if ((raw.startsWith(' ') || raw.startsWith('\t')) && lines.isNotEmpty) {
        lines[lines.length - 1] += raw.substring(1);
      } else if (raw.isNotEmpty) {
        lines.add(raw);
      }
    }
    final out = <String>[];
    var inside = false, done = false, depth = 0, seen = 0;
    // Schlüssel mit „+“ davor werden nur angehängt (z. B. weitere EXDATE-Zeilen)
    final appends = [for (final e in props.entries) if (e.key.startsWith('+') && e.value != null) e.value!];
    final pending = {for (final e in props.entries) if (!e.key.startsWith('+') && e.value != null) e.key.toUpperCase(): e.value!};
    for (final l in lines) {
      if (!done && l == 'BEGIN:$comp' && seen++ == index) {
        inside = true;
        depth = 0;
        out.add(l);
        continue;
      }
      if (inside && !done) {
        if (l == 'END:$comp') {
          out.addAll(pending.values);
          out.addAll(appends);
          pending.clear();
          done = true;
          inside = false;
          out.add(l);
          continue;
        }
        if (l.startsWith('BEGIN:')) {
          depth++;
        } else if (l.startsWith('END:')) {
          depth--;
        } else if (depth == 0) {
          final colon = l.indexOf(':');
          final head = colon < 0 ? l : l.substring(0, colon);
          final semi = head.indexOf(';');
          final key = (semi < 0 ? head : head.substring(0, semi)).toUpperCase();
          if (!key.startsWith('+') && props.containsKey(key)) {
            final repl = pending.remove(key);
            if (repl != null) out.add(repl);
            continue;
          }
        }
      }
      out.add(l);
    }
    return '${out.join('\r\n')}\r\n';
  }

  static String _whenLines(String name, DateTime d, bool hasTime) =>
      hasTime ? '$name:${_stamp(d.toUtc())}' : '$name;VALUE=DATE:${_dateStr(d)}';

  static String _fmtLocal(DateTime d) => '${_dateStr(d)}T${_two(d.hour)}${_two(d.minute)}00';

  /// Zeile `NAME…:wert` im Format der Vorlage [like] (Zeitzone, ganztägig oder UTC).
  static String _fmtLike(String name, ({String value, String params})? like, DateTime local, bool allDay) {
    if (allDay) return '$name;VALUE=DATE:${_dateStr(local)}';
    final tz = RegExp(r'TZID=([^;:]+)', caseSensitive: false).firstMatch(like?.params ?? '')?.group(1);
    if (tz != null) return '$name;TZID=$tz:${_fmtLocal(local)}';
    return '$name:${_stamp(local.toUtc())}';
  }

  static ({List<String> lines, List<({int a, int b})> blocks}) _blocks(String ics) {
    final lines = <String>[];
    for (final raw in ics.split(RegExp(r'\r?\n'))) {
      if ((raw.startsWith(' ') || raw.startsWith('\t')) && lines.isNotEmpty) {
        lines[lines.length - 1] += raw.substring(1);
      } else if (raw.isNotEmpty) {
        lines.add(raw);
      }
    }
    final blocks = <({int a, int b})>[];
    var a = -1;
    for (var i = 0; i < lines.length; i++) {
      if (lines[i] == 'BEGIN:VEVENT' && a < 0) a = i;
      if (lines[i] == 'END:VEVENT' && a >= 0) {
        blocks.add((a: a, b: i));
        a = -1;
      }
    }
    return (lines: lines, blocks: blocks);
  }

  /// Ändert einen Termin. Mit [moveTo] wandert er in einen anderen Kalender.
  /// Bei Serien muss [scope] gesetzt sein; sonst wird [SeriesChoiceNeeded]
  /// geworfen und der Aufrufer fragt nach.
  static Future<void> updateEvent(
    DavEvent e, {
    required String title,
    required DateTime start,
    required DateTime end,
    required bool allDay,
    String? location,
    DavCollection? moveTo,
    DavScope? scope,
  }) async {
    final href = e.href;
    if (href == null) throw StateError('Dieser Termin kann nicht geändert werden (keine Adresse).');
    final url = Uri.parse(href);
    final cur = await _get(url);
    final comps = _components(cur.body, 'VEVENT');
    final series = comps.any((c) => c.containsKey('RRULE') || c.containsKey('RDATE') || c.containsKey('RECURRENCE-ID'));
    final s0 = allDay ? DateTime(start.year, start.month, start.day) : start;
    final e0 = allDay ? DateTime(end.year, end.month, end.day).add(const Duration(days: 1)) : end;
    final loc = location == null || location.trim().isEmpty ? null : 'LOCATION:${_icsText(location.trim())}';
    final now = _stamp(DateTime.now().toUtc());

    if (!series) {
      final ics = editComponent(cur.body, 'VEVENT', {
        'SUMMARY': 'SUMMARY:${_icsText(title)}',
        'DTSTART': _whenLines('DTSTART', s0, !allDay),
        'DTEND': _whenLines('DTEND', e0, !allDay),
        'DURATION': null,
        'LOCATION': loc,
        'LAST-MODIFIED': 'LAST-MODIFIED:$now',
        'DTSTAMP': 'DTSTAMP:$now',
      });
      await _moveOrPut(url, ics, cur.etag, moveTo, e.calendarUrl);
      return;
    }

    if (scope == null) throw const SeriesChoiceNeeded();
    if (moveTo != null && moveTo.url.toString() != e.calendarUrl) {
      throw StateError('Serientermine lassen sich nicht in einen anderen Kalender verschieben.');
    }
    final masterIdx = comps.indexWhere((c) => c.containsKey('RRULE'));
    final masterStart = masterIdx < 0 ? null : comps[masterIdx]['DTSTART'];
    final rid = e.rid ?? e.start;
    final common = <String, String?>{
      'SUMMARY': 'SUMMARY:${_icsText(title)}',
      'DURATION': null,
      'LOCATION': loc,
      'LAST-MODIFIED': 'LAST-MODIFIED:$now',
      'DTSTAMP': 'DTSTAMP:$now',
    };

    if (scope == DavScope.all) {
      if (masterIdx < 0 || masterStart == null) {
        throw StateError('Die Serie hat keinen Haupttermin in diesem Kalender. Bitte in Nextcloud ändern.');
      }
      final ms = _parseWhen(masterStart);
      if (ms == null) throw StateError('Serienbeginn nicht lesbar.');
      final shift = DateTime(start.year, start.month, start.day).difference(DateTime(e.start.year, e.start.month, e.start.day)).inDays;
      final newStart = allDay
          ? DateTime(ms.$1.year, ms.$1.month, ms.$1.day + shift)
          : DateTime(ms.$1.year, ms.$1.month, ms.$1.day + shift, start.hour, start.minute);
      final newEnd = allDay ? newStart.add(e0.difference(s0)) : newStart.add(end.difference(start));
      final ics = editComponent(cur.body, 'VEVENT', {
        ...common,
        'DTSTART': _fmtLike('DTSTART', masterStart, newStart, allDay),
        'DTEND': _fmtLike('DTEND', masterStart, newEnd, allDay),
      }, index: masterIdx);
      await _putOver(url, ics, cur.etag);
      return;
    }

    // Nur diese Instanz: vorhandene Ausnahme ändern oder neue anlegen
    final ovIdx = comps.indexWhere((c) {
      final r = _parseWhen(c['RECURRENCE-ID'])?.$1;
      return r != null && r.isAtSameMomentAs(rid);
    });
    final times = <String, String?>{
      'DTSTART': _fmtLike('DTSTART', masterStart, s0, allDay),
      'DTEND': _fmtLike('DTEND', masterStart, e0, allDay),
    };
    if (ovIdx >= 0) {
      await _putOver(url, editComponent(cur.body, 'VEVENT', {...common, ...times}, index: ovIdx), cur.etag);
      return;
    }
    final uid = comps.firstWhere((c) => c.containsKey('UID'), orElse: () => {})['UID']?.value;
    if (uid == null) throw StateError('Serie ohne Kennung. Bitte in Nextcloud ändern.');
    final masterAllDay = masterStart != null && !masterStart.value.contains('T');
    final b = _blocks(cur.body);
    final endCal = b.lines.lastIndexOf('END:VCALENDAR');
    if (endCal < 0) throw StateError('Kalendereintrag unlesbar.');
    final block = <String>[
      'BEGIN:VEVENT',
      'UID:$uid',
      'DTSTAMP:$now',
      _fmtLike('RECURRENCE-ID', masterStart, masterAllDay ? DateTime(rid.year, rid.month, rid.day) : rid, masterAllDay),
      'SUMMARY:${_icsText(title)}',
      times['DTSTART']!,
      times['DTEND']!,
      if (loc != null) loc,
      'END:VEVENT',
    ];
    final out = [...b.lines.sublist(0, endCal), ...block, ...b.lines.sublist(endCal)];
    await _putOver(url, '${out.join('\r\n')}\r\n', cur.etag);
  }

  /// Löscht einen Termin; bei Serien je nach [scope] eine Instanz (EXDATE) oder alles.
  static Future<void> deleteEvent(DavEvent e, {DavScope? scope}) async {
    final href = e.href;
    if (href == null) throw StateError('Dieser Termin kann nicht gelöscht werden (keine Adresse).');
    final url = Uri.parse(href);
    final cur = await _get(url);
    final comps = _components(cur.body, 'VEVENT');
    final series = comps.any((c) => c.containsKey('RRULE') || c.containsKey('RDATE') || c.containsKey('RECURRENCE-ID'));
    if (!series || scope == DavScope.all) {
      await delete(href);
      return;
    }
    if (scope == null) throw const SeriesChoiceNeeded();
    final masterIdx = comps.indexWhere((c) => c.containsKey('RRULE'));
    if (masterIdx < 0) throw StateError('Die Serie hat keinen Haupttermin in diesem Kalender. Bitte in Nextcloud ändern.');
    final masterStart = comps[masterIdx]['DTSTART'];
    final rid = e.rid ?? e.start;
    final masterAllDay = masterStart != null && !masterStart.value.contains('T');
    var ics = editComponent(cur.body, 'VEVENT', {
      '+EXDATE': _fmtLike('EXDATE', masterStart, masterAllDay ? DateTime(rid.year, rid.month, rid.day) : rid, masterAllDay),
      'LAST-MODIFIED': 'LAST-MODIFIED:${_stamp(DateTime.now().toUtc())}',
    }, index: masterIdx);
    // vorhandene Ausnahme dieser Instanz entfernen
    final ovIdx = comps.indexWhere((c) {
      final r = _parseWhen(c['RECURRENCE-ID'])?.$1;
      return r != null && r.isAtSameMomentAs(rid);
    });
    if (ovIdx >= 0) {
      final b = _blocks(ics);
      if (ovIdx < b.blocks.length) {
        final r = b.blocks[ovIdx];
        final lines = [...b.lines.sublist(0, r.a), ...b.lines.sublist(r.b + 1)];
        ics = '${lines.join('\r\n')}\r\n';
      }
    }
    await _putOver(url, ics, cur.etag);
  }

  static Future<void> _moveOrPut(Uri url, String ics, String? etag, DavCollection? moveTo, String? currentUrl) async {
    if (moveTo != null && moveTo.url.toString() != currentUrl) {
      final name = url.pathSegments.isEmpty ? '${_newUid()}.ics' : url.pathSegments.last;
      await _put(moveTo.url.resolve(name), 'text/calendar; charset=utf-8', ics, 'den Eintrag');
      await delete(url.toString());
    } else {
      await _putOver(url, ics, etag);
    }
  }

  /// Ändert eine Aufgabe: Titel, Fälligkeit ([due] null = keine), erledigt oder wieder offen ([reopen]).
  static Future<void> updateTaskNow(
    DavTask t, {
    String? title,
    bool changeDue = false,
    DateTime? due,
    bool dueHasTime = false,
    bool complete = false,
    bool reopen = false,
    bool changePriority = false,
    int priority = 0,
  }) async {
    final href = t.href;
    if (href == null) throw StateError('Diese Aufgabe kann nicht geändert werden (keine Adresse).');
    final url = Uri.parse(href);
    final cur = await _get(url);
    final now = _stamp(DateTime.now().toUtc());
    final props = <String, String?>{
      'LAST-MODIFIED': 'LAST-MODIFIED:$now',
      'DTSTAMP': 'DTSTAMP:$now',
    };
    if (title != null) props['SUMMARY'] = 'SUMMARY:${_icsText(title)}';
    if (changeDue) props['DUE'] = due == null ? null : _whenLines('DUE', due, dueHasTime);
    if (changePriority) props['PRIORITY'] = priority <= 0 ? null : 'PRIORITY:$priority';
    // Wiederkehrende Aufgabe: nicht abschließen, sondern auf den nächsten Termin schieben
    final cur0 = complete ? parseTasks(cur.body, null).firstOrNull : null;
    final rr = cur0?.rrule;
    final nextDue = rr != null && cur0!.due != null ? TaskRepeat.next(cur0.due!, rr) : null;
    final nextStart = rr != null && cur0!.start != null ? TaskRepeat.next(cur0.start!, rr) : null;
    if (complete && rr != null && (nextDue != null || nextStart != null)) {
      if (nextDue != null) props['DUE'] = _whenLocal('DUE', nextDue, cur0!.dueHasTime);
      if (nextStart != null) props['DTSTART'] = _whenLocal('DTSTART', nextStart, cur0!.startHasTime);
      props['STATUS'] = 'STATUS:NEEDS-ACTION';
      props['PERCENT-COMPLETE'] = null;
      await _putOver(url, editComponent(cur.body, 'VTODO', props), cur.etag);
      return;
    }
    if (reopen) {
      // Erledigt rückgängig: wieder offen, ohne Erledigt-Zeitpunkt.
      props['STATUS'] = 'STATUS:NEEDS-ACTION';
      props['COMPLETED'] = null;
      props['PERCENT-COMPLETE'] = null;
    }
    if (complete) {
      props['STATUS'] = 'STATUS:COMPLETED';
      props['COMPLETED'] = 'COMPLETED:$now';
      props['PERCENT-COMPLETE'] = 'PERCENT-COMPLETE:100';
    }
    await _putOver(url, editComponent(cur.body, 'VTODO', props), cur.etag);
    if (complete) {
      try {
        onTaskCompleted?.call(href);
      } on Object {
        // Hinweis ans Widget ist nur eine Zugabe
      }
    }
  }


  // ------------------------------------------- Aufgaben: offline vormerken

  /// Ist die Aufgabe nur lokal vorgemerkt (noch nicht in Nextcloud angelegt)?
  static bool isLocalHref(String? href) => href != null && href.startsWith('offline:');

  static const _waitsMsg = 'Diese Aufgabe wartet noch auf die Übertragung und kann erst danach geändert werden.';

  /// Überträgt wartende Aufgaben-Änderungen; gibt `true` zurück, wenn danach nichts mehr wartet.
  static Future<bool> _flushTasks() => _flushPrefix('task.');

  /// Überträgt wartende Änderungen einer Art (`task.`, `contact.`); `true`, wenn danach nichts mehr wartet.
  static Future<bool> _flushPrefix(String prefix) async {
    ensureQueueHandlers();
    final q = OfflineQueue.instance;
    try {
      if (await q.waiting(prefix: prefix) == 0) return true;
      if (NetErrors.recentlyOffline) return false;
      await q.flush(prefix: prefix).timeout(Duration(seconds: prefix == 'contact.' ? 25 : 12));
      return await q.waiting(prefix: prefix) == 0;
    } on TimeoutException {
      NetErrors.markOffline();
      return false;
    } on Object {
      return false;
    }
  }

  /// Führt [now] aus. Fällt das Netz aus (oder warten schon ältere Änderungen), wird [queue] vorgemerkt.
  static Future<R> _orQueue<R>(Future<R> Function() now, Future<R> Function() queue, {String prefix = 'task.'}) async {
    if (NetErrors.recentlyOffline) return queue();
    if (!await _flushPrefix(prefix)) return queue();
    try {
      // Ohne Zeitgrenze hängt ein Schreibversuch bei schlechtem Netz minutenlang; nach 12 s wird vorgemerkt.
      final r = await now().timeout(const Duration(seconds: 12));
      NetErrors.markOnline();
      return r;
    } on Object catch (e) {
      if (!NetErrors.isOffline(e)) rethrow;
      NetErrors.markOffline();
      return queue();
    }
  }

  /// Ändert eine Aufgabe: Titel, Fälligkeit ([due] null = keine), erledigt oder wieder offen ([reopen]).
  /// Ohne Netz wird die Änderung vorgemerkt und später übertragen.
  static Future<void> updateTask(
    DavTask t, {
    String? title,
    bool changeDue = false,
    DateTime? due,
    bool dueHasTime = false,
    bool complete = false,
    bool reopen = false,
    bool changePriority = false,
    int priority = 0,
  }) async {
    final href = t.href;
    if (href == null) throw StateError('Diese Aufgabe kann nicht geändert werden (keine Adresse).');
    if (isLocalHref(href)) throw StateError(_waitsMsg);
    final args = {
      'href': href,
      'label': t.title,
      if (title != null) 'title': title,
      if (changeDue) 'cd': 1,
      if (changeDue && due != null) 'due': due.millisecondsSinceEpoch,
      if (dueHasTime) 'dh': 1,
      if (complete) 'done': 1,
      if (reopen) 'reopen': 1,
      if (changePriority) 'cp': 1,
      if (changePriority) 'prio': priority,
    };
    await _orQueue<void>(
      () => updateTaskNow(t, title: title, changeDue: changeDue, due: due, dueHasTime: dueHasTime, complete: complete, reopen: reopen, changePriority: changePriority, priority: priority),
      () async {
        final q = OfflineQueue.instance;
        if (reopen) {
          // „Erledigt“ wurde noch gar nicht übertragen: einfach zurücknehmen.
          final ops = await q.ops(prefix: 'task.update');
          final open = ops.where((o) => o.data['href'] == href && o.data['done'] == 1 && !o.rejected).toList();
          if (open.isNotEmpty) {
            await q.removeWhere((o) => o.id == open.last.id);
            return;
          }
        }
        await q.enqueue('task.update', args);
      },
    );
  }

  /// Schreibt alle Felder von [t] in die vorhandene Aufgabe (Adresse aus [t.href]). Ohne Netz wird vorgemerkt.
  static Future<void> saveTask(DavTask t) async {
    final href = t.href;
    if (href == null) throw StateError('Diese Aufgabe kann nicht geändert werden (keine Adresse).');
    if (isLocalHref(href)) throw StateError(_waitsMsg);
    await _orQueue<void>(() => saveTaskNow(t), () async {
      await OfflineQueue.instance.enqueue('task.save', {'task': t.toJson(), 'label': t.title});
    });
  }

  /// Aufgabe samt offenen Unteraufgaben in eine andere Liste. Nur online;
  /// jede Datei zieht in einem Schritt um und wird nie überschrieben.
  static Future<void> moveTask(DavTask t, DavCollection from, DavCollection to) async {
    final href = t.href;
    if (href == null || isLocalHref(href)) throw StateError(_waitsMsg);
    const limit = Duration(seconds: 12);
    final open = await fetchOpenTasks(from).timeout(limit);
    final all = [t];
    for (var i = 0; i < all.length; i++) {
      final uid = all[i].uid;
      if (uid != null) all.addAll(open.where((c) => c.parentUid == uid && !all.any((a) => a.uid == c.uid)));
    }
    // Die Hauptaufgabe zuletzt: bricht es ab, lässt sich der Schritt wiederholen.
    for (final task in all.reversed) {
      final source = task.href;
      if (source == null || isLocalHref(source)) continue;
      final url = davResolve(source);
      final r = await davSend('MOVE', url, headers: {'Destination': to.url.resolve(url.pathSegments.last).toString(), 'Overwrite': 'F'}).timeout(limit);
      if (r.statusCode != 201 && r.statusCode != 204) throw StateError('Verschieben abgelehnt (Status ${r.statusCode}).');
    }
    AgendaChanges.agendaChanged();
  }

  /// Legt eine Aufgabe mit allen Feldern von [t] in [list] an; liefert die UID. Ohne Netz wird vorgemerkt.
  static Future<String> addTask(DavCollection list, DavTask t) async {
    final uid = t.uid ?? _newUid();
    final withUid = DavTask(
      title: t.title, due: t.due, dueHasTime: t.dueHasTime, list: list.name, href: t.href, listUrl: list.url.toString(), priority: t.priority, uid: uid,
      description: t.description, start: t.start, startHasTime: t.startHasTime, percent: t.percent, tags: t.tags, rrule: t.rrule, alarms: t.alarms,
      parentUid: t.parentUid, links: t.links, color: t.color, listColor: list.color,
    );
    await _orQueue<void>(() async {
      await addTaskNow(list, withUid);
    }, () async {
      await OfflineQueue.instance.enqueue('task.add', {'list': list.url.toString(), 'task': withUid.toJson(), 'label': t.title});
    });
    return uid;
  }

  /// Legt eine einfache Aufgabe an (Schnell-Dialog). Ohne Netz wird vorgemerkt.
  static Future<void> createTask({
    required DavCollection list,
    required String summary,
    required DateTime due,
    required bool dueHasTime,
    bool noDue = false,
    int priority = 0,
  }) async {
    final t = DavTask(title: summary, due: noDue ? null : due, dueHasTime: dueHasTime, priority: priority, uid: _newUid());
    await _orQueue<void>(
      () => createTaskNow(list: list, summary: summary, due: due, dueHasTime: dueHasTime, noDue: noDue, priority: priority),
      () async {
        await OfflineQueue.instance.enqueue('task.add', {'list': list.url.toString(), 'task': t.toJson(), 'label': summary});
      },
    );
  }

  /// Löscht eine Aufgabe. Ohne Netz wird vorgemerkt; Änderungen, die noch auf dieselbe Aufgabe warten, entfallen.
  static Future<void> deleteTask(String href, {String? title}) async {
    final q = OfflineQueue.instance;
    if (isLocalHref(href)) {
      final uid = href.substring('offline:'.length);
      await q.removeWhere((o) => o.kind == 'task.add' && (o.data['task'] as Map?)?['i'] == uid);
      return;
    }
    await _orQueue<void>(() => delete(href), () async {
      await q.removeWhere((o) => o.kind.startsWith('task.') && o.kind != 'task.add' && (o.data['href'] == href || ((o.data['task'] as Map?)?['f'] == href)));
      await q.enqueue('task.delete', {'href': href, if (title != null) 'label': title});
    });
  }

  /// Wird von der Warteschlange aufgerufen: führt eine vorgemerkte Aufgaben-Änderung wirklich aus.
  static Future<void> runTaskOp(OfflineOp op) async {
    final d = op.data;
    switch (op.kind) {
      case 'task.update':
        await updateTaskNow(
          DavTask(title: '', href: d['href'] as String),
          title: d['title'] as String?,
          changeDue: d['cd'] == 1,
          due: d['due'] == null ? null : DateTime.fromMillisecondsSinceEpoch(d['due'] as int),
          dueHasTime: d['dh'] == 1,
          complete: d['done'] == 1,
          reopen: d['reopen'] == 1,
          changePriority: d['cp'] == 1,
          priority: (d['prio'] as int?) ?? 0,
        );
      case 'task.save':
        await saveTaskNow(DavTask.fromJson(Map<String, dynamic>.from(d['task'] as Map)));
      case 'task.add':
        final t = DavTask.fromJson(Map<String, dynamic>.from(d['task'] as Map));
        try {
          await addTaskNow(DavCollection(name: t.list ?? '', url: Uri.parse(d['list'] as String)), t);
        } on StateError catch (e) {
          // 412: Die Aufgabe liegt schon dort (die erste Übertragung kam an, nur die Antwort ging verloren).
          if (!e.message.contains('412')) rethrow;
        }
      case 'task.delete':
        try {
          await delete(d['href'] as String);
        } on StateError catch (e) {
          if (!e.message.contains('404')) rethrow; // schon weg = gewünschter Zustand
        }
    }
  }

  static bool _taskHandlerSet = false;

  /// Meldet die Aufgaben-Übertragung bei der Warteschlange an (einmal beim Start oder beim ersten Zugriff).
  static void ensureQueueHandlers() {
    if (_taskHandlerSet) return;
    _taskHandlerSet = true;
    OfflineQueue.instance.handlers['task'] = runTaskOp;
    OfflineQueue.instance.handlers['contact'] = runContactOp;
  }

  /// Wird nach dem Erledigen einer Aufgabe aufgerufen (App: Widgets sofort aktualisieren).
  static void Function(String href)? onTaskCompleted;

  /// Alle bearbeitbaren Eigenschaften einer Aufgabe als Zeilen für [editComponent].
  /// `null` = Eigenschaft entfernen.
  static Map<String, String?> taskEditProps(DavTask t) {
    final props = <String, String?>{
      'SUMMARY': 'SUMMARY:${_icsText(t.title)}',
      'DESCRIPTION': (t.description == null || t.description!.trim().isEmpty) ? null : 'DESCRIPTION:${_icsText(t.description!.trim())}',
      'DTSTART': t.start == null ? null : _whenLocal('DTSTART', t.start!, t.startHasTime),
      'DUE': t.due == null ? null : _whenLocal('DUE', t.due!, t.dueHasTime),
      'PRIORITY': t.priority <= 0 ? null : 'PRIORITY:${t.priority}',
      'PERCENT-COMPLETE': t.percent <= 0 ? null : 'PERCENT-COMPLETE:${t.percent.clamp(0, 99)}',
      'STATUS': t.percent > 0 ? 'STATUS:IN-PROCESS' : 'STATUS:NEEDS-ACTION',
      'CATEGORIES': t.tags.isEmpty ? null : 'CATEGORIES:${t.tags.map(_icsText).join(',')}',
      'RRULE': (t.rrule == null || t.rrule!.isEmpty) ? null : 'RRULE:${t.rrule}',
      'RELATED-TO': t.parentUid == null ? null : 'RELATED-TO;RELTYPE=PARENT:${t.parentUid}',
      'COLOR': t.color == null ? null : 'COLOR:${DavColor.hex(t.color!)}',
    };
    if (t.links.isEmpty) {
      props['ATTACH'] = null;
    } else {
      props['ATTACH'] = 'ATTACH:${t.links.first}';
      for (var i = 1; i < t.links.length; i++) {
        props['+ATTACH$i'] = 'ATTACH:${t.links[i]}';
      }
    }
    return props;
  }

  /// Datum/Zeit als schwebende Ortszeit (ohne Zeitzone): so bleibt „9:00" auf allen Geräten 9:00.
  static String _whenLocal(String name, DateTime d, bool hasTime) =>
      hasTime ? '$name:${_fmtLocal(d)}' : '$name;VALUE=DATE:${_dateStr(d)}';

  /// Erinnerungsblöcke (VALARM) für [minutes] vor Fälligkeit/Beginn.
  static List<String> taskAlarmLines(List<int> minutes, {required bool relatedToDue}) => [
    for (final m in minutes) ...[
      'BEGIN:VALARM',
      'ACTION:DISPLAY',
      'DESCRIPTION:Erinnerung',
      'TRIGGER;RELATED=${relatedToDue ? 'END' : 'START'}:${m <= 0 ? 'PT0S' : '-PT${m}M'}',
      'END:VALARM',
    ],
  ];

  /// Ersetzt alle VALARM-Blöcke der ersten Aufgabe durch [alarmLines].
  static String replaceTaskAlarms(String ics, List<String> alarmLines) {
    final lines = <String>[];
    for (final raw in ics.split(RegExp(r'\r?\n'))) {
      if ((raw.startsWith(' ') || raw.startsWith('\t')) && lines.isNotEmpty) {
        lines[lines.length - 1] += raw.substring(1);
      } else if (raw.isNotEmpty) {
        lines.add(raw);
      }
    }
    final out = <String>[];
    var inTodo = false, inAlarm = false, done = false;
    for (final l in lines) {
      if (!done && l == 'BEGIN:VTODO') inTodo = true;
      if (inTodo && l == 'BEGIN:VALARM') {
        inAlarm = true;
        continue;
      }
      if (inAlarm) {
        if (l == 'END:VALARM') inAlarm = false;
        continue;
      }
      if (inTodo && l == 'END:VTODO') {
        out.addAll(alarmLines);
        inTodo = false;
        done = true;
      }
      out.add(l);
    }
    return '${out.join('\r\n')}\r\n';
  }

  /// Schreibt alle Felder von [t] in die vorhandene Aufgabe (Adresse aus [t.href]).
  static Future<void> saveTaskNow(DavTask t) async {
    final href = t.href;
    if (href == null) throw StateError('Diese Aufgabe kann nicht geändert werden (keine Adresse).');
    final url = Uri.parse(href);
    final cur = await _get(url);
    final now = _stamp(DateTime.now().toUtc());
    final props = {'LAST-MODIFIED': 'LAST-MODIFIED:$now', 'DTSTAMP': 'DTSTAMP:$now', ...taskEditProps(t)};
    var ics = editComponent(cur.body, 'VTODO', props);
    ics = replaceTaskAlarms(ics, taskAlarmLines(t.alarms, relatedToDue: t.due != null));
    await _putOver(url, ics, cur.etag);
  }

  /// Legt eine Aufgabe mit allen Feldern von [t] in [list] an; liefert die UID.
  static Future<String> addTaskNow(DavCollection list, DavTask t) async {
    final uid = t.uid ?? _newUid();
    final now = _stamp(DateTime.now().toUtc());
    final p = taskEditProps(t);
    final body = <String>[
      'BEGIN:VTODO',
      'UID:$uid',
      'DTSTAMP:$now',
      'CREATED:$now',
      'LAST-MODIFIED:$now',
      for (final e in p.entries)
        if (e.value != null) e.value!,
      ...taskAlarmLines(t.alarms, relatedToDue: t.due != null),
      'END:VTODO',
    ];
    await _put(list.url.resolve('$uid.ics'), 'text/calendar; charset=utf-8', _calendar(body), 'die Aufgabe');
    return uid;
  }

  static String _icsText(String s) => s
      .replaceAll(r'\', r'\\')
      .replaceAll(';', r'\;')
      .replaceAll(',', r'\,')
      .replaceAll('\r\n', r'\n')
      .replaceAll('\n', r'\n');

  static String _two(int n) => n.toString().padLeft(2, '0');

  static String _dateStr(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}${_two(d.month)}${_two(d.day)}';

  /// UTC-Zeitstempel `20261203T130000Z`.
  static String _stamp(DateTime utc) =>
      '${_dateStr(utc)}T${_two(utc.hour)}${_two(utc.minute)}${_two(utc.second)}Z';

  static String _newUid() {
    final r = Random.secure();
    return List.generate(
      16,
      (_) => r.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
  }

  static Future<void> _put(
    Uri url,
    String contentType,
    String body,
    String what,
  ) async {
    final client = NextcloudClientExtension.newHttpClient();
    try {
      final request = http.Request('PUT', url)
        ..headers.addAll({
          'Authorization': _authHeader,
          'Content-Type': contentType,
          'If-None-Match': '*',
        })
        ..body = body;
      final response = await http.Response.fromStream(
        await client.send(request),
      );
      if (response.statusCode != 201 && response.statusCode != 204) {
        _log.warning('$what abgelehnt: Status ${response.statusCode}');
        throw StateError(
          'Nextcloud hat $what abgelehnt (Status ${response.statusCode}).',
        );
      }
      if (url.path.endsWith('.ics')) AgendaChanges.agendaChanged();
    } finally {
      client.close();
    }
  }

  // ------------------------------------------- Rohzugriff für lib/data/calendar

  /// Eine beliebige DAV-Anfrage mit den gespeicherten Zugangsdaten (Kalender-Datenschicht).
  static Future<http.Response> davSend(
    String method,
    Uri url, {
    Map<String, String> headers = const {},
    String? body,
  }) async {
    final reason = notReadyReason();
    if (reason != null) throw StateError(reason);
    final client = NextcloudClientExtension.newHttpClient();
    try {
      final request = http.Request(method, url)
        ..headers['Authorization'] = _authHeader
        ..headers.addAll(headers);
      if (body != null) request.body = body;
      return await http.Response.fromStream(await client.send(request));
    } finally {
      client.close();
    }
  }

  /// Anmelde-Kopfzeile für eigene DAV-Anfragen (Ablage).
  static String get davAuthHeader => _authHeader;

  /// Absolute Adresse zu einem Pfad/Verweis des Servers.
  static Uri davResolve(String hrefOrPath) => _base.resolve(hrefOrPath);

  /// Adresse unterhalb der Serverwurzel (berücksichtigt einen Unterpfad).
  static Uri davUri(String path) => _davUri(path);

  /// Nutzerkennung für DAV-Adressen.
  static Future<String> davUserId() => _userId();

  static String unescapeXml(String s) => _unescape(s);

  static String? _myAddress;

  /// Deine Adresse für Einladungen (aus `calendar-user-address-set`); nur mit dieser als ORGANIZER
  /// verschickt der Server Einladungen. Bleibt für die Sitzung gemerkt, null bei Fehlern.
  static Future<String?> userAddress() async {
    if (_myAddress != null) return _myAddress;
    try {
      for (final a in await labUserAddresses()) {
        final t = a.trim();
        final m = t.toLowerCase().startsWith('mailto:') ? t.substring(7).trim() : t;
        if (m.contains('@')) return _myAddress = m;
      }
    } on Object {
      // Offline oder nicht angemeldet.
    }
    return null;
  }

  /// Frei/Belegt-Abfrage (iTIP VFREEBUSY über den Postausgang des Kalenders). Je Adresse:
  /// `true` = belegt im Zeitraum, `false` = frei, `null` = unbekannt (kein Nutzer dieses Servers
  /// oder Abfrage abgelehnt). Wirft nur, wenn der Server gar nicht antwortet.
  static Future<Map<String, bool?>> freeBusy(List<String> emails, DateTime start, DateTime end) async {
    final reason = notReadyReason();
    if (reason != null) throw StateError(reason);
    final me = await userAddress();
    if (me == null) throw StateError('Deine Adresse konnte nicht gelesen werden.');
    final uid = await _userId();
    final now = _stamp(DateTime.now().toUtc());
    final body = _calendar([
      'METHOD:REQUEST',
      'BEGIN:VFREEBUSY',
      'UID:fb-${DateTime.now().microsecondsSinceEpoch}',
      'DTSTAMP:$now',
      'DTSTART:${_stamp(start.toUtc())}',
      'DTEND:${_stamp(end.toUtc())}',
      'ORGANIZER:mailto:$me',
      for (final a in emails) 'ATTENDEE:mailto:$a',
      'END:VFREEBUSY',
    ]);
    final client = NextcloudClientExtension.newHttpClient();
    try {
      final request = http.Request('POST', _davUri('/remote.php/dav/calendars/$uid/outbox/'))
        ..headers.addAll({'Authorization': _authHeader, 'Content-Type': 'text/calendar; charset=utf-8'})
        ..body = body;
      final r = await http.Response.fromStream(await client.send(request));
      if (r.statusCode >= 300) throw StateError('Der Server hat die Abfrage abgelehnt (${r.statusCode}).');
      return parseFreeBusy(utf8.decode(r.bodyBytes, allowMalformed: true), emails, start, end);
    } finally {
      client.close();
    }
  }

  /// Wertet die Antwort auf eine Frei/Belegt-Abfrage aus.
  @visibleForTesting
  static Map<String, bool?> parseFreeBusy(String xml, List<String> emails, DateTime start, DateTime end) {
    final out = {for (final e in emails) e.toLowerCase(): null as bool?};
    for (final m in RegExp(r'<(?:\w+:)?response>(.*?)</(?:\w+:)?response>', dotAll: true).allMatches(xml)) {
      final block = m.group(1)!;
      final rec = RegExp(r'mailto:([^<\s]+)', caseSensitive: false).firstMatch(block)?.group(1)?.trim().toLowerCase();
      if (rec == null || !out.containsKey(rec)) continue;
      final status = RegExp(r'<(?:\w+:)?request-status>\s*([^<]*)<', caseSensitive: false).firstMatch(block)?.group(1)?.trim() ?? '';
      if (!status.startsWith('2')) continue;
      final data = _unescape(RegExp(r'<(?:\w+:)?calendar-data[^>]*>(.*?)</(?:\w+:)?calendar-data>', dotAll: true).firstMatch(block)?.group(1) ?? '');
      var busy = false;
      for (final l in data.replaceAll('\r', '').replaceAll(RegExp(r'\n[ \t]'), '').split('\n')) {
        if (!l.toUpperCase().startsWith('FREEBUSY')) continue;
        final type = RegExp(r'FBTYPE=([A-Z-]+)', caseSensitive: false).firstMatch(l)?.group(1)?.toUpperCase() ?? 'BUSY';
        if (type == 'FREE') continue;
        final v = l.substring(l.indexOf(':') + 1);
        for (final range in v.split(',')) {
          final parts = range.trim().split('/');
          if (parts.length != 2) continue;
          final a = _fbTime(parts[0]);
          if (a == null) continue;
          final b = _fbTime(parts[1]) ?? _fbPlus(a, parts[1]);
          if (b != null && a.isBefore(end.toUtc()) && b.isAfter(start.toUtc())) busy = true;
        }
      }
      out[rec] = busy;
    }
    return out;
  }

  static DateTime? _fbTime(String v) {
    final m = RegExp(r'^(\d{4})(\d{2})(\d{2})T(\d{2})(\d{2})(\d{2})Z?$').firstMatch(v.trim());
    if (m == null) return null;
    return DateTime.utc(int.parse(m[1]!), int.parse(m[2]!), int.parse(m[3]!), int.parse(m[4]!), int.parse(m[5]!), int.parse(m[6]!));
  }

  static DateTime? _fbPlus(DateTime a, String dur) {
    final m = RegExp(r'^P(?:(\d+)D)?(?:T(?:(\d+)H)?(?:(\d+)M)?(?:(\d+)S)?)?$').firstMatch(dur.trim());
    if (m == null) return null;
    return a.add(Duration(days: int.parse(m[1] ?? '0'), hours: int.parse(m[2] ?? '0'), minutes: int.parse(m[3] ?? '0'), seconds: int.parse(m[4] ?? '0')));
  }

  // ------------------------------------------------- Labor (Phase 0, nur Prüfungen)

  /// Adressen des Nutzers laut Server (`calendar-user-address-set`). Nur wenn der
  /// ORGANIZER einer davon entspricht, plant der Server Einladungen.
  static Future<List<String>> labUserAddresses() async {
    final reason = notReadyReason();
    if (reason != null) throw StateError(reason);
    final uid = await _userId();
    final client = NextcloudClientExtension.newHttpClient();
    try {
      final request = http.Request('PROPFIND', _davUri('/remote.php/dav/principals/users/$uid/'))
        ..headers.addAll({'Authorization': _authHeader, 'Depth': '0', 'Content-Type': 'application/xml; charset=utf-8'})
        ..body = '<?xml version="1.0" encoding="utf-8"?><d:propfind xmlns:d="DAV:" xmlns:c="urn:ietf:params:xml:ns:caldav">'
            '<d:prop><c:calendar-user-address-set/></d:prop></d:propfind>';
      final r = await http.Response.fromStream(await client.send(request));
      final body = utf8.decode(r.bodyBytes, allowMalformed: true);
      return [
        for (final m in RegExp(r'<(?:\w+:)?href>\s*(mailto:[^<]+)</(?:\w+:)?href>', caseSensitive: false).allMatches(body))
          _unescape(m.group(1)!.trim()),
      ];
    } finally {
      client.close();
    }
  }

  /// Legt einen Test-Termin mit fester [uid] an und meldet, was der Server antwortet.
  /// Mit [organizer] und [attendee] zum Prüfen der Einladungs-Mails (ohne SCHEDULE-AGENT).
  static Future<({int status, String? scheduleTag, String? etag})> labPutEvent({
    required DavCollection calendar,
    required String uid,
    required String summary,
    required DateTime start,
    String? organizer,
    String? attendee,
  }) async {
    final reason = notReadyReason();
    if (reason != null) throw StateError(reason);
    final now = _stamp(DateTime.now().toUtc());
    final ics = _calendar([
      'BEGIN:VEVENT',
      'UID:$uid',
      'DTSTAMP:$now',
      'SUMMARY:${_icsText(summary)}',
      'DTSTART:${_stamp(start.toUtc())}',
      'DTEND:${_stamp(start.add(const Duration(hours: 1)).toUtc())}',
      if (organizer != null && attendee != null) ...[
        'ORGANIZER:mailto:$organizer',
        'ATTENDEE;ROLE=REQ-PARTICIPANT;PARTSTAT=NEEDS-ACTION;RSVP=TRUE:mailto:$attendee',
      ],
      'END:VEVENT',
    ]);
    final client = NextcloudClientExtension.newHttpClient();
    try {
      final request = http.Request('PUT', calendar.url.resolve('$uid.ics'))
        ..headers.addAll({'Authorization': _authHeader, 'Content-Type': 'text/calendar; charset=utf-8'})
        ..body = ics;
      final r = await http.Response.fromStream(await client.send(request));
      return (status: r.statusCode, scheduleTag: r.headers['schedule-tag'], etag: r.headers['etag']);
    } finally {
      client.close();
    }
  }

  /// Sucht in den Kalendern nach einem Termin mit dieser UID (Kalendername + Adresse).
  static Future<List<({String calendar, String href, String summary})>> labFindUid(
    List<DavCollection> calendars,
    String uid,
  ) async {
    final out = <({String calendar, String href, String summary})>[];
    for (final c in calendars) {
      final blobs = await _report(
        c.url,
        '<?xml version="1.0" encoding="utf-8"?>'
        '<c:calendar-query xmlns:d="DAV:" xmlns:c="urn:ietf:params:xml:ns:caldav">'
        '<d:prop><c:calendar-data/></d:prop>'
        '<c:filter><c:comp-filter name="VCALENDAR"><c:comp-filter name="VEVENT">'
        '<c:prop-filter name="UID"><c:text-match collation="i;octet">${uid.replaceAll('&', '&amp;')}</c:text-match></c:prop-filter>'
        '</c:comp-filter></c:comp-filter></c:filter></c:calendar-query>',
      );
      for (final b in blobs) {
        final m = RegExp(r'^SUMMARY[^:]*:(.*)$', multiLine: true).firstMatch(b.ics);
        out.add((calendar: c.name, href: b.href, summary: m?.group(1)?.trim() ?? ''));
      }
    }
    return out;
  }

  static String _calendar(List<String> component) => [
    'BEGIN:VCALENDAR',
    'VERSION:2.0',
    'PRODID:-//Feder//Nextcloud//DE',
    ...component,
    'END:VCALENDAR',
  ].join('\r\n') + '\r\n';

  /// Legt eine Aufgabe an. [due] mit Uhrzeit nur, wenn [dueHasTime].
  static Future<void> createTaskNow({
    required DavCollection list,
    required String summary,
    required DateTime due,
    required bool dueHasTime,
    bool noDue = false,
    int priority = 0,
  }) async {
    final uid = _newUid();
    final now = _stamp(DateTime.now().toUtc());
    final dueLine = dueHasTime
        ? 'DUE:${_dateStr(due)}T${_two(due.hour)}${_two(due.minute)}00'
        : 'DUE;VALUE=DATE:${_dateStr(due)}';
    final ics = _calendar([
      'BEGIN:VTODO',
      'UID:$uid',
      'DTSTAMP:$now',
      'CREATED:$now',
      'LAST-MODIFIED:$now',
      'SUMMARY:${_icsText(summary)}',
      if (!noDue) dueLine,
      if (priority > 0) 'PRIORITY:$priority',
      'STATUS:NEEDS-ACTION',
      'END:VTODO',
    ]);
    await _put(
      list.url.resolve('$uid.ics'),
      'text/calendar; charset=utf-8',
      ics,
      'die Aufgabe',
    );
  }

  /// Legt einen Termin an. Ganztägig: nur Datum. Sonst [start] bis [end]
  /// (Ortszeit des Geräts, wird als UTC gespeichert).
  static Future<void> createEvent({
    required DavCollection calendar,
    required String summary,
    required DateTime start,
    required DateTime end,
    required bool allDay,
    String? location,
  }) async {
    final uid = _newUid();
    final now = _stamp(DateTime.now().toUtc());
    final String startLine;
    final String endLine;
    if (allDay) {
      final day = DateTime(start.year, start.month, start.day);
      final next = DateTime(day.year, day.month, day.day + 1);
      startLine = 'DTSTART;VALUE=DATE:${_dateStr(day)}';
      endLine = 'DTEND;VALUE=DATE:${_dateStr(next)}';
    } else {
      startLine = 'DTSTART:${_stamp(start.toUtc())}';
      endLine = 'DTEND:${_stamp(end.toUtc())}';
    }
    final ics = _calendar([
      'BEGIN:VEVENT',
      'UID:$uid',
      'DTSTAMP:$now',
      'CREATED:$now',
      'LAST-MODIFIED:$now',
      'SUMMARY:${_icsText(summary)}',
      startLine,
      endLine,
      if (location != null && location.trim().isNotEmpty) 'LOCATION:${_icsText(location.trim())}',
      'TRANSP:OPAQUE',
      'STATUS:CONFIRMED',
      'END:VEVENT',
    ]);
    await _put(
      calendar.url.resolve('$uid.ics'),
      'text/calendar; charset=utf-8',
      ics,
      'den Termin',
    );
  }

  static String _vcardText(String s) => s
      .replaceAll(r'\', r'\\')
      .replaceAll(';', r'\;')
      .replaceAll(',', r'\,')
      .replaceAll('\n', r'\n');

  static String _telType(String label) => switch (label) {
    'Mobil' => 'CELL',
    'Arbeit' => 'WORK',
    'Privat' => 'HOME',
    'Haupt' => 'PREF',
    _ => 'VOICE',
  };

  static Uri _contactUrl(DavContact c) {
    final h = c.href;
    if (h == null || h.isEmpty) throw StateError('Für diesen Kontakt fehlt der Serverpfad. Kontakte neu laden und noch einmal versuchen.');
    return _base.resolve(h);
  }

  /// Die vollständige vCard eines Kontakts (für den Bearbeiten-Dialog).
  static Future<String> fetchContactCard(DavContact c) async {
    final reason = notReadyReason();
    if (reason != null) throw StateError(reason);
    final href = c.href;
    final dirKey = href == null ? null : _cardsKey(_dirOf(href));
    try {
      if ((await OfflineQueue.instance.ops(prefix: 'contact.update')).any((o) => !o.rejected && o.data['href'] == href)) {
        throw StateError('Für diesen Kontakt wartet schon eine Änderung auf die Übertragung. Bearbeite ihn danach erneut.');
      }
    } on StateError {
      rethrow;
    } on Object {
      // Warteschlange nicht lesbar (z. B. gesperrt): weiter wie sonst.
    }
    try {
      if (NetErrors.recentlyOffline) throw TimeoutException('Netz kürzlich ausgefallen');
      final body = (await _get(_contactUrl(c)).timeout(const Duration(seconds: 12))).body;
      NetErrors.markOnline();
      return body;
    } on Object catch (e) {
      if (!NetErrors.isOffline(e)) rethrow;
      NetErrors.markOffline();
      String? cached;
      try {
        if (dirKey != null) cached = (await contactCache.cacheGet<Map<String, dynamic>>(dirKey))?[href] as String?;
      } on Object {
        cached = null;
      }
      if (cached == null) throw StateError('Ohne Netz lässt sich dieser Kontakt nicht bearbeiten, weil seine Daten hier noch nicht gespeichert sind. Einmal mit Netz die Kontakte laden.');
      return cached;
    }
  }

  static const _contactWaitsMsg = 'Dieser Kontakt wartet noch auf die Übertragung und kann erst danach geändert werden.';

  static List<List<String>> _fieldsJson(List<DavField> f) => [for (final x in f) [x.label, x.value, x.date ? '1' : '0']];

  /// Ändert einen Kontakt: Name, Firma, Nummern, E-Mail und Notiz werden ersetzt,
  /// Foto, Adresse und weitere Felder der vCard bleiben erhalten. Ohne Netz wird die Änderung vorgemerkt.
  static Future<void> updateContact(
    DavContact c, {
    required String firstName,
    required String lastName,
    String organization = '',
    List<DavPhone> phones = const [],
    String email = '',
    String note = '',
    Uint8List? photo,
    bool removePhoto = false,
    String? birthday,
    List<List<String>>? addresses,
    String? webUrl,
    List<DavField>? fields,
  }) async {
    final reason = notReadyReason();
    if (reason != null) throw StateError(reason);
    final href = c.href;
    if (ContactOverlay.isLocalHref(href)) throw StateError(_contactWaitsMsg);
    Future<void> now() => updateContactNow(c, firstName: firstName, lastName: lastName, organization: organization, phones: phones, email: email, note: note, photo: photo, removePhoto: removePhoto, birthday: birthday, addresses: addresses, webUrl: webUrl, fields: fields);
    final url = _contactUrl(c); // wirft, wenn der Serverpfad fehlt
    await _orQueue<void>(now, () async {
      final name = [firstName, lastName].where((x) => x.trim().isNotEmpty).join(' ').trim();
      await OfflineQueue.instance.enqueue('contact.update', {
        'href': href ?? url.path,
        'label': name.isNotEmpty ? name : c.name,
        'name': name.isNotEmpty ? name : (organization.trim().isNotEmpty ? organization.trim() : c.name),
        'first': firstName,
        'last': lastName,
        'org': organization,
        'phones': [for (final p in phones) [p.label, p.number]],
        'emails': [if (email.trim().isNotEmpty) email.trim()],
        'email': email,
        'note': note,
        if (photo != null) 'photo': base64Encode(photo),
        if (removePhoto) 'rp': 1,
        'bday': ?birthday,
        'adr': ?addresses,
        'url': ?webUrl,
        if (fields != null) 'fields': _fieldsJson(fields),
      });
    }, prefix: 'contact.');
  }

  /// Wird von der Warteschlange aufgerufen und von [updateContact] bei Netz.
  static Future<void> updateContactNow(
    DavContact c, {
    required String firstName,
    required String lastName,
    String organization = '',
    List<DavPhone> phones = const [],
    String email = '',
    String note = '',
    Uint8List? photo,
    bool removePhoto = false,
    String? birthday,
    List<List<String>>? addresses,
    String? webUrl,
    List<DavField>? fields,
  }) async {
    final reason = notReadyReason();
    if (reason != null) throw StateError(reason);
    final url = _contactUrl(c);
    // Lesen und Schreiben liegen Millisekunden auseinander. Lehnt der Server das If-Match trotzdem ab
    // (412), einmal frisch lesen und wiederholen; hilft das nicht, ist der ETag dort nicht vergleichbar
    // (Proxy, Kompression) und es wird ohne If-Match geschrieben.
    for (var attempt = 0; attempt < 3; attempt++) {
      final cur = await _get(url);
      final text = DavContacts.rewrite(cur.body, first: firstName, last: lastName, org: organization, phones: phones, email: email, note: note, photo: photo, removePhoto: removePhoto, birthday: birthday, addresses: addresses, url: webUrl, fields: fields);
      try {
        await _putOver(url, text, attempt < 2 ? cur.etag : null, contentType: 'text/vcard; charset=utf-8');
        return;
      } on StateError catch (e) {
        if (!e.message.startsWith('Der Eintrag wurde inzwischen') || attempt == 2) rethrow;
      }
    }
  }

  /// Schreibt die vCard eines Kontakts um: [transform] bekommt den aktuellen Text und liefert den neuen
  /// (oder denselben, dann wird nichts geschrieben). Gibt zurück, ob geschrieben wurde. Gleiche Wiederholungen
  /// wie bei [updateContact].
  static Future<bool> transformContactCard(DavContact c, String Function(String) transform) async {
    final reason = notReadyReason();
    if (reason != null) throw StateError(reason);
    final url = _contactUrl(c);
    for (var attempt = 0; attempt < 3; attempt++) {
      final cur = await _get(url);
      final text = transform(cur.body);
      if (text == cur.body) return false;
      try {
        await _putOver(url, text, attempt < 2 ? cur.etag : null, contentType: 'text/vcard; charset=utf-8');
        return true;
      } on StateError catch (e) {
        if (!e.message.startsWith('Der Eintrag wurde inzwischen') || attempt == 2) rethrow;
      }
    }
    return false;
  }

  /// Löscht einen Kontakt im Adressbuch (endgültig auf dem Server; Nextcloud hat dafür keinen Papierkorb für Kontakte).
  /// Ohne Netz wird das Löschen vorgemerkt. Ein nur lokal vorgemerkter Kontakt wird einfach wieder aus der Warteschlange genommen.
  static Future<void> deleteContact(DavContact c) async {
    final reason = notReadyReason();
    if (reason != null) throw StateError(reason);
    final q = OfflineQueue.instance;
    if (ContactOverlay.isLocalHref(c.href)) {
      await q.removeWhere((o) => o.kind.startsWith('contact.') && (o.data['uid'] == c.uid || o.data['href'] == c.href));
      return;
    }
    final url = _contactUrl(c);
    await _orQueue<void>(() => delete(url.toString()), () async {
      // Frühere vorgemerkte Änderungen an diesem Kontakt sind damit überflüssig.
      await q.removeWhere((o) => o.kind == 'contact.update' && o.data['href'] == c.href);
      await q.enqueue('contact.delete', {'href': c.href ?? url.path, 'uid': c.uid, 'label': c.name});
    }, prefix: 'contact.');
  }

  /// Verschiebt einen Kontakt in ein anderes Adressbuch: erst im Ziel anlegen, dann im Quell-Adressbuch
  /// löschen. Scheitert das Anlegen, bleibt der Kontakt unverändert.
  static Future<void> moveContact(DavContact c, DavCollection target) async {
    final reason = notReadyReason();
    if (reason != null) throw StateError(reason);
    final from = _contactUrl(c);
    final name = from.pathSegments.lastWhere((s) => s.isNotEmpty, orElse: () => '${c.uid}.vcf');
    final to = target.url.resolve(name);
    if (to == from) return;
    final card = (await _get(from)).body;
    await _put(to, 'text/vcard; charset=utf-8', card, 'den Kontakt');
    await delete(from.toString());
  }

  /// Legt einen Kontakt aus einer fertigen vCard an (siehe `DavContacts.buildCard`) und gibt die Adresse zurück.
  static Future<Uri> createFromCard(DavCollection book, String uid, String card) async {
    final reason = notReadyReason();
    if (reason != null) throw StateError(reason);
    final url = book.url.resolve('$uid.vcf');
    await _put(url, 'text/vcard; charset=utf-8', card, 'den Kontakt');
    return url;
  }

  /// Neue UID für einen Kontakt.
  static String newContactUid() => _newUid();

  /// Legt einen Kontakt (vCard 3.0) an und gibt dessen UID zurück.
  /// [phones] (mit Bezeichnung) hat Vorrang vor der einzelnen [phone].
  static Future<String> createContact({
    required DavCollection book,
    required String firstName,
    required String lastName,
    String phone = '',
    List<DavPhone> phones = const [],
    String email = '',
    String organization = '',
    String note = '',
    Uint8List? photo,
    String birthday = '',
    List<List<String>> addresses = const [],
    String webUrl = '',
    List<DavField> fields = const [],
  }) async {
    final uid = _newUid();
    final fullName = [firstName, lastName]
        .where((s) => s.trim().isNotEmpty)
        .join(' ')
        .trim();
    final display = fullName.isNotEmpty
        ? fullName
        : (organization.trim().isNotEmpty ? organization.trim() : phone.trim());
    final lines = <String>[
      'BEGIN:VCARD',
      'VERSION:3.0',
      'PRODID:-//Feder//Nextcloud//DE',
      'UID:$uid',
      'FN:${_vcardText(display)}',
      'N:${_vcardText(lastName.trim())};${_vcardText(firstName.trim())};;;',
      if (organization.trim().isNotEmpty)
        'ORG:${_vcardText(organization.trim())}',
      if (phones.isNotEmpty)
        for (final p in phones)
          if (p.number.trim().isNotEmpty) 'TEL;TYPE=${_telType(p.label)}:${_vcardText(p.number.trim())}'
      else if (phone.trim().isNotEmpty)
        'TEL;TYPE=CELL:${_vcardText(phone.trim())}',
      if (email.trim().isNotEmpty)
        'EMAIL;TYPE=INTERNET:${_vcardText(email.trim())}',
      if (note.trim().isNotEmpty) 'NOTE:${_vcardText(note.trim())}',
      ?DavContacts.bdayLine(birthday),
      ...DavContacts.adrLines(addresses),
      if (webUrl.trim().isNotEmpty) 'URL:${_vcardText(webUrl.trim())}',
      ...DavContacts.fieldLines(fields),
      if (photo != null) DavContacts.photoLine(photo),
      'REV:${_stamp(DateTime.now().toUtc())}',
      'END:VCARD',
    ];
    final card = '${lines.join('\r\n')}\r\n';
    final target = book.url.resolve('$uid.vcf');
    await _orQueue<void>(() => _put(target, 'text/vcard; charset=utf-8', card, 'den Kontakt'), () async {
      final phoneList = phones.isNotEmpty ? phones : [if (phone.trim().isNotEmpty) DavPhone('Mobil', phone.trim())];
      await OfflineQueue.instance.enqueue('contact.create', {
        'book': book.url.toString(),
        'uid': uid,
        'card': card,
        'label': display,
        'name': display,
        'phones': [for (final p in phoneList) if (p.number.trim().isNotEmpty) [p.label, p.number.trim()]],
        'emails': [if (email.trim().isNotEmpty) email.trim()],
        'bday': birthday,
        'adr': addresses,
        'urls': [if (webUrl.trim().isNotEmpty) webUrl.trim()],
      });
    }, prefix: 'contact.');
    return uid;
  }

  /// Wird von der Warteschlange aufgerufen: führt eine vorgemerkte Kontakt-Änderung wirklich aus.
  static Future<void> runContactOp(OfflineOp op) async {
    final d = op.data;
    switch (op.kind) {
      case 'contact.create':
        try {
          await _put(Uri.parse(d['book'] as String).resolve('${d['uid']}.vcf'), 'text/vcard; charset=utf-8', d['card'] as String, 'den Kontakt');
        } on StateError catch (e) {
          // 412: Der Kontakt liegt schon dort (die erste Übertragung kam an, nur die Antwort ging verloren).
          if (!e.message.contains('412')) rethrow;
        }
      case 'contact.update':
        await updateContactNow(
          DavContact(uid: '', name: '', href: d['href'] as String),
          firstName: (d['first'] as String?) ?? '',
          lastName: (d['last'] as String?) ?? '',
          organization: (d['org'] as String?) ?? '',
          phones: [
            for (final p in (d['phones'] as List?) ?? const [])
              if (p is List && p.length == 2) DavPhone('${p[0]}', '${p[1]}'),
          ],
          email: (d['email'] as String?) ?? '',
          note: (d['note'] as String?) ?? '',
          photo: d['photo'] is String ? base64Decode(d['photo'] as String) : null,
          removePhoto: d['rp'] == 1,
          birthday: d['bday'] as String?,
          addresses: d['adr'] is List
              ? [
                  for (final a in d['adr'] as List)
                    if (a is List) [for (final x in a) '$x'],
                ]
              : null,
          webUrl: d['url'] as String?,
          fields: d['fields'] is List
              ? [
                  for (final f in d['fields'] as List)
                    if (f is List && f.length == 3) DavField('${f[0]}', '${f[1]}', date: f[2] == '1'),
                ]
              : null,
        );
      case 'contact.delete':
        try {
          await delete(_base.resolve(d['href'] as String).toString());
        } on StateError catch (e) {
          if (!e.message.contains('404')) rethrow; // schon weg = gewünschter Zustand
        }
    }
  }
}
