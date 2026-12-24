import 'dart:convert';
import 'dart:typed_data';

import 'package:saber/data/calendar/cal_model.dart';
import 'package:saber/data/calendar/ics.dart';

/// Termine (.ics) und Kontakte (.vcf) aus fremden Dateien für die Übernahme aufbereiten.
abstract class PimImport {
  static String decode(Uint8List bytes) {
    var text = '';
    try {
      text = utf8.decode(bytes);
    } on FormatException {
      text = latin1.decode(bytes);
    }
    return text.startsWith('\uFEFF') ? text.substring(1) : text;
  }

  /// Je Termin (UID) ein eigener Kalendereintrag samt Zeitzonen, Ausnahmen und
  /// Erinnerungen. Einladungsangaben fallen weg, damit der Server nichts verschickt.
  static ({List<IcsImportEvent> events, int skipped}) events(String text, {String Function()? newUid}) {
    final zones = <String>[];
    final groups = <String, List<List<String>>>{};
    var skipped = 0;
    List<String>? block;
    var kind = '';
    var depth = 0;
    for (final line in Ics.unfold(text)) {
      final upper = line.toUpperCase().trim();
      if (block == null) {
        if (upper == 'BEGIN:VEVENT' || upper == 'BEGIN:VTIMEZONE') {
          kind = upper.substring(6);
          block = [line];
          depth = 1;
        } else if (upper == 'BEGIN:VTODO' || upper == 'BEGIN:VJOURNAL') {
          skipped++;
        }
        continue;
      }
      block.add(line);
      if (upper.startsWith('BEGIN:')) depth++;
      if (!upper.startsWith('END:') || --depth > 0) continue;
      if (kind == 'VTIMEZONE') {
        zones.addAll(block);
      } else {
        var uid = block.where((l) => l.toUpperCase().startsWith('UID:')).map((l) => l.substring(4).trim()).firstOrNull;
        if (uid == null || uid.isEmpty) {
          uid = (newUid ?? Ics.newUid)();
          block.insert(1, 'UID:$uid');
        }
        (groups[uid] ??= []).add(_withoutPeople(block));
      }
      block = null;
    }

    final out = <IcsImportEvent>[];
    for (final g in groups.entries) {
      final ics = [
        'BEGIN:VCALENDAR',
        'VERSION:2.0',
        'PRODID:-//Feder//DE',
        ...zones,
        for (final e in g.value) ...e,
        'END:VCALENDAR',
        '',
      ].map(Ics.fold).join('\r\n');
      final parsed = Ics.parseEvents(CalObject(href: 'import', calendarUrl: '', ics: ics));
      if (parsed.isEmpty) {
        skipped++;
        continue;
      }
      out.add((uid: g.key, ics: ics, event: parsed.firstWhere((e) => e.rid == null, orElse: () => parsed.first)));
    }
    out.sort((a, b) => a.event.start.compareTo(b.event.start));
    return (events: out, skipped: skipped);
  }

  static List<String> _withoutPeople(List<String> lines) {
    bool person(String l) {
      final u = l.toUpperCase();
      return u.startsWith('ATTENDEE') || u.startsWith('ORGANIZER');
    }

    final out = <String>[];
    List<String>? alarm;
    for (final l in lines) {
      final upper = l.toUpperCase().trim();
      if (upper == 'BEGIN:VALARM') alarm = [];
      if (alarm == null) {
        if (!person(l)) out.add(l);
        continue;
      }
      alarm.add(l);
      if (upper == 'END:VALARM') {
        // Erinnerungen per E-Mail brauchen Empfänger: ganz weglassen.
        if (!alarm.any((a) => a.toUpperCase().startsWith('ACTION:EMAIL'))) out.addAll(alarm.where((a) => !person(a)));
        alarm = null;
      }
    }
    return out;
  }

  /// Jede Karte als vCard 3.0 oder neuer, mit neuer UID.
  static List<String> cards(String text, {required String Function() newUid}) {
    final out = <String>[];
    List<String>? card;
    var old = false;
    for (final line in _vcardLines(text)) {
      final upper = line.toUpperCase().trim();
      if (upper == 'BEGIN:VCARD') {
        card = [];
        old = false;
        continue;
      }
      if (card == null) continue;
      if (upper == 'END:VCARD') {
        out.add(['BEGIN:VCARD', 'VERSION:3.0', 'UID:${newUid()}', ...card, 'END:VCARD', ''].join('\r\n'));
        card = null;
      } else if (upper.startsWith('VERSION:')) {
        old = upper == 'VERSION:2.1';
      } else if (!upper.startsWith('UID:') && upper.isNotEmpty) {
        card.add(old ? _upgrade(line) : line);
      }
    }
    return out;
  }

  /// Zeilen zusammenfügen, auch die Umbrüche von „quoted-printable“.
  static List<String> _vcardLines(String text) {
    final out = <String>[];
    var soft = false;
    for (final raw in text.split(RegExp(r'\r?\n'))) {
      if (soft) {
        out.last = out.last.substring(0, out.last.length - 1) + raw;
      } else if (out.isNotEmpty && (raw.startsWith(' ') || raw.startsWith('\t'))) {
        out.last += raw.substring(1);
      } else {
        out.add(raw);
      }
      soft = out.last.endsWith('=') && out.last.toUpperCase().split(':').first.contains('QUOTED-PRINTABLE');
    }
    return out;
  }

  static String _upgrade(String line) {
    final colon = line.indexOf(':');
    if (colon < 0) return line;
    final parts = line.substring(0, colon).split(';');
    var value = line.substring(colon + 1);
    var quoted = false, binary = false, latin = false;
    final head = <String>[parts.first];
    for (final p in parts.skip(1)) {
      final u = p.toUpperCase();
      if (u.endsWith('QUOTED-PRINTABLE')) {
        quoted = true;
      } else if (u.endsWith('BASE64')) {
        binary = true;
      } else if (u.startsWith('CHARSET=')) {
        latin = u.contains('8859') || u.contains('1252');
      } else if (p.isNotEmpty) {
        head.add(p.contains('=') ? p : 'TYPE=$p');
      }
    }
    if (binary) head.add('ENCODING=b');
    if (quoted) {
      final bytes = <int>[];
      for (var i = 0; i < value.length; i++) {
        final hex = value[i] == '=' && i + 2 < value.length ? int.tryParse(value.substring(i + 1, i + 3), radix: 16) : null;
        if (hex != null) {
          bytes.add(hex);
          i += 2;
        } else {
          bytes.addAll(utf8.encode(value[i]));
        }
      }
      value = (latin ? latin1.decode(bytes) : utf8.decode(bytes, allowMalformed: true)).replaceAll('\r\n', r'\n').replaceAll('\n', r'\n');
    }
    return '${head.join(';')}:$value';
  }
}

typedef IcsImportEvent = ({String uid, String ics, CalEvent event});
