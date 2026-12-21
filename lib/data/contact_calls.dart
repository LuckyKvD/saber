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

  /// Anrufliste und Notizen zusammenführen, neueste zuerst. Eine Notiz ohne passenden Eintrag
  /// (älter als die Anrufliste oder auf einem anderen Gerät telefoniert) bleibt als eigene Zeile.
  static List<ContactCall> merge(List<String> numbers, List<CallEntry> log, List<CallNoteLink> links) {
    final tails = tailsOf(numbers).toSet();
    final open = [
      for (final l in links)
        if (tails.contains(l.tail)) l,
    ];
    final out = <ContactCall>[];
    for (final e in log) {
      if (!tails.contains(numberTail(e.number))) continue;
      final i = open.indexWhere((l) => CallNotes.sameCall(l, e.number, e.date));
      out.add(ContactCall(date: e.date, entry: e, note: i < 0 ? null : open.removeAt(i)));
    }
    for (final l in open) {
      out.add(ContactCall(date: DateTime.fromMillisecondsSinceEpoch(l.start), note: l));
    }
    out.sort((a, b) => b.date.compareTo(a.date));
    return out;
  }
}
