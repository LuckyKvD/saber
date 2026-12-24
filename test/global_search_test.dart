import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/mail/mail_db.dart';
import 'package:saber/data/search/global_search.dart';
import 'package:saber/data/tasks/dav_contacts.dart';
import 'package:saber/data/tasks/nextcloud_dav.dart';

MailHeader _mail(String subject, {String from = 'Anna Muster', String addr = 'anna@example.org', int uid = 1}) => MailHeader(
  acc: 'a',
  path: 'INBOX',
  uid: uid,
  date: DateTime(2026, 3, 4),
  fromName: from,
  fromAddr: addr,
  to: 'me@example.org',
  subject: subject,
  seen: true,
  flagged: false,
  answered: false,
  size: 10,
);

void main() {
  test('UND, ODER, NICHT, Minus und Anführungszeichen', () {
    bool hit(String q, String text) => GlobalMatcher(q).match([text], const []) != null;
    expect(hit('haus UND dach', 'Dach am Haus'), isTrue);
    expect(hit('garten ODER dach', 'Dach am Haus'), isTrue);
    expect(hit('garten|dach', 'Dach am Haus'), isTrue);
    expect(hit('haus NICHT dach', 'Dach am Haus'), isFalse);
    expect(hit('haus -dach', 'Haus am See'), isTrue);
    expect(hit('"am haus"', 'Dach am Haus'), isTrue);
    expect(hit('"haus am"', 'Dach am Haus'), isFalse);
    expect(hit('oder', 'Die Oder'), isTrue);
    expect(hit('-haus', 'Dach'), isFalse);
  });

  test('Matcher: alle Wörter, Umlaute, Groß-/Kleinschreibung', () {
    final m = GlobalMatcher('grüße ANNA');
    expect(m.match(['Gruesse von Anna'], const []), isNotNull);
    expect(m.match(['Gruesse'], const []), isNull);
    expect(m.match(['Gruesse'], const ['anna']), isNotNull);
    expect(GlobalMatcher('   ').isEmpty, isTrue);
  });

  test('Matcher: Titel zählt mehr als Nebenfeld, Tippfehler nur in zweiter Runde', () {
    final m = GlobalMatcher('versicherung');
    final a = m.match(['Versicherung'], const [])!;
    final b = m.match(['x'], const ['Versicherung'])!;
    expect(a.score, greaterThan(b.score));
    expect(m.match(['Versicherrung'], const []), isNull);
    final f = m.match(['Versicherrung'], const [], fuzzy: true);
    expect(f, isNotNull);
    expect(f!.fuzzy, isTrue);
    // kurze Wörter bleiben genau
    expect(GlobalMatcher('haus').match(['Hans'], const [], fuzzy: true), isNull);
  });

  test('Quellen: Aufgaben, Kontakte, Mail', () {
    final m = GlobalMatcher('steuer');
    final tasks = GlobalSources.tasks(m, const [DavTask(title: 'Steuererklärung', list: 'Privat'), DavTask(title: 'Einkaufen')]);
    expect(tasks.single.title, 'Steuererklärung');
    expect(tasks.single.kind, GlobalKind.aufgabe);

    final c = GlobalSources.contacts(GlobalMatcher('mueller'), [
      const DavContact(uid: '1', name: 'Erika Müller', phones: [DavPhone('Mobil', '0123')]),
      const DavContact(uid: '2', name: 'Max Meier'),
    ]);
    expect(c.single.title, 'Erika Müller');
    expect(c.single.subtitle, '0123');

    final mails = GlobalSources.mails(GlobalMatcher('rechnung'), [_mail('Ihre Rechnung', uid: 1), _mail('Hallo', uid: 2)]);
    expect(mails.single.title, 'Ihre Rechnung');
    final byAddr = GlobalSources.mails(GlobalMatcher('anna example'), [_mail('Hallo')]);
    expect(byAddr, hasLength(1));
  });

  test('Quellen: Filme und Lesestube', () {
    final f = GlobalSources.films(GlobalMatcher('grüne meile'), const [
      GlobalFilm(key: 'a', title: 'The Green Mile', alt: ['Die grüne Meile'], year: 1999, genres: ['Drama']),
      GlobalFilm(key: 'b', title: 'Anderer Film'),
    ]);
    expect(f.single.title, 'The Green Mile');
    expect(f.single.subtitle, 'Film · 1999 · Drama');
    final b = GlobalSources.books(GlobalMatcher('handbuch'), const [
      GlobalBook(key: 'r/h.pdf', title: 'Handbuch Heizung', folder: 'Haus', root: 'r'),
      GlobalBook(key: 'r/x.epub', title: 'Roman', root: 'r', epub: true),
    ]);
    expect(b.single.kind, GlobalKind.pdf);
    expect(b.single.subtitle, 'PDF · Haus');
  });

  test('GlobalSearch: Quellen zusammen, Gruppierung, Tippfehler-Runde, defekte Quelle stoppt nicht', () async {
    final s = GlobalSearch(
      GlobalData(
        tasks: () async => [const DavTask(title: 'Versicherung kündigen')],
        contacts: () async => throw StateError('kaputt'),
        mails: () async => [_mail('Versicherung Beitrag')],
        ablage: (q, {fuzzy = false}) async => [
          if (!fuzzy) const GlobalHit(kind: GlobalKind.ablage, title: 'vertrag.pdf', subtitle: 'Papiere', score: 60),
        ],
      ),
    );
    final hits = await s.run('versicherung');
    expect(hits.map((h) => h.kind).toSet(), {GlobalKind.aufgabe, GlobalKind.mail, GlobalKind.ablage});
    // gruppiert in der Reihenfolge der Arten
    final order = hits.map((h) => h.kind.index).toList();
    expect(order, [...order]..sort());

    final typo = await s.run('versicherrung');
    expect(typo.any((h) => h.kind == GlobalKind.aufgabe && h.fuzzy), isTrue);
    expect(typo.any((h) => h.kind == GlobalKind.mail), isTrue);
    expect(await s.run('  '), isEmpty);
  });
}
