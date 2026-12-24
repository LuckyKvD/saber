import 'package:saber/data/calendar/attendee.dart';
import 'dart:math';

import 'package:saber/data/calendar/cal_model.dart';
import 'package:saber/data/tasks/dav_color.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

/// Eine Zeile einer iCalendar-Datei (Name, Parameter, Wert).
class IcsProp {
  IcsProp(this.name, this.params, this.value);

  final String name;
  final Map<String, String> params;
  final String value;
}

class IcsComp {
  IcsComp(this.name);

  final String name;
  final List<IcsProp> props = [];
  final List<IcsComp> children = [];

  IcsProp? prop(String n) {
    for (final p in props) {
      if (p.name == n) return p;
    }
    return null;
  }

  Iterable<IcsProp> all(String n) => props.where((p) => p.name == n);
}

/// Liest und schreibt iCalendar-Text. Unbekannte Eigenschaften bleiben beim Ändern unangetastet.
abstract class Ics {
  static bool _tzReady = false;

  static void _ensureTz() {
    if (_tzReady) return;
    tzdata.initializeTimeZones();
    _tzReady = true;
  }

  static tz.Location? _location(String? name) {
    if (name == null || name.isEmpty) return null;
    try {
      _ensureTz();
      return tz.getLocation(name.replaceAll('"', ''));
    } catch (_) {
      return null;
    }
  }

  /// Entfaltet Fortsetzungszeilen.
  static List<String> unfold(String text) {
    final lines = text.replaceAll('\r\n', '\n').replaceAll('\r', '\n').split('\n');
    final out = <String>[];
    for (final l in lines) {
      if ((l.startsWith(' ') || l.startsWith('\t')) && out.isNotEmpty) {
        out[out.length - 1] += l.substring(1);
      } else if (l.isNotEmpty) {
        out.add(l);
      }
    }
    return out;
  }

  static String fold(String line) {
    if (line.length <= 70) return line;
    final b = StringBuffer();
    var i = 0;
    var first = true;
    while (i < line.length) {
      final len = first ? 70 : 69;
      var end = min(i + len, line.length);
      // keine Ersatzpaare (Emoji) trennen
      if (end < line.length && line.codeUnitAt(end - 1) >= 0xD800 && line.codeUnitAt(end - 1) <= 0xDBFF) end--;
      if (!first) b.write('\r\n ');
      b.write(line.substring(i, end));
      i = end;
      first = false;
    }
    return b.toString();
  }

  static IcsProp? _parseLine(String line) {
    var inQuote = false;
    var colon = -1;
    for (var i = 0; i < line.length; i++) {
      final c = line[i];
      if (c == '"') inQuote = !inQuote;
      if (c == ':' && !inQuote) {
        colon = i;
        break;
      }
    }
    if (colon < 1) return null;
    final head = line.substring(0, colon);
    final value = line.substring(colon + 1);
    final parts = <String>[];
    var cur = StringBuffer();
    inQuote = false;
    for (final c in head.split('')) {
      if (c == '"') inQuote = !inQuote;
      if (c == ';' && !inQuote) {
        parts.add(cur.toString());
        cur = StringBuffer();
      } else {
        cur.write(c);
      }
    }
    parts.add(cur.toString());
    final params = <String, String>{};
    for (final p in parts.skip(1)) {
      final eq = p.indexOf('=');
      if (eq > 0) params[p.substring(0, eq).toUpperCase()] = p.substring(eq + 1).replaceAll('"', '');
    }
    return IcsProp(parts.first.toUpperCase(), params, value);
  }

  /// Baut den Baum der Bestandteile. Gibt die oberste Ebene (meist VCALENDAR) zurück.
  static List<IcsComp> parse(String text) {
    final roots = <IcsComp>[];
    final stack = <IcsComp>[];
    for (final line in unfold(text)) {
      final upper = line.toUpperCase();
      if (upper.startsWith('BEGIN:')) {
        final c = IcsComp(upper.substring(6).trim());
        if (stack.isEmpty) {
          roots.add(c);
        } else {
          stack.last.children.add(c);
        }
        stack.add(c);
      } else if (upper.startsWith('END:')) {
        if (stack.isNotEmpty) stack.removeLast();
      } else if (stack.isNotEmpty) {
        final p = _parseLine(line);
        if (p != null) stack.last.props.add(p);
      }
    }
    return roots;
  }

  static String unescapeText(String s) {
    final b = StringBuffer();
    for (var i = 0; i < s.length; i++) {
      final c = s[i];
      if (c == r'\' && i + 1 < s.length) {
        final n = s[i + 1];
        if (n == 'n' || n == 'N') {
          b.write('\n');
        } else {
          b.write(n);
        }
        i++;
      } else {
        b.write(c);
      }
    }
    return b.toString();
  }

  static String escapeText(String s) => s
      .replaceAll(r'\', r'\\')
      .replaceAll(';', r'\;')
      .replaceAll(',', r'\,')
      .replaceAll('\r\n', r'\n')
      .replaceAll('\n', r'\n');

  /// Datum/Zeit eines Eintrags als lokale Gerätezeit. `allDay` wird zusätzlich geliefert.
  static ({DateTime time, bool allDay, bool utc, String? tzid})? parseTime(IcsProp? p) {
    if (p == null) return null;
    final v = p.value.trim();
    final m = RegExp(r'^(\d{4})(\d{2})(\d{2})(?:T(\d{2})(\d{2})(\d{2})?(Z)?)?$').firstMatch(v);
    if (m == null) return null;
    int g(int i) => int.parse(m.group(i) ?? '0');
    final isDate = m.group(4) == null || p.params['VALUE'] == 'DATE';
    if (isDate) return (time: DateTime(g(1), g(2), g(3)), allDay: true, utc: false, tzid: null);
    if (m.group(7) == 'Z') {
      return (time: DateTime.utc(g(1), g(2), g(3), g(4), g(5), g(6)).toLocal(), allDay: false, utc: true, tzid: null);
    }
    final tzid = p.params['TZID'];
    final loc = _location(tzid);
    if (loc != null) {
      final t = tz.TZDateTime(loc, g(1), g(2), g(3), g(4), g(5), g(6));
      return (time: DateTime.fromMillisecondsSinceEpoch(t.millisecondsSinceEpoch), allDay: false, utc: false, tzid: tzid);
    }
    return (time: DateTime(g(1), g(2), g(3), g(4), g(5), g(6)), allDay: false, utc: false, tzid: null);
  }

  static Duration? parseDuration(String? v) {
    if (v == null) return null;
    final m = RegExp(r'^([+-])?P(?:(\d+)W)?(?:(\d+)D)?(?:T(?:(\d+)H)?(?:(\d+)M)?(?:(\d+)S)?)?$').firstMatch(v.trim());
    if (m == null) return null;
    int g(int i) => int.parse(m.group(i) ?? '0');
    final d = Duration(days: g(2) * 7 + g(3), hours: g(4), minutes: g(5), seconds: g(6));
    return m.group(1) == '-' ? -d : d;
  }

  static List<DateTime> _times(Iterable<IcsProp> props) {
    final out = <DateTime>[];
    for (final p in props) {
      for (final part in p.value.split(',')) {
        final t = parseTime(IcsProp(p.name, p.params, part));
        if (t != null) out.add(t.time);
      }
    }
    return out;
  }

  /// Alle VEVENT einer Datei als Termine.
  static List<CalEvent> parseEvents(CalObject o) {
    final out = <CalEvent>[];
    for (final root in parse(o.ics)) {
      for (final ev in root.children.where((c) => c.name == 'VEVENT')) {
        final e = _event(ev, o);
        if (e != null) out.add(e);
      }
    }
    return out;
  }

  static CalEvent? _event(IcsComp ev, CalObject o) {
    final st = parseTime(ev.prop('DTSTART'));
    if (st == null) return null;
    DateTime end;
    final et = parseTime(ev.prop('DTEND'));
    if (et != null) {
      end = et.time;
    } else {
      final dur = parseDuration(ev.prop('DURATION')?.value);
      if (dur != null) {
        end = st.allDay ? DateTime(st.time.year, st.time.month, st.time.day + dur.inDays) : st.time.add(dur);
      } else {
        end = st.allDay ? DateTime(st.time.year, st.time.month, st.time.day + 1) : st.time;
      }
    }
    if (end.isBefore(st.time)) end = st.time;
    final rid = parseTime(ev.prop('RECURRENCE-ID'))?.time;
    String? text(String n) {
      final p = ev.prop(n);
      if (p == null) return null;
      final v = unescapeText(p.value);
      return v.isEmpty ? null : v;
    }

    return CalEvent(
      uid: ev.prop('UID')?.value.trim() ?? o.href,
      href: o.href,
      calendarUrl: o.calendarUrl,
      etag: o.etag,
      title: text('SUMMARY') ?? '',
      start: st.time,
      end: end,
      allDay: st.allDay,
      location: text('LOCATION'),
      description: text('DESCRIPTION'),
      status: ev.prop('STATUS')?.value.trim().toUpperCase(),
      rrule: ev.prop('RRULE')?.value.trim(),
      rid: rid,
      exdates: _times(ev.all('EXDATE')),
      rdates: _times(ev.all('RDATE')),
      tzid: st.tzid,
      utc: st.utc,
      attendees: ev.all('ATTENDEE').length,
      people: _people(ev),
      organizer: _mail(ev.prop('ORGANIZER')?.value),
      hasOrganizer: ev.prop('ORGANIZER') != null,
      sequence: int.tryParse(ev.prop('SEQUENCE')?.value ?? '') ?? 0,
      transparent: ev.prop('TRANSP')?.value.trim().toUpperCase() == 'TRANSPARENT',
      categories: [
        for (final p in ev.all('CATEGORIES')) ...p.value.split(',').map(unescapeText).where((s) => s.isNotEmpty),
      ],
      alarms: _alarms(ev, end.difference(st.time)),
      color: _color(ev.prop('COLOR')?.value),
      links: [
        for (final p in ev.all('ATTACH'))
          if (p.value.trim().startsWith('feder://')) p.value.trim(),
      ],
    );
  }

  static String? _mail(String? v) {
    if (v == null) return null;
    final t = v.trim();
    final a = t.toLowerCase().startsWith('mailto:') ? t.substring(7).trim() : t;
    return a.isEmpty ? null : a;
  }

  static List<Attendee> _people(IcsComp ev) => [
    for (final p in ev.all('ATTENDEE'))
      if (_mail(p.value) case final a?)
        Attendee(
          email: a,
          name: (p.params['CN'] ?? '').replaceAll('"', '').trim(),
          optional: (p.params['ROLE'] ?? '').toUpperCase().contains('OPT'),
          partstat: (p.params['PARTSTAT'] ?? 'NEEDS-ACTION').toUpperCase(),
        ),
  ];

  static int? _color(String? v) => DavColor.parse(v);

  static bool _isFederAttach(String line) => line.substring(line.indexOf(':') + 1).trim().startsWith('feder://');

  /// Beim Ändern ersetzte Zeilen (eigene Farbe, Feder-Verweise).
  static bool _replaced(String name, String line, EventEdit e) =>
      (e.editColor && name == 'COLOR') ||
      (e.links != null && name == 'ATTACH' && _isFederAttach(line)) ||
      (e.people != null && name == 'ATTENDEE') ||
      (e.people != null && name == 'ORGANIZER' && (e.organizer != null || e.people!.isEmpty));

  /// Relative Erinnerungen eines Termins als Minuten vor dem Beginn. Absolute Zeitpunkte
  /// (`VALUE=DATE-TIME`) und unlesbare Auslöser werden übergangen, aber nicht verändert.
  /// Hängt Verweise an den Termin (bei Serien an die Serie), ohne sonst etwas zu ändern.
  static String addAttach(String ics, List<String> links) {
    final lines = unfold(ics);
    var start = -1;
    var series = true;
    for (var i = 0; i < lines.length; i++) {
      final u = lines[i].toUpperCase();
      if (u == 'BEGIN:VEVENT') {
        start = i;
        series = true;
      } else if (start >= 0 && u.startsWith('RECURRENCE-ID')) {
        series = false;
      } else if (start >= 0 && u == 'END:VEVENT' && series) {
        lines.insertAll(i, [for (final l in links) 'ATTACH:$l']);
        break;
      }
    }
    return '${lines.where((l) => l.isNotEmpty).map(fold).join('\r\n')}\r\n';
  }

  static List<int> _alarms(IcsComp ev, Duration length) {
    final out = <int>{};
    for (final a in ev.children.where((c) => c.name == 'VALARM')) {
      final t = a.prop('TRIGGER');
      if (t == null) continue;
      if ((t.params['VALUE'] ?? '').toUpperCase() == 'DATE-TIME') continue;
      final d = parseDuration(t.value);
      if (d == null) continue;
      var before = -d.inSeconds; // Sekunden vor dem Bezugspunkt
      if ((t.params['RELATED'] ?? '').toUpperCase() == 'END') before -= length.inSeconds;
      out.add((before / 60).round());
    }
    return out.toList()..sort((a, b) => b.compareTo(a));
  }

  static String _triggerValue(int minutes) {
    final neg = minutes > 0;
    final m = minutes.abs();
    final String d;
    if (m == 0) {
      return 'PT0S';
    } else if (m % 1440 == 0) {
      d = 'P${m ~/ 1440}D';
    } else if (m % 60 == 0) {
      d = 'PT${m ~/ 60}H';
    } else {
      d = 'PT${m}M';
    }
    return neg ? '-$d' : d;
  }

  static List<String> _alarmLines(List<int> minutes) => [
    for (final m in {...minutes}) ...[
      'BEGIN:VALARM',
      'ACTION:DISPLAY',
      'DESCRIPTION:Erinnerung',
      'TRIGGER:${_triggerValue(m)}',
      'END:VALARM',
    ],
  ];

  // ------------------------------------------------------------ Schreiben

  static String _two(int n) => n.toString().padLeft(2, '0');

  static String formatDate(DateTime d) => '${d.year.toString().padLeft(4, '0')}${_two(d.month)}${_two(d.day)}';

  static String formatUtc(DateTime d) {
    final u = d.toUtc();
    return '${formatDate(u)}T${_two(u.hour)}${_two(u.minute)}${_two(u.second)}Z';
  }

  /// `DTSTART`-/`DTEND`-Zeile; ohne bekannte Zeitzone in UTC, mit Zeitzone wie zuvor.
  static String timeLine(String name, DateTime t, {required bool allDay, String? tzid}) {
    if (allDay) return '$name;VALUE=DATE:${formatDate(t)}';
    final loc = _location(tzid);
    if (loc != null) {
      final z = tz.TZDateTime.from(t, loc);
      return '$name;TZID=$tzid:${formatDate(z)}T${_two(z.hour)}${_two(z.minute)}${_two(z.second)}';
    }
    return '$name:${formatUtc(t)}';
  }

  static String newUid() {
    final r = Random.secure();
    String h(int n) => List.generate(n, (_) => r.nextInt(16).toRadixString(16)).join();
    return '${h(8)}-${h(4)}-${h(4)}-${h(4)}-${h(12)}';
  }

  static List<String> _editLines(EventEdit e, {String? tzid, required DateTime now}) {
    // Ganztägig: Ende ist exklusiv, mindestens ein Tag.
    var end = e.end;
    if (e.allDay) {
      final s = DateTime(e.start.year, e.start.month, e.start.day);
      var en = DateTime(end.year, end.month, end.day);
      if (!en.isAfter(s)) en = DateTime(s.year, s.month, s.day + 1);
      end = en;
    } else if (end.isBefore(e.start)) {
      end = e.start;
    }
    final start = e.allDay ? DateTime(e.start.year, e.start.month, e.start.day) : e.start;
    return [
      'DTSTAMP:${formatUtc(now)}',
      'LAST-MODIFIED:${formatUtc(now)}',
      timeLine('DTSTART', start, allDay: e.allDay, tzid: tzid),
      timeLine('DTEND', end, allDay: e.allDay, tzid: tzid),
      'SUMMARY:${escapeText(e.title)}',
      if (e.location != null && e.location!.isNotEmpty) 'LOCATION:${escapeText(e.location!)}',
      if (e.description != null && e.description!.isNotEmpty) 'DESCRIPTION:${escapeText(e.description!)}',
      if (e.status != null && e.status!.isNotEmpty) 'STATUS:${e.status}',
      if (e.editColor && e.color != null) 'COLOR:${DavColor.hex(e.color!)}',
      if (e.links != null) for (final u in e.links!) 'ATTACH:$u',
      if (e.people != null && e.people!.isNotEmpty) ...[
        if (e.organizer != null) 'ORGANIZER:mailto:${e.organizer!.replaceAll(RegExp(r'[\x00-\x20;,<>"]'), '')}',
        for (final a in e.people!) a.toLine(),
      ],
    ];
  }

  static String _join(List<String> lines) => '${lines.map(fold).join('\r\n')}\r\n';

  /// Ganz neue Datei für einen Termin.
  static String build(String uid, EventEdit e, {DateTime? now}) => _join([
    'BEGIN:VCALENDAR',
    'VERSION:2.0',
    'PRODID:-//Feder//Kalender//DE',
    'CALSCALE:GREGORIAN',
    'BEGIN:VEVENT',
    'UID:$uid',
    ..._editLines(e, now: now ?? DateTime.now()),
    if (e.rrule != null && e.rrule!.isNotEmpty) 'RRULE:${e.rrule}',
    'SEQUENCE:0',
    if (e.alarms != null) ..._alarmLines(e.alarms!),
    'END:VEVENT',
    'END:VCALENDAR',
  ]);

  static const _managed = {'DTSTAMP', 'LAST-MODIFIED', 'DTSTART', 'DTEND', 'DURATION', 'SUMMARY', 'LOCATION', 'DESCRIPTION', 'STATUS'};

  static String _name(String line) {
    final i = line.indexOf(RegExp('[;:]'));
    return (i < 0 ? line : line.substring(0, i)).toUpperCase();
  }

  /// Ändert den Haupttermin (oder die Instanz mit [rid]) und lässt alles andere unverändert
  /// (Teilnehmer, Erinnerungen, Anhänge, Serienregel, unbekannte Eigenschaften …).
  static String applyEdit(String ics, EventEdit e, {String? tzid, DateTime? rid, DateTime? now}) {
    final lines = unfold(ics);
    final out = <String>[];
    var i = 0;
    var done = false;
    while (i < lines.length) {
      final l = lines[i];
      if (!done && l.toUpperCase() == 'BEGIN:VEVENT') {
        var j = i + 1;
        while (j < lines.length && lines[j].toUpperCase() != 'END:VEVENT') {
          j++;
        }
        final block = lines.sublist(i + 1, j);
        final ridLine = block.where((x) => _name(x) == 'RECURRENCE-ID').toList();
        final matches = rid == null
            ? ridLine.isEmpty
            : ridLine.isNotEmpty && parseTime(_parseLine(ridLine.first))?.time == rid;
        if (matches) {
          done = true;
          var seq = 0;
          final keep = <String>[];
          var depth = 0;
          var dropAlarm = false;
          for (final b in block) {
            final n = _name(b);
            if (n == 'BEGIN') {
              depth++;
              if (e.alarms != null && depth == 1 && b.toUpperCase() == 'BEGIN:VALARM') dropAlarm = true;
              if (!dropAlarm) keep.add(b);
            } else if (n == 'END') {
              if (!dropAlarm) keep.add(b);
              if (dropAlarm && depth == 1) dropAlarm = false;
              depth--;
            } else if (depth > 0) {
              if (!dropAlarm) keep.add(b); // Inhalt von Erinnerungen u. Ä. unangetastet
            } else if (n == 'SEQUENCE') {
              seq = int.tryParse(b.substring(b.indexOf(':') + 1).trim()) ?? 0;
            } else if (n == 'RRULE' && e.editRrule && rid == null) {
              continue; // wird unten neu geschrieben
            } else if (!_managed.contains(n) && !_replaced(n, b, e)) {
              keep.add(b);
            }
          }
          out.add(l);
          out.addAll(keep);
          out.addAll(_editLines(e, tzid: tzid, now: now ?? DateTime.now()));
          if (e.editRrule && rid == null && e.rrule != null && e.rrule!.isNotEmpty) out.add('RRULE:${e.rrule}');
          out.add('SEQUENCE:${seq + 1}');
          if (e.alarms != null) out.addAll(_alarmLines(e.alarms!));
          out.add(lines[j]);
          i = j + 1;
          continue;
        }
      }
      out.add(l);
      i++;
    }
    return _join(out);
  }

  /// Setzt deine Antwort (PARTSTAT) bei allen Teilen des Termins, in denen [email] eingeladen ist.
  /// Die Fassung (SEQUENCE) bleibt gleich: eine Antwort ändert den Termin nicht, der Server meldet
  /// sie dem Einladenden.
  static String setPartstat(String ics, String email, String partstat) {
    final want = email.trim().toLowerCase();
    final lines = unfold(ics);
    final out = <String>[];
    for (final l in lines) {
      if (_name(l) == 'ATTENDEE') {
        final at = l.toLowerCase().lastIndexOf(':mailto:');
        if (at > 0 && l.substring(at + 8).trim().toLowerCase() == want) {
          var head = l.substring(0, at);
          head = RegExp(r';PARTSTAT=[^;:]*', caseSensitive: false).hasMatch(head)
              ? head.replaceFirst(RegExp(r';PARTSTAT=[^;:]*', caseSensitive: false), ';PARTSTAT=$partstat')
              : '$head;PARTSTAT=$partstat';
          out.add('$head${l.substring(at)}');
          continue;
        }
      }
      out.add(l);
    }
    return _join(out);
  }

  // ---------------------------------------------------- Einzelne Wiederholungen

  static List<(int, int)> _eventBlocks(List<String> lines) {
    final out = <(int, int)>[];
    var i = 0;
    while (i < lines.length) {
      if (lines[i].toUpperCase() == 'BEGIN:VEVENT') {
        var j = i + 1;
        while (j < lines.length && lines[j].toUpperCase() != 'END:VEVENT') {
          j++;
        }
        out.add((i, j));
        i = j + 1;
      } else {
        i++;
      }
    }
    return out;
  }

  static DateTime? _ridOf(List<String> lines, (int, int) b) {
    for (var k = b.$1 + 1; k < b.$2; k++) {
      if (_name(lines[k]) == 'RECURRENCE-ID') return parseTime(_parseLine(lines[k]))?.time;
    }
    return null;
  }

  static bool _hasRid(List<String> lines, (int, int) b) {
    for (var k = b.$1 + 1; k < b.$2; k++) {
      if (_name(lines[k]) == 'RECURRENCE-ID') return true;
    }
    return false;
  }

  /// Nimmt eine einzelne Wiederholung aus der Serie (EXDATE). Eine abweichende Instanz dazu wird entfernt.
  static String deleteOccurrence(String ics, DateTime occStart, {required bool allDay, String? tzid, DateTime? now}) {
    final lines = unfold(ics);
    final blocks = _eventBlocks(lines);
    final drop = <int>{};
    int? masterEnd;
    for (final b in blocks) {
      if (_hasRid(lines, b)) {
        final r = _ridOf(lines, b);
        if (r != null && (allDay ? DateTime(r.year, r.month, r.day) == DateTime(occStart.year, occStart.month, occStart.day) : r.millisecondsSinceEpoch == occStart.millisecondsSinceEpoch)) {
          for (var k = b.$1; k <= b.$2; k++) {
            drop.add(k);
          }
        }
      } else {
        masterEnd ??= b.$2;
      }
    }
    if (masterEnd == null) return ics;
    final out = <String>[];
    for (var k = 0; k < lines.length; k++) {
      if (drop.contains(k)) continue;
      if (k == masterEnd) out.add(timeLine('EXDATE', occStart, allDay: allDay, tzid: tzid));
      out.add(lines[k]);
    }
    return _join(out);
  }

  /// Ändert nur eine Wiederholung: legt eine abweichende Instanz (RECURRENCE-ID) an oder ändert die vorhandene.
  static String overrideOccurrence(String ics, DateTime occStart, EventEdit e, {String? tzid, DateTime? now}) {
    final lines = unfold(ics);
    final blocks = _eventBlocks(lines);
    bool same(DateTime? r) =>
        r != null && (e.allDay ? DateTime(r.year, r.month, r.day) == DateTime(occStart.year, occStart.month, occStart.day) : r.millisecondsSinceEpoch == occStart.millisecondsSinceEpoch);
    for (final b in blocks) {
      if (_hasRid(lines, b) && same(_ridOf(lines, b))) {
        return applyEdit(ics, e, tzid: tzid, rid: _ridOf(lines, b), now: now);
      }
    }
    (int, int)? master;
    for (final b in blocks) {
      if (!_hasRid(lines, b)) {
        master = b;
        break;
      }
    }
    if (master == null) return ics;
    final keep = <String>[];
    var depth = 0;
    var dropAlarm = false;
    for (final l in lines.sublist(master.$1 + 1, master.$2)) {
      final n = _name(l);
      if (n == 'BEGIN') {
        depth++;
        if (e.alarms != null && depth == 1 && l.toUpperCase() == 'BEGIN:VALARM') dropAlarm = true;
        if (!dropAlarm) keep.add(l);
      } else if (n == 'END') {
        if (!dropAlarm) keep.add(l);
        if (dropAlarm && depth == 1) dropAlarm = false;
        depth--;
      } else if (depth > 0) {
        if (!dropAlarm) keep.add(l);
      } else if (_managed.contains(n) || const {'RRULE', 'RDATE', 'EXDATE', 'SEQUENCE', 'RECURRENCE-ID'}.contains(n)) {
        continue;
      } else if (_replaced(n, l, e)) {
        continue;
      } else {
        keep.add(l);
      }
    }
    final block = [
      'BEGIN:VEVENT',
      ...keep,
      timeLine('RECURRENCE-ID', occStart, allDay: e.allDay, tzid: tzid),
      ..._editLines(e, tzid: tzid, now: now ?? DateTime.now()),
      'SEQUENCE:1',
      if (e.alarms != null) ..._alarmLines(e.alarms!),
      'END:VEVENT',
    ];
    final out = <String>[];
    var inserted = false;
    for (final l in lines) {
      if (!inserted && l.toUpperCase() == 'END:VCALENDAR') {
        out.addAll(block);
        inserted = true;
      }
      out.add(l);
    }
    if (!inserted) out.addAll(block);
    return _join(out);
  }
}
