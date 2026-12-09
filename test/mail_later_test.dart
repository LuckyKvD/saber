import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/mail/mail_db.dart';
import 'package:saber/data/mail/mail_rules.dart';
import 'package:saber/data/notify/reminder_entries.dart';
import 'package:saber/pages/mail/mail_snooze.dart';

MailHeader _h(int uid, {String acc = 'a1', String path = 'INBOX', String from = 'Max <max@example.org>', String subject = 'Hallo', String to = 'ich@example.org'}) => MailHeader(
  acc: acc, path: path, uid: uid, date: DateTime(2026, 12, 1 + uid), fromName: from.split(' <').first, fromAddr: from.contains('<') ? from.split('<').last.replaceAll('>', '') : from,
  to: to, subject: subject, seen: true, flagged: false, answered: false, size: 1,
);

void main() {
  late Directory tmp;
  late MailDb db;
  final key = List<int>.generate(32, (i) => i + 3);

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('mail_later');
    db = MailDb.open('${tmp.path}/l.db', key);
    db.replaceFolders('a1', [const MailFolder(acc: 'a1', path: 'INBOX', name: 'INBOX', flags: 'inbox')]);
  });
  tearDown(() {
    db.close();
    tmp.deleteSync(recursive: true);
  });

  group('Erinnerung', () {
    test('zurückgestellte Mail verschwindet aus der Liste und kommt zurück', () {
      db.upsertHeaders([_h(1), _h(2)]);
      expect(db.headers('a1', 'INBOX').map((h) => h.uid), [2, 1]);

      db.snooze(_h(2), DateTime.now().add(const Duration(days: 3)));
      expect(db.headers('a1', 'INBOX').map((h) => h.uid), [1]);
      expect(db.unifiedInbox(['a1']).map((h) => h.uid), [1]);
      expect(db.unifiedCount(['a1']), 1);
      expect(db.dueSnoozed(DateTime.now()), isEmpty);
      expect(db.snoozedList().single.$1.uid, 2);

      // Zeitpunkt erreicht: fällig, und nach dem Freigeben wieder sichtbar.
      final due = db.dueSnoozed(DateTime.now().add(const Duration(days: 4)));
      expect(due.single.uid, 2);
      db.unsnooze('a1', 'INBOX', 2);
      expect(db.headers('a1', 'INBOX').map((h) => h.uid), [2, 1]);
    });

    test('gelöschte oder verschobene Mail räumt ihre Erinnerung mit auf', () {
      db.upsertHeaders([_h(1)]);
      db.snooze(_h(1), DateTime.now().add(const Duration(days: 1)));
      db.removeUids('a1', 'INBOX', [1]);
      expect(db.snoozedList(), isEmpty);
    });

    test('Vorschläge liegen in der Zukunft und sind nicht doppelt', () {
      for (final now in [DateTime(2026, 12, 9, 9), DateTime(2026, 12, 9, 20), DateTime(2026, 12, 11, 12), DateTime(2026, 12, 14, 8)]) {
        final p = snoozePresets(now);
        expect(p.every((e) => e.$2.isAfter(now)), isTrue, reason: '$now');
        expect(p.map((e) => e.$2).toSet().length, p.length, reason: '$now');
        expect(p.any((e) => e.$1.startsWith('In 3 Tagen')), isTrue);
      }
      // Morgens gibt es „Heute Abend“, abends nicht mehr.
      expect(snoozePresets(DateTime(2026, 12, 9, 9)).first.$1, startsWith('Heute Abend'));
      expect(snoozePresets(DateTime(2026, 12, 9, 20)).first.$1, startsWith('Morgen'));
      // Mittwoch: „In 3 Tagen“ ist der Samstag, der Montag kommt zusätzlich.
      final mi = snoozePresets(DateTime(2026, 12, 9, 20));
      expect(mi.last.$2, DateTime(2026, 12, 14, 8));
    });
  });

  test('Zurückgestellte Mails erscheinen in der Erinnerungsliste und sind löschbar', () {
    final now = DateTime(2026, 12, 9, 12);
    final e = buildReminderEntries(
      now: now,
      notes: const [],
      calendar: const [],
      mail: [(key: 'a1|INBOX|7', when: DateTime(2026, 12, 12, 8), title: 'Rechnung', body: 'Shop')],
    );
    expect(e.single.kind, ReminderKind.mail);
    expect(e.single.mailKey, 'a1|INBOX|7');
    expect(e.single.deletable, isTrue);
    expect(e.single.title, 'Rechnung');
  });

  group('Sortierregeln', () {
    const rule = MailRule(id: '1', acc: 'a1', field: RuleField.from, text: 'Rechnung@Shop', targetPath: 'INBOX/Shop');

    test('Treffer unabhängig von Groß-/Kleinschreibung, nur im eigenen Konto', () {
      expect(rule.matches(_h(1, from: 'Shop <rechnung@shop.example>')), isTrue);
      expect(rule.matches(_h(1, from: 'Max <max@example.org>')), isFalse);
      expect(rule.matches(_h(1, acc: 'a2', from: 'rechnung@shop.example')), isFalse);
      const subj = MailRule(id: '2', acc: 'a1', field: RuleField.subject, text: 'newsletter', targetPath: 'INBOX/News');
      expect(subj.matches(_h(1, subject: 'Euer NEWSLETTER Dezember')), isTrue);
      const to = MailRule(id: '3', acc: 'a1', field: RuleField.to, text: 'liste@', targetPath: 'INBOX/Liste');
      expect(to.matches(_h(1, to: 'liste@example.org')), isTrue);
    });

    test('leerer Text trifft nie, erste passende Regel gewinnt', () {
      const leer = MailRule(id: '0', acc: 'a1', field: RuleField.from, text: '  ', targetPath: 'X');
      expect(leer.matches(_h(1)), isFalse);
      const a = MailRule(id: 'a', acc: 'a1', field: RuleField.from, text: 'max', targetPath: 'INBOX/A');
      const b = MailRule(id: 'b', acc: 'a1', field: RuleField.from, text: 'example', targetPath: 'INBOX/B');
      expect(MailRules.firstMatch([a, b], _h(1))!.id, 'a');
      expect(MailRules.firstMatch([b, a], _h(1))!.id, 'b');
      expect(MailRules.firstMatch([a], _h(1, from: 'Anna <anna@x.de>')), isNull);
    });

    test('Speichern und Laden, kaputte Einträge werden übersprungen', () {
      MailRules.save(db, [rule]);
      final back = MailRules.load(db).single;
      expect((back.id, back.acc, back.field, back.text, back.targetPath), ('1', 'a1', RuleField.from, 'Rechnung@Shop', 'INBOX/Shop'));
      expect(MailRules.decode('kein json'), isEmpty);
      expect(MailRules.decode('[{"text":1},{"acc":"a","text":"x","target":"Y","field":"subject"}]').single.field, RuleField.subject);
    });
  });
}
