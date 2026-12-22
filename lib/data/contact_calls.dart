import 'package:saber/data/call_list.dart' show numberTail;
import 'package:saber/data/call_log.dart';
import 'package:saber/data/call_notes.dart';

/// Ein Telefonat mit einem Kontakt: aus der Anrufliste, aus einer Anrufnotiz oder beides.
class ContactCall {
  const ContactCall({required this.date, this.entry, this.note});

  final DateTime date;

  /// Eintrag der Anrufliste dieses Geräts; `null`, wenn nur die Notiz bekannt ist.
  final CallEntry? entry;

  final CallNoteLink? note;
}

/// Feder: Telefonate und Anrufnotizen zu den Nummern eines Kontakts (Version 1.57.0).
abstract class ContactCalls {
  /// Kürzere Nummern-Enden würden fremde Anrufe zuordnen.
  static const minDigits = 5;

  static List<String> tailsOf(Iterable<String> numbers) => {
    for (final n in numbers)
      if (numberTail(n).length >= minDigits) numberTail(n),
  }.toList();

  /// Woran man erkennt, dass zwei Verbindungen dieselbe Seite meinen. Ohne Lesezeichen zählt jede für sich.
  static String pageKey(CallNoteLink l) => l.bookmark.isEmpty ? '${l.tail}@${l.start}' : '${l.tail}|${l.bookmark}';

  /// Anrufliste und Notizen zusammenführen, neueste zuerst. Eine Notiz ohne passenden Eintrag
  /// (älter als die Anrufliste oder auf einem anderen Gerät telefoniert) bleibt als eigene Zeile.
  static List<ContactCall> merge(List<String> numbers, List<CallEntry> log, List<CallNoteLink> links) {
    final tails = tailsOf(numbers).toSet();
    final open = [
      for (final l in links)
        if (tails.contains(l.tail)) l,
    ];
    final hits = [
      for (final e in log)
        if (tails.contains(numberTail(e.number))) e,
    ];
    // Jede Notiz geht an das zeitlich nächste passende Gespräch (nicht einfach an das erste im Zeitfenster).
    final pairs = <(int, int, CallNoteLink)>[
      for (var i = 0; i < hits.length; i++)
        for (final l in open)
          if (CallNotes.sameCall(l, hits[i].number, hits[i].date)) ((l.start - hits[i].date.millisecondsSinceEpoch).abs(), i, l),
    ]..sort((a, b) => a.$1.compareTo(b.$1));
    final notes = <int, CallNoteLink>{};
    // Eine Seite ist eine Notiz: Zeigen mehrere Verbindungen auf dieselbe Seite (z. B. eine alte, deren
    // gelöschte Seite neu angelegt wurde), zählt nur eine.
    final used = <String>{};
    for (final (_, i, l) in pairs) {
      if (!notes.containsKey(i) && !used.contains(pageKey(l)) && open.remove(l)) {
        notes[i] = l;
        used.add(pageKey(l));
      }
    }
    final out = <ContactCall>[for (var i = 0; i < hits.length; i++) ContactCall(date: hits[i].date, entry: hits[i], note: notes[i])];
    for (final l in open) {
      if (!used.add(pageKey(l))) continue;
      out.add(ContactCall(date: DateTime.fromMillisecondsSinceEpoch(l.start), note: l));
    }
    out.sort((a, b) => b.date.compareTo(a.date));
    return out;
  }
}
