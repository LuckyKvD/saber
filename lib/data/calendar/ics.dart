import 'dart:math';

import 'package:saber/data/calendar/cal_model.dart';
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
      hasOrganizer: ev.prop('ORGANIZER') != null,
      sequence: int.tryParse(ev.prop('SEQUENCE')?.value ?? '') ?? 0,
      transparent: ev.prop('TRANSP')?.value.trim().toUpperCase() == 'TRANSPARENT',
      categories: [
        for (final p in ev.all('CATEGORIES')) ...p.value.split(',').map(unescapeText).where((s) => s.isNotEmpty),
      ],
    );
  }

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
    'SEQUENCE:0',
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
          for (final b in block) {
            final n = _name(b);
            if (n == 'BEGIN') {
              depth++;
              keep.add(b);
            } else if (n == 'END') {
              depth--;
              keep.add(b);
            } else if (depth > 0) {
              keep.add(b); // Inhalt von Erinnerungen u. Ä. unangetastet
            } else if (n == 'SEQUENCE') {
              seq = int.tryParse(b.substring(b.indexOf(':') + 1).trim()) ?? 0;
            } else if (!_managed.contains(n)) {
              keep.add(b);
            }
          }
          out.add(l);
          out.addAll(keep);
          out.addAll(_editLines(e, tzid: tzid, now: now ?? DateTime.now()));
          out.add('SEQUENCE:${seq + 1}');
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
}
