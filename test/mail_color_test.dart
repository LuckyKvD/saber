import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/mail/mail_account.dart';
import 'package:saber/data/mail/mail_color.dart';

MailAccount _acc(String id, {int? color}) => MailAccount(id: id, name: id, email: '$id@example.invalid', imapHost: 'h', smtpHost: 'h', user: 'u', password: 'p', color: color);

void main() {
  test('Vorgabefarbe ist stabil und aus der Palette', () {
    expect(MailColors.autoFor('abc'), MailColors.autoFor('abc'));
    expect(MailColors.palette, contains(MailColors.autoFor('xyz')));
  });

  test('Gewählte Farbe gewinnt; unbekannte Kennung bekommt die Vorgabe', () {
    final a = _acc('a', color: 0xFF112233);
    expect(MailColors.of(a).toARGB32(), 0xFF112233);
    expect(MailColors.forId([a], 'a').toARGB32(), 0xFF112233);
    expect(MailColors.forId([a], 'zz').toARGB32(), MailColors.autoFor('zz'));
  });

  test('Neues Konto bekommt die erste freie Farbe', () {
    expect(MailColors.firstUnused(const []), MailColors.palette.first);
    final used = [_acc('a', color: MailColors.palette[0]), _acc('b', color: MailColors.palette[1])];
    expect(MailColors.firstUnused(used), MailColors.palette[2]);
  });

  test('Farbe wird gespeichert und gelesen; alte Konten ohne Farbe bleiben lesbar', () {
    final a = _acc('a', color: 0xFF00ACC1);
    expect(MailAccount.fromJson(a.toJson()).color, 0xFF00ACC1);
    final j = _acc('b').toJson();
    expect(j.containsKey('color'), isFalse);
    expect(MailAccount.fromJson(j).color, isNull);
    expect(a.copyWith(clearColor: true).color, isNull);
    expect(a.copyWith(months: 3).color, 0xFF00ACC1);
  });
}
