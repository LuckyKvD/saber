import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:saber/data/calendar/cal_model.dart';
import 'package:saber/data/calendar/ics.dart';

/// Eine zusätzliche Kalenderebene, die nicht in Nextcloud liegt (Feiertage, Spielplan …).
class OverlayDef {
  const OverlayDef(this.id, this.name, this.color);

  final String id, name;
  final int color;
}

/// Netzzugriff für Ebenen (für Tests austauschbar). `null` = nicht erreichbar.
abstract class OverlayHttp {
  Future<String?> get(Uri url);
}

class LiveOverlayHttp implements OverlayHttp {
  @override
  Future<String?> get(Uri url) async {
    try {
      final r = await http.get(url, headers: {'Accept-Encoding': 'identity'}).timeout(const Duration(seconds: 20));
      if (r.statusCode != 200) return null;
      return utf8.decode(r.bodyBytes, allowMalformed: true);
    } on Object {
      return null;
    }
  }
}

abstract class Overlays {
  static const holidaysId = 'overlay:holidays';
  static const stPauliId = 'overlay:stpauli';
  static const gamescomId = 'overlay:gamescom';
  static const subPrefix = 'overlay:sub:';

  static const defs = [
    OverlayDef(holidaysId, 'Feiertage Rheinland-Pfalz', 0xFFC62828),
    OverlayDef(stPauliId, 'FC St. Pauli', 0xFF6D4C41),
    OverlayDef(gamescomId, 'Gamescom', 0xFF00897B),
  ];

  static bool isOverlay(String url) => url.startsWith('overlay:');

  // ----------------------------------------------------------------- Feiertage

  /// Ostersonntag nach der Gaußschen Formel.
  static DateTime easter(int y) {
    final a = y % 19;
    final b = y ~/ 100;
    final c = y % 100;
    final d = b ~/ 4;
    final e = b % 4;
    final f = (b + 8) ~/ 25;
    final g = (b - f + 1) ~/ 3;
    final h = (19 * a + b - d - g + 15) % 30;
    final i = c ~/ 4;
    final k = c % 4;
    final l = (32 + 2 * e + 2 * i - h - k) % 7;
    final m = (a + 11 * h + 22 * l) ~/ 451;
    final month = (h + l - 7 * m + 114) ~/ 31;
    final day = (h + l - 7 * m + 114) % 31 + 1;
    return DateTime(y, month, day);
  }

  /// Gesetzliche Feiertage in Rheinland-Pfalz.
  static List<({DateTime date, String name})> holidays(int y) {
    final e = easter(y);
    DateTime off(int n) => DateTime(e.year, e.month, e.day + n);
    return [
      (date: DateTime(y, 1, 1), name: 'Neujahr'),
      (date: off(-2), name: 'Karfreitag'),
      (date: off(1), name: 'Ostermontag'),
      (date: DateTime(y, 5, 1), name: 'Tag der Arbeit'),
      (date: off(39), name: 'Christi Himmelfahrt'),
      (date: off(50), name: 'Pfingstmontag'),
      (date: off(60), name: 'Fronleichnam'),
      (date: DateTime(y, 10, 3), name: 'Tag der Deutschen Einheit'),
      (date: DateTime(y, 11, 1), name: 'Allerheiligen'),
      (date: DateTime(y, 12, 25), name: '1. Weihnachtstag'),
      (date: DateTime(y, 12, 26), name: '2. Weihnachtstag'),
    ];
  }

  static CalObject _allDay(String overlay, String uid, String title, DateTime first, DateTime lastDay, {String? description}) {
    final edit = EventEdit(
      title: title,
      start: first,
      end: DateTime(lastDay.year, lastDay.month, lastDay.day + 1),
      allDay: true,
      description: description,
    );
    return CalObject(href: '$overlay/$uid.ics', calendarUrl: overlay, ics: Ics.build(uid, edit, now: DateTime.utc(2026)));
  }

  static List<CalObject> buildHolidays(DateTime now) => [
    for (var y = now.year - 1; y <= now.year + 2; y++)
      for (final h in holidays(y)) _allDay(holidaysId, 'feiertag-${h.date.year}${h.date.month}${h.date.day}', h.name, h.date, h.date),
  ];

  // ----------------------------------------------------------------- Gamescom

  /// Bekannte Termine (Messewoche, Montag bis Sonntag, Köln). Spätere Jahre kommen mit einer neuen Feder-Version
  /// oder über ein Abo mit Kalenderadresse.
  static const gamescomWeeks = [
    (2026, 8, 24, 8, 30),
    (2027, 8, 23, 8, 29),
  ];

  static List<CalObject> buildGamescom() => [
    for (final w in gamescomWeeks)
      _allDay(gamescomId, 'gamescom-${w.$1}', 'Gamescom ${w.$1} (Köln)', DateTime(w.$1, w.$2, w.$3), DateTime(w.$1, w.$4, w.$5)),
  ];

  // ----------------------------------------------------------------- FC St. Pauli

  /// Saison (Startjahr) für ein Datum: ab Juli beginnt die neue.
  static int season(DateTime now) => now.month >= 7 ? now.year : now.year - 1;

  static List<Uri> stPauliUrls(DateTime now) {
    final s = season(now);
    return [
      for (final lg in ['bl1', 'bl2', 'dfb']) Uri.parse('https://api.openligadb.de/getmatchdata/$lg/$s/FC%20St.%20Pauli'),
    ];
  }

  static String _shortTeam(String n) => n;

  /// OpenLigaDB-Antwort in Termine umsetzen. Nach dem Spiel steht das Ergebnis im Titel.
  static List<CalObject> parseOpenLiga(String json, {bool onlyOwnTeam = true}) {
    final data = jsonDecode(json);
    if (data is! List) return const [];
    final out = <CalObject>[];
    for (final m in data) {
      if (m is! Map) continue;
      final id = m['matchID'];
      final t1 = (m['team1'] as Map?)?['teamName'] as String?;
      final t2 = (m['team2'] as Map?)?['teamName'] as String?;
      final when = (m['matchDateTimeUTC'] ?? m['matchDateTime']) as String?;
      if (id == null || t1 == null || t2 == null || when == null) continue;
      var start = DateTime.tryParse(when);
      if (start == null) continue;
      // Ohne „Z“ nehmen wir die Ortszeit des Geräts (Deutschland).
      if (m['matchDateTimeUTC'] == null && !when.endsWith('Z')) start = DateTime(start.year, start.month, start.day, start.hour, start.minute);
      start = start.isUtc ? start.toLocal() : start;
      final finished = m['matchIsFinished'] == true;
      String? score;
      final results = m['matchResults'];
      if (finished && results is List && results.isNotEmpty) {
        Map? best;
        for (final r in results) {
          if (r is Map && (best == null || (r['resultTypeID'] == 2))) best = r;
        }
        if (best != null) score = '${best['pointsTeam1']}:${best['pointsTeam2']}';
      }
      final title = score == null ? '${_shortTeam(t1)} – ${_shortTeam(t2)}' : '${_shortTeam(t1)} $score ${_shortTeam(t2)}';
      final league = (m['leagueName'] as String?) ?? '';
      final group = ((m['group'] as Map?)?['groupName'] as String?) ?? '';
      final loc = m['location'] is Map ? (m['location'] as Map)['locationStadium'] as String? : null;
      final edit = EventEdit(
        title: title,
        start: start,
        end: start.add(const Duration(hours: 2)),
        allDay: false,
        location: loc,
        description: [league, group, if (score != null) 'Endergebnis $score'].where((s) => s.isNotEmpty).join(' · '),
      );
      out.add(
        CalObject(
          href: '$stPauliId/openligadb-$id.ics',
          calendarUrl: stPauliId,
          ics: Ics.build('openligadb-$id', edit, now: DateTime.utc(2026)),
        ),
      );
    }
    return out;
  }

  /// Soll der Spielplan neu geholt werden? Häufiger, wenn gerade ein Spiel läuft oder eben endete.
  static bool stPauliStale(List<CalObject> cached, int? fetchedMs, DateTime now) {
    if (fetchedMs == null || cached.isEmpty) return true;
    final age = now.millisecondsSinceEpoch - fetchedMs;
    var live = false;
    for (final o in cached) {
      for (final e in Ics.parseEvents(o)) {
        final since = now.difference(e.start);
        final finished = RegExp(r' \d+:\d+ ').hasMatch(e.title);
        if (!finished && since > const Duration(minutes: -10) && since < const Duration(hours: 5)) live = true;
      }
    }
    return age > (live ? const Duration(minutes: 10) : const Duration(hours: 12)).inMilliseconds;
  }

  static Future<List<CalObject>?> fetchStPauli(OverlayHttp http, DateTime now) async {
    final all = <CalObject>[];
    var anyOk = false;
    for (final u in stPauliUrls(now)) {
      final body = await http.get(u);
      if (body == null) continue;
      try {
        all.addAll(parseOpenLiga(body));
        anyOk = true;
      } on Object {
        // Antwort nicht lesbar: diese Liga überspringen
      }
    }
    return anyOk ? all : null;
  }

  // ----------------------------------------------------------------- Abos mit Adresse

  static Uri? subUri(String input) {
    var t = input.trim();
    if (t.toLowerCase().startsWith('webcal://')) t = 'https://${t.substring(9)}';
    final u = Uri.tryParse(t);
    if (u == null || !(u.scheme == 'https' || u.scheme == 'http') || u.host.isEmpty) return null;
    return u;
  }

  static Future<List<CalObject>?> fetchSub(OverlayHttp http, String id, Uri url) async {
    final body = await http.get(url);
    if (body == null || !body.contains('BEGIN:VCALENDAR')) return null;
    return [CalObject(href: '$id/feed.ics', calendarUrl: id, ics: body)];
  }
}

/// Eine vom Nutzer hinzugefügte Kalenderadresse (ICS).
class OverlaySub {
  const OverlaySub(this.id, this.name, this.url, [this.color = 0xFF5E35B1]);

  final String id, name, url;
  final int color;

  Map<String, Object?> toJson() => {'i': id, 'n': name, 'u': url, 'c': color};

  static OverlaySub fromJson(Map<String, dynamic> j) =>
      OverlaySub(j['i'] as String, j['n'] as String, j['u'] as String, (j['c'] as num?)?.toInt() ?? 0xFF5E35B1);
}
