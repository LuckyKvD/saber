import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/mail/mail_db.dart';
import 'package:saber/data/mail/mail_sort.dart';

MailHeader h(int uid, String from, String subject, int day) => MailHeader(
  acc: 'a',
  path: 'INBOX',
  uid: uid,
  date: DateTime(2026, 12, day),
  fromName: from,
  fromAddr: '$from@x.de',
  to: '',
  subject: subject,
  seen: true,
  flagged: false,
  answered: false,
  size: 0,
);

void main() {
  final list = [h(1, 'Zoe', 'Re: Beta', 3), h(2, 'anna', 'Alpha', 1), h(3, 'Mark', 'AW: alpha', 2)];

  test('Datum absteigend ist die Grundordnung und bleibt unverändert', () {
    expect(sortMailHeaders(list, MailSortKey.date, ascending: false).map((e) => e.uid), [1, 2, 3]);
  });

  test('Datum aufsteigend', () {
    expect(sortMailHeaders(list, MailSortKey.date, ascending: true).map((e) => e.uid), [2, 3, 1]);
  });

  test('Absender A bis Z, Groß-/Kleinschreibung egal', () {
    expect(sortMailHeaders(list, MailSortKey.sender, ascending: true).map((e) => e.uid), [2, 3, 1]);
    expect(sortMailHeaders(list, MailSortKey.sender, ascending: false).map((e) => e.uid), [1, 3, 2]);
  });

  test('Betreff ohne Re:/AW:, bei Gleichstand neueste zuerst', () {
    expect(mailSubjectSortKey('AW: Re: Hallo'), 'hallo');
    expect(sortMailHeaders(list, MailSortKey.subject, ascending: true).map((e) => e.uid), [3, 2, 1]);
  });
}
