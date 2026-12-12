import 'package:saber/data/mail/mail_db.dart';

/// Wonach die Mail-Liste sortiert wird.
enum MailSortKey {
  date('Datum'),
  sender('Absender'),
  subject('Betreff');

  const MailSortKey(this.label);
  final String label;

  static MailSortKey parse(String v) => values.firstWhere((k) => k.name == v, orElse: () => date);
}

String _norm(String s) => s.toLowerCase().trim();

/// Betreff ohne „Re:“, „AW:“, „Fwd:“, „WG:“ vorne, damit Antworten bei ihrem Thema einsortiert werden.
String mailSubjectSortKey(String subject) {
  var s = _norm(subject);
  final re = RegExp(r'^(re|aw|fwd?|wg|antw)\s*:\s*');
  while (re.hasMatch(s)) {
    s = s.replaceFirst(re, '');
  }
  return s;
}

/// Sortiert [list] stabil. Datum absteigend ist die Grundordnung (neueste zuerst); [ascending] dreht sie um.
/// Bei gleichem Schlüssel entscheidet das Datum (neueste zuerst).
List<MailHeader> sortMailHeaders(List<MailHeader> list, MailSortKey key, {required bool ascending}) {
  if (key == MailSortKey.date && !ascending) return list;
  final out = [...list];
  int byDate(MailHeader a, MailHeader b) => b.date.compareTo(a.date);
  out.sort((a, b) {
    final c = switch (key) {
      MailSortKey.date => a.date.compareTo(b.date),
      MailSortKey.sender => _norm(a.fromLabel).compareTo(_norm(b.fromLabel)),
      MailSortKey.subject => mailSubjectSortKey(a.subject).compareTo(mailSubjectSortKey(b.subject)),
    };
    if (c != 0) return ascending ? c : -c;
    return key == MailSortKey.date ? 0 : byDate(a, b);
  });
  return out;
}
